use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use chrono::Local;
use serde_json::{json, Value};
use tokio::sync::{Mutex, Semaphore};
use tokio_util::sync::CancellationToken;
use uishot_core::{
    build_jobs, filename_for, parse_cookie_header, url_with_print_theme, CaptureEvent, CaptureJob,
    CaptureRequest, CaptureSummary, CapturedShot, CookieInput, OutputFormat, PrintTheme, MOBILE_UA,
    OVERLAY_SELECTOR, THEME_STORAGE_KEY,
};
use uishot_imaging::{
    encode_output, fit_exact_png, generate_thumbnail_webp, read_png_dimensions,
    stitch_vertical_pngs,
};

use crate::browser::{default_runs_dir, resolve_browser, BrowserProcess};
use crate::protocol::CdpConnection;
use crate::CdpError;

pub(crate) const DOM_PREP_JS: &str = include_str!("../scripts/dom_prep.js");
pub(crate) const MAX_GPU_TEXTURE_PX: u32 = 16_384;
const THUMB_MAX_WIDTH: u32 = 640;

pub(crate) fn make_run_dir(custom: Option<&Path>) -> Result<PathBuf, CdpError> {
    let dir = match custom {
        Some(p) => p.to_path_buf(),
        None => {
            let stamp = Local::now().format("%Y%m%d_%H%M%S");
            let short_id = &uuid::Uuid::new_v4().to_string()[..6];
            default_runs_dir().join(format!("{stamp}_{short_id}"))
        }
    };
    fs::create_dir_all(&dir)?;
    fs::create_dir_all(dir.join(".thumbs"))?;
    Ok(dir)
}

pub(crate) async fn eval_js(
    conn: &CdpConnection,
    session_id: &str,
    expression: &str,
    timeout: Duration,
    cancel: Option<&CancellationToken>,
) -> Result<Value, CdpError> {
    let res = conn
        .send(
            Some(session_id),
            "Runtime.evaluate",
            json!({
                "expression": expression,
                "awaitPromise": true,
                "returnByValue": true,
            }),
            timeout,
            cancel,
        )
        .await?;

    if let Some(details) = res.get("exceptionDetails") {
        let msg = details
            .get("text")
            .and_then(Value::as_str)
            .or_else(|| {
                details
                    .get("exception")
                    .and_then(|e| e.get("description"))
                    .and_then(Value::as_str)
            })
            .unwrap_or("Erro JS na página");
        return Err(CdpError::JsEval(msg.to_string()));
    }

    Ok(res
        .get("result")
        .and_then(|r| r.get("value"))
        .cloned()
        .unwrap_or(Value::Null))
}

pub(crate) async fn apply_cookies(
    conn: &CdpConnection,
    session_id: &str,
    cookies: &[CookieInput],
    cancel: Option<&CancellationToken>,
) -> Result<(), CdpError> {
    if cookies.is_empty() {
        return Ok(());
    }
    let list: Vec<Value> = cookies
        .iter()
        .map(|c| {
            json!({
                "name": c.name,
                "value": c.value,
                "url": c.url,
                "path": c.path,
                "secure": c.secure,
            })
        })
        .collect();
    let _ = conn
        .send(
            Some(session_id),
            "Network.setCookies",
            json!({ "cookies": list }),
            Duration::from_secs(10),
            cancel,
        )
        .await?;
    Ok(())
}

#[derive(Debug, Clone, Copy)]
pub(crate) struct EmulationConfig {
    pub width: u32,
    pub height: u32,
    pub scale: f64,
    pub mobile: bool,
    pub theme: PrintTheme,
}

pub(crate) async fn configure_emulation(
    conn: &CdpConnection,
    session_id: &str,
    cfg: EmulationConfig,
    cancel: Option<&CancellationToken>,
) -> Result<(), CdpError> {
    conn.send(
        Some(session_id),
        "Emulation.setDeviceMetricsOverride",
        json!({
            "width": cfg.width,
            "height": cfg.height,
            "deviceScaleFactor": cfg.scale,
            "mobile": cfg.mobile,
            "screenWidth": cfg.width,
            "screenHeight": cfg.height,
        }),
        Duration::from_secs(10),
        cancel,
    )
    .await?;

    conn.send(
        Some(session_id),
        "Emulation.setEmulatedMedia",
        json!({
            "features": [{
                "name": "prefers-color-scheme",
                "value": cfg.theme.as_str()
            }]
        }),
        Duration::from_secs(10),
        cancel,
    )
    .await?;

    if cfg.mobile {
        conn.send(
            Some(session_id),
            "Network.setUserAgentOverride",
            json!({ "userAgent": MOBILE_UA }),
            Duration::from_secs(10),
            cancel,
        )
        .await?;
    } else {
        let _ = conn
            .send(
                Some(session_id),
                "Network.setUserAgentOverride",
                json!({ "userAgent": "" }),
                Duration::from_secs(10),
                cancel,
            )
            .await;
    }

    Ok(())
}

async fn wait_for_load(
    events: &mut tokio::sync::broadcast::Receiver<crate::protocol::CdpEvent>,
    session_id: &str,
    timeout: Duration,
    cancel: &CancellationToken,
) -> Result<(), CdpError> {
    let deadline = tokio::time::sleep(timeout);
    tokio::pin!(deadline);
    loop {
        tokio::select! {
            _ = cancel.cancelled() => return Err(CdpError::Cancelled),
            _ = &mut deadline => return Ok(()), // Segue mesmo se algum sub-recurso travou.
            evt = events.recv() => {
                match evt {
                    Ok(e) if e.session_id.as_deref() == Some(session_id) && e.method == "Page.loadEventFired" => {
                        return Ok(());
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => {
                        return Err(CdpError::Disconnected);
                    }
                    _ => {}
                }
            }
        }
    }
}

pub(crate) async fn capture_png_smart(
    conn: &CdpConnection,
    session_id: &str,
    full_page: bool,
    scale: u8,
    cancel: &CancellationToken,
) -> Result<Vec<u8>, CdpError> {
    if !full_page {
        return capture_raw_shot(conn, session_id, false, None, cancel).await;
    }

    let metrics = eval_js(
        conn,
        session_id,
        "window.__uishot.pageMetrics()",
        Duration::from_secs(5),
        Some(cancel),
    )
    .await
    .unwrap_or_else(|_| json!({ "width": 0, "height": 0 }));

    let css_w = metrics
        .get("width")
        .and_then(Value::as_f64)
        .unwrap_or(0.0)
        .ceil() as u32;
    let css_h = metrics
        .get("height")
        .and_then(Value::as_f64)
        .unwrap_or(0.0)
        .ceil() as u32;
    let total_px_h = css_h.saturating_mul(scale as u32);

    if css_h == 0 || total_px_h <= MAX_GPU_TEXTURE_PX {
        return capture_raw_shot(conn, session_id, true, None, cancel).await;
    }

    // Fallback tiled para páginas gigantes (> 16384px no eixo vertical).
    let max_tile_css_h = (MAX_GPU_TEXTURE_PX / (scale as u32)).max(1024);
    let mut y = 0u32;
    let mut tiles = Vec::new();
    while y < css_h {
        let tile_h = max_tile_css_h.min(css_h - y);
        let clip = json!({
            "x": 0,
            "y": y,
            "width": css_w.max(1),
            "height": tile_h,
            "scale": 1,
        });
        tiles.push(capture_raw_shot(conn, session_id, true, Some(clip), cancel).await?);
        y = y.saturating_add(tile_h);
    }

    tokio::task::spawn_blocking(move || stitch_vertical_pngs(&tiles))
        .await
        .map_err(|e| CdpError::Internal(e.to_string()))?
        .map_err(CdpError::from)
}

async fn capture_raw_shot(
    conn: &CdpConnection,
    session_id: &str,
    capture_beyond_viewport: bool,
    clip: Option<Value>,
    cancel: &CancellationToken,
) -> Result<Vec<u8>, CdpError> {
    let mut params = json!({
        "format": "png",
        "fromSurface": true,
        "captureBeyondViewport": capture_beyond_viewport,
    });
    if let Some(c) = clip {
        params["clip"] = c;
    }
    let res = conn
        .send(
            Some(session_id),
            "Page.captureScreenshot",
            params,
            Duration::from_secs(90),
            Some(cancel),
        )
        .await?;
    let b64 = res
        .get("data")
        .and_then(Value::as_str)
        .ok_or_else(|| CdpError::Protocol("Page.captureScreenshot sem campo data".into()))?;
    let owned = b64.to_string();
    tokio::task::spawn_blocking(move || BASE64.decode(owned))
        .await
        .map_err(|e| CdpError::Internal(e.to_string()))?
        .map_err(|e| CdpError::Protocol(format!("Base64 inválido do CDP: {e}")))
}

pub(crate) async fn run_dom_prep_and_capture(
    conn: &CdpConnection,
    session_id: &str,
    job: &CaptureJob,
    restore_after: bool,
    cancel: &CancellationToken,
) -> Result<Vec<u8>, CdpError> {
    eval_js(
        conn,
        session_id,
        DOM_PREP_JS,
        Duration::from_secs(10),
        Some(cancel),
    )
    .await?;

    let theme_json = serde_json::to_string(job.theme.as_str()).unwrap();
    let key_json = serde_json::to_string(THEME_STORAGE_KEY).unwrap();
    let overlay_json = serde_json::to_string(OVERLAY_SELECTOR).unwrap();

    eval_js(
        conn,
        session_id,
        &format!("window.__uishot.preparePage({theme_json}, {key_json})"),
        Duration::from_secs(10),
        Some(cancel),
    )
    .await?;

    let _ = eval_js(
        conn,
        session_id,
        "window.__uishot.waitFonts(5000)",
        Duration::from_secs(7),
        Some(cancel),
    )
    .await;
    let _ = eval_js(
        conn,
        session_id,
        "window.__uishot.waitImages(12000)",
        Duration::from_secs(14),
        Some(cancel),
    )
    .await;
    let _ = eval_js(
        conn,
        session_id,
        &format!("window.__uishot.waitTheme({theme_json}, 6000)"),
        Duration::from_secs(8),
        Some(cancel),
    )
    .await;

    if let Some(sel) = job.open_selector.as_deref() {
        let sel_json = serde_json::to_string(sel).unwrap();
        let _ = eval_js(
            conn,
            session_id,
            &format!("window.__uishot.clickOpenSelector({sel_json}, {overlay_json}, 8000)"),
            Duration::from_secs(10),
            Some(cancel),
        )
        .await;
        tokio::select! {
            _ = tokio::time::sleep(Duration::from_millis(350)) => {}
            _ = cancel.cancelled() => return Err(CdpError::Cancelled),
        }
    }

    if job.wait_ms > 0 {
        tokio::select! {
            _ = tokio::time::sleep(Duration::from_millis(job.wait_ms)) => {}
            _ = cancel.cancelled() => return Err(CdpError::Cancelled),
        }
    }

    let _ = eval_js(
        conn,
        session_id,
        &format!("window.__uishot.preparePage({theme_json}, {key_json})"),
        Duration::from_secs(8),
        Some(cancel),
    )
    .await;

    let result = async {
        if job.full_page {
            let _ = eval_js(
                conn,
                session_id,
                &format!("window.__uishot.prepareFullPageScroll({overlay_json})"),
                Duration::from_secs(20),
                Some(cancel),
            )
            .await;
            let _ = eval_js(
                conn,
                session_id,
                &format!("window.__uishot.preparePage({theme_json}, {key_json})"),
                Duration::from_secs(8),
                Some(cancel),
            )
            .await;
            let _ = eval_js(
                conn,
                session_id,
                "window.__uishot.waitImages(8000)",
                Duration::from_secs(10),
                Some(cancel),
            )
            .await;
        }

        let pinned = eval_js(
            conn,
            session_id,
            &format!("window.__uishot.pinOpenOverlays({overlay_json})"),
            Duration::from_secs(8),
            Some(cancel),
        )
        .await
        .ok()
        .and_then(|v| v.as_u64())
        .unwrap_or(0);

        if pinned > 0 {
            tokio::select! {
                _ = tokio::time::sleep(Duration::from_millis(120)) => {}
                _ = cancel.cancelled() => return Err(CdpError::Cancelled),
            }
        }

        let capture_scale = job.device_scale_factor.ceil().clamp(1.0, 4.0) as u8;
        capture_png_smart(conn, session_id, job.full_page, capture_scale, cancel).await
    }
    .await;

    if restore_after {
        let _ = eval_js(
            conn,
            session_id,
            "window.__uishot && window.__uishot.restoreDom()",
            Duration::from_secs(5),
            None,
        )
        .await;
    }

    result
}

pub(crate) async fn persist_shot(
    raw_png: Vec<u8>,
    job: &CaptureJob,
    run_dir: &Path,
    elapsed_ms: u64,
) -> Result<CapturedShot, CdpError> {
    let url = job.url.clone();
    let preset_id = job.preset.id.clone();
    let theme = job.theme;
    let scale = job.scale.value();
    let preset_css_w = job.preset.width;
    let preset_css_h = job.preset.height;
    let exact_pixel_size = job.exact_pixel_size;
    let format: OutputFormat = job.format;
    let optimize = job.optimize_png;
    let fallback_w = exact_pixel_size
        .map(|(w, _)| w)
        .unwrap_or(preset_css_w * scale as u32);
    let fallback_h = exact_pixel_size
        .map(|(_, h)| h)
        .unwrap_or(preset_css_h * scale as u32);
    let run_dir = run_dir.to_path_buf();

    tokio::task::spawn_blocking(move || -> Result<CapturedShot, CdpError> {
        let fitted_png = if let Some((tw, th)) = exact_pixel_size {
            fit_exact_png(&raw_png, tw, th)?
        } else {
            raw_png
        };

        let (pixel_width, pixel_height) =
            read_png_dimensions(&fitted_png).unwrap_or((fallback_w, fallback_h));
        let (output_bytes, mime) = encode_output(&fitted_png, format, optimize)?;

        let filename = filename_for(&url, &preset_id, theme, scale, format.extension());
        let file_path = run_dir.join(&filename);
        fs::write(&file_path, &output_bytes)?;

        let thumb_name = format!(
            "{}_{}_{}_{}x.webp",
            uishot_core::slug_from_url(&url),
            theme.as_str(),
            preset_id,
            scale
        );
        let thumbnail_path = run_dir.join(".thumbs").join(thumb_name);
        let thumb_bytes = generate_thumbnail_webp(&fitted_png, THUMB_MAX_WIDTH)?;
        fs::write(&thumbnail_path, &thumb_bytes)?;

        let (css_width, css_height) = if exact_pixel_size.is_some() {
            (preset_css_w, preset_css_h)
        } else {
            (
                (pixel_width as f64 / scale as f64).round() as u32,
                (pixel_height as f64 / scale as f64).round() as u32,
            )
        };

        Ok(CapturedShot {
            filename,
            file_path: file_path.to_string_lossy().to_string(),
            thumbnail_path: thumbnail_path.to_string_lossy().to_string(),
            mime: mime.to_string(),
            preset_id,
            theme,
            scale,
            css_width,
            css_height,
            pixel_width,
            pixel_height,
            bytes_len: output_bytes.len() as u64,
            elapsed_ms,
        })
    })
    .await
    .map_err(|e| CdpError::Internal(e.to_string()))?
}

async fn run_isolated_job(
    conn: &CdpConnection,
    job: &CaptureJob,
    cookies: &[CookieInput],
    run_dir: &Path,
    cancel: &CancellationToken,
) -> Result<CapturedShot, CdpError> {
    let started = Instant::now();

    let ctx_res = conn
        .send(
            None,
            "Target.createBrowserContext",
            json!({ "disposeOnDetach": true }),
            Duration::from_secs(10),
            Some(cancel),
        )
        .await?;
    let context_id = ctx_res
        .get("browserContextId")
        .and_then(Value::as_str)
        .ok_or_else(|| CdpError::Protocol("createBrowserContext sem browserContextId".into()))?
        .to_string();

    let target_res = conn
        .send(
            None,
            "Target.createTarget",
            json!({
                "url": "about:blank",
                "browserContextId": context_id,
            }),
            Duration::from_secs(10),
            Some(cancel),
        )
        .await;

    let target_id = match target_res {
        Ok(val) => match val.get("targetId").and_then(Value::as_str) {
            Some(id) => id.to_string(),
            None => {
                let _ = conn
                    .send(
                        None,
                        "Target.disposeBrowserContext",
                        json!({ "browserContextId": context_id }),
                        Duration::from_secs(5),
                        None,
                    )
                    .await;
                return Err(CdpError::Protocol("createTarget sem targetId".into()));
            }
        },
        Err(e) => {
            let _ = conn
                .send(
                    None,
                    "Target.disposeBrowserContext",
                    json!({ "browserContextId": context_id }),
                    Duration::from_secs(5),
                    None,
                )
                .await;
            return Err(e);
        }
    };

    let result = async {
        let attach = conn
            .send(
                None,
                "Target.attachToTarget",
                json!({ "targetId": target_id, "flatten": true }),
                Duration::from_secs(10),
                Some(cancel),
            )
            .await?;
        let session_id = attach
            .get("sessionId")
            .and_then(Value::as_str)
            .ok_or_else(|| CdpError::Protocol("attachToTarget sem sessionId".into()))?
            .to_string();

        conn.send(
            Some(&session_id),
            "Page.enable",
            json!({}),
            Duration::from_secs(10),
            Some(cancel),
        )
        .await?;
        conn.send(
            Some(&session_id),
            "Runtime.enable",
            json!({}),
            Duration::from_secs(10),
            Some(cancel),
        )
        .await?;
        conn.send(
            Some(&session_id),
            "Network.enable",
            json!({}),
            Duration::from_secs(10),
            Some(cancel),
        )
        .await?;
        let _ = conn
            .send(
                Some(&session_id),
                "Emulation.setFocusEmulationEnabled",
                json!({ "enabled": true }),
                Duration::from_secs(5),
                Some(cancel),
            )
            .await;

        apply_cookies(conn, &session_id, cookies, Some(cancel)).await?;
        configure_emulation(
            conn,
            &session_id,
            EmulationConfig {
                width: job.preset.width,
                height: job.preset.height,
                scale: job.device_scale_factor,
                mobile: job.preset.mobile,
                theme: job.theme,
            },
            Some(cancel),
        )
        .await?;

        // Pré-injeta tema + css antes do primeiro script do site rodar.
        let init_script = format!(
            "try {{ localStorage.setItem({}, {}); }} catch {{}}; \
             const _ps_apply = () => {{ \
               const r = document.documentElement; if (!r) return; \
               r.classList.remove('light','dark'); r.classList.add({}); \
               r.setAttribute('data-theme', {}); r.style.colorScheme = {}; \
             }}; \
             _ps_apply(); document.addEventListener('DOMContentLoaded', _ps_apply);",
            serde_json::to_string(THEME_STORAGE_KEY).unwrap(),
            serde_json::to_string(job.theme.as_str()).unwrap(),
            serde_json::to_string(job.theme.as_str()).unwrap(),
            serde_json::to_string(job.theme.as_str()).unwrap(),
            serde_json::to_string(job.theme.as_str()).unwrap(),
        );
        let _ = conn
            .send(
                Some(&session_id),
                "Page.addScriptToEvaluateOnNewDocument",
                json!({ "source": init_script }),
                Duration::from_secs(5),
                Some(cancel),
            )
            .await;

        let mut events = conn.subscribe();
        let target_url = url_with_print_theme(&job.url, job.theme);
        conn.send(
            Some(&session_id),
            "Page.navigate",
            json!({ "url": target_url }),
            Duration::from_secs(30),
            Some(cancel),
        )
        .await?;
        wait_for_load(&mut events, &session_id, Duration::from_secs(25), cancel).await?;

        // Breve folga para hidratação SPA inicial.
        tokio::select! {
            _ = tokio::time::sleep(Duration::from_millis(80)) => {}
            _ = cancel.cancelled() => return Err(CdpError::Cancelled),
        }

        let raw_png = run_dom_prep_and_capture(conn, &session_id, job, false, cancel).await?;
        let elapsed_ms = started.elapsed().as_millis() as u64;
        persist_shot(raw_png, job, run_dir, elapsed_ms).await
    }
    .await;

    let _ = conn
        .send(
            None,
            "Target.closeTarget",
            json!({ "targetId": target_id }),
            Duration::from_secs(5),
            None,
        )
        .await;
    let _ = conn
        .send(
            None,
            "Target.disposeBrowserContext",
            json!({ "browserContextId": context_id }),
            Duration::from_secs(5),
            None,
        )
        .await;

    result
}

/// Captura um lote em paralelo reutilizando 1 processo Chromium com BrowserContexts isolados.
pub async fn capture_batch(
    request: CaptureRequest,
    extra_cookies: Vec<CookieInput>,
    cancel: CancellationToken,
    on_event: Arc<dyn Fn(CaptureEvent) + Send + Sync>,
) -> Result<CaptureSummary, CdpError> {
    let started = Instant::now();
    let jobs = build_jobs(&request)?;
    let total = jobs.len();
    let run_dir = make_run_dir(request.output_dir.as_deref())?;

    let browser_bin =
        resolve_browser(request.browser_path.as_deref()).ok_or(CdpError::BrowserNotFound)?;
    let browser = BrowserProcess::launch(&browser_bin, None).await?;
    let conn = CdpConnection::connect(&browser.ws_url).await?;

    let mut cookies = parse_cookie_header(request.cookie_header.as_deref(), &request.url);
    cookies.extend(extra_cookies);

    let concurrency = request.concurrency.clamp(1, 6);
    on_event(CaptureEvent::Start {
        total,
        engine: format!("rust-cdp ({}×)", concurrency),
    });

    let sem = Arc::new(Semaphore::new(concurrency));
    let done_counter = Arc::new(AtomicUsize::new(0));
    let shots_acc: Arc<Mutex<Vec<(usize, CapturedShot)>>> = Arc::new(Mutex::new(Vec::new()));
    let first_err: Arc<Mutex<Option<CdpError>>> = Arc::new(Mutex::new(None));

    let mut handles = Vec::with_capacity(total);
    for (idx, job) in jobs.into_iter().enumerate() {
        let sem = Arc::clone(&sem);
        let conn = conn.clone();
        let cookies = cookies.clone();
        let run_dir = run_dir.clone();
        let cancel = cancel.clone();
        let on_event = Arc::clone(&on_event);
        let done_counter = Arc::clone(&done_counter);
        let shots_acc = Arc::clone(&shots_acc);
        let first_err = Arc::clone(&first_err);

        handles.push(tokio::spawn(async move {
            let permit = tokio::select! {
                p = sem.acquire_owned() => match p {
                    Ok(p) => p,
                    Err(_) => return,
                },
                _ = cancel.cancelled() => return,
            };
            if cancel.is_cancelled() {
                drop(permit);
                return;
            }

            let done_now = done_counter.load(Ordering::SeqCst);
            on_event(CaptureEvent::Progress {
                index: idx + 1,
                total,
                done: done_now,
                preset_id: job.preset.id.clone(),
                theme: job.theme,
                label: job.label(),
            });

            match run_isolated_job(&conn, &job, &cookies, &run_dir, &cancel).await {
                Ok(shot) => {
                    let done = done_counter.fetch_add(1, Ordering::SeqCst) + 1;
                    on_event(CaptureEvent::Shot {
                        index: idx + 1,
                        total,
                        done,
                        preset_id: job.preset.id.clone(),
                        theme: job.theme,
                        label: job.label(),
                        shot: shot.clone(),
                    });
                    shots_acc.lock().await.push((idx, shot));
                }
                Err(CdpError::Cancelled) => {}
                Err(err) => {
                    let mut guard = first_err.lock().await;
                    if guard.is_none() {
                        *guard = Some(err);
                    }
                    cancel.cancel();
                }
            }
            drop(permit);
        }));
    }

    for h in handles {
        let _ = h.await;
    }

    browser.shutdown().await;

    let mut ordered = std::mem::take(&mut *shots_acc.lock().await);
    ordered.sort_by_key(|(idx, _)| *idx);
    let shots: Vec<CapturedShot> = ordered.into_iter().map(|(_, s)| s).collect();
    let elapsed_ms = started.elapsed().as_millis() as u64;

    if let Some(err) = first_err.lock().await.take() {
        on_event(CaptureEvent::Error {
            error: err.to_string(),
        });
        return Err(err);
    }

    if cancel.is_cancelled() {
        on_event(CaptureEvent::Cancelled {
            done: shots.len(),
            total,
        });
        return Ok(CaptureSummary {
            output_dir: run_dir.to_string_lossy().to_string(),
            shots,
            elapsed_ms,
            cancelled: true,
        });
    }

    on_event(CaptureEvent::Done {
        total,
        done: shots.len(),
        elapsed_ms,
        engine: format!("rust-cdp ({}×)", concurrency),
        output_dir: run_dir.to_string_lossy().to_string(),
    });

    Ok(CaptureSummary {
        output_dir: run_dir.to_string_lossy().to_string(),
        shots,
        elapsed_ms,
        cancelled: false,
    })
}
