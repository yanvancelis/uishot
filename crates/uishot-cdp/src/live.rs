use std::path::Path;
use std::sync::Arc;
use std::time::{Duration, Instant};

use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use serde_json::{json, Value};
use tokio::sync::Mutex;
use tokio_util::sync::CancellationToken;
use uishot_core::{
    build_jobs, CaptureEvent, CaptureRequest, CaptureSummary, CapturedShot, CookieInput, PrintTheme,
};

use crate::batch::{
    configure_emulation, make_run_dir, persist_shot, run_dom_prep_and_capture, EmulationConfig,
};
use crate::browser::{resolve_browser, BrowserProcess};
use crate::protocol::CdpConnection;
use crate::CdpError;

const DEFAULT_LIVE_SCALE: f64 = 2.0;
const DEFAULT_LIVE_JPEG_QUALITY: u8 = 90;

#[derive(Debug, Clone)]
pub struct PointInspection {
    pub label: Option<String>,
    pub selector: Option<String>,
    pub tag: Option<String>,
}

#[derive(Debug, Clone)]
pub struct LiveFrame {
    pub data: Vec<u8>,
    pub css_width: u32,
    pub css_height: u32,
    pub current_url: String,
    pub can_go_back: bool,
    pub can_go_forward: bool,
}

struct LiveViewportState {
    width: u32,
    height: u32,
    scale: f64,
    jpeg_quality: u8,
    mobile: bool,
    theme: PrintTheme,
    current_url: String,
    can_go_back: bool,
    can_go_forward: bool,
}

fn compute_history_flags(hist: &Value) -> (bool, bool) {
    let idx = hist
        .get("currentIndex")
        .and_then(Value::as_i64)
        .unwrap_or(0);
    let Some(entries) = hist.get("entries").and_then(Value::as_array) else {
        return (false, false);
    };
    let can_go_back = idx > 0
        && entries
            .get((idx - 1) as usize)
            .and_then(|e| e.get("url"))
            .and_then(Value::as_str)
            .is_some_and(|u| u != "about:blank");
    let can_go_forward = (idx + 1) < entries.len() as i64
        && entries
            .get((idx + 1) as usize)
            .and_then(|e| e.get("url"))
            .and_then(Value::as_str)
            .is_some_and(|u| u != "about:blank");
    (can_go_back, can_go_forward)
}

async fn refresh_history_flags(
    conn: &CdpConnection,
    session_id: &str,
    state: &Arc<Mutex<LiveViewportState>>,
) {
    let Ok(hist) = conn
        .send(
            Some(session_id),
            "Page.getNavigationHistory",
            json!({}),
            Duration::from_secs(3),
            None,
        )
        .await
    else {
        return;
    };
    let (can_go_back, can_go_forward) = compute_history_flags(&hist);
    let mut st = state.lock().await;
    st.can_go_back = can_go_back;
    st.can_go_forward = can_go_forward;
}

/// Sessão Chromium interativa persistente (screencast + input forwarding + captura sem reload).
pub struct LiveSession {
    browser: Option<BrowserProcess>,
    conn: CdpConnection,
    session_id: String,
    state: Arc<Mutex<LiveViewportState>>,
    screencast_task: Option<tokio::task::JoinHandle<()>>,
    op_lock: Arc<Mutex<()>>,
}

impl LiveSession {
    pub async fn open(
        url: &str,
        width: u32,
        height: u32,
        mobile: bool,
        theme: PrintTheme,
        preferred_browser: Option<&Path>,
        on_frame: Arc<dyn Fn(LiveFrame) + Send + Sync>,
    ) -> Result<Self, CdpError> {
        let binary = resolve_browser(preferred_browser).ok_or(CdpError::BrowserNotFound)?;
        let browser = BrowserProcess::launch(&binary, None).await?;
        let conn = CdpConnection::connect(&browser.ws_url).await?;

        let target = conn
            .send(
                None,
                "Target.createTarget",
                json!({ "url": "about:blank" }),
                Duration::from_secs(10),
                None,
            )
            .await?;
        let target_id = target
            .get("targetId")
            .and_then(Value::as_str)
            .ok_or_else(|| CdpError::Protocol("createTarget sem targetId".into()))?;

        let attach = conn
            .send(
                None,
                "Target.attachToTarget",
                json!({ "targetId": target_id, "flatten": true }),
                Duration::from_secs(10),
                None,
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
            None,
        )
        .await?;
        conn.send(
            Some(&session_id),
            "Runtime.enable",
            json!({}),
            Duration::from_secs(10),
            None,
        )
        .await?;
        conn.send(
            Some(&session_id),
            "Network.enable",
            json!({}),
            Duration::from_secs(10),
            None,
        )
        .await?;
        let _ = conn
            .send(
                Some(&session_id),
                "Emulation.setFocusEmulationEnabled",
                json!({ "enabled": true }),
                Duration::from_secs(5),
                None,
            )
            .await;

        configure_emulation(
            &conn,
            &session_id,
            EmulationConfig {
                width,
                height,
                scale: DEFAULT_LIVE_SCALE,
                mobile,
                theme,
            },
            None,
        )
        .await?;

        let state = Arc::new(Mutex::new(LiveViewportState {
            width,
            height,
            scale: DEFAULT_LIVE_SCALE,
            jpeg_quality: DEFAULT_LIVE_JPEG_QUALITY,
            mobile,
            theme,
            current_url: url.to_string(),
            can_go_back: false,
            can_go_forward: false,
        }));

        let mut events = conn.subscribe();
        let conn_evt = conn.clone();
        let sid_evt = session_id.clone();
        let state_evt = Arc::clone(&state);
        let screencast_task = tokio::spawn(async move {
            loop {
                match events.recv().await {
                    Ok(evt) if evt.session_id.as_deref() == Some(sid_evt.as_str()) => {
                        match evt.method.as_str() {
                            "Page.frameNavigated" => {
                                if evt
                                    .params
                                    .get("frame")
                                    .and_then(|f| f.get("parentId"))
                                    .is_none()
                                {
                                    if let Some(href) = evt
                                        .params
                                        .get("frame")
                                        .and_then(|f| f.get("url"))
                                        .and_then(Value::as_str)
                                    {
                                        if href != "about:blank" {
                                            state_evt.lock().await.current_url = href.to_string();
                                        }
                                    }
                                    let c = conn_evt.clone();
                                    let s = sid_evt.clone();
                                    let st = Arc::clone(&state_evt);
                                    tokio::spawn(async move {
                                        refresh_history_flags(&c, &s, &st).await;
                                    });
                                }
                            }
                            "Page.navigatedWithinDocument" => {
                                if let Some(href) = evt.params.get("url").and_then(Value::as_str) {
                                    if href != "about:blank" {
                                        state_evt.lock().await.current_url = href.to_string();
                                    }
                                }
                                let c = conn_evt.clone();
                                let s = sid_evt.clone();
                                let st = Arc::clone(&state_evt);
                                tokio::spawn(async move {
                                    refresh_history_flags(&c, &s, &st).await;
                                });
                            }
                            "Page.screencastFrame" => {
                                let ack_id = evt
                                    .params
                                    .get("sessionId")
                                    .and_then(Value::as_u64)
                                    .unwrap_or(0);
                                let _ = conn_evt
                                    .send(
                                        Some(&sid_evt),
                                        "Page.screencastFrameAck",
                                        json!({ "sessionId": ack_id }),
                                        Duration::from_secs(5),
                                        None,
                                    )
                                    .await;

                                if let Some(data_b64) =
                                    evt.params.get("data").and_then(Value::as_str)
                                {
                                    if let Ok(bytes) = BASE64.decode(data_b64) {
                                        let st = state_evt.lock().await;
                                        on_frame(LiveFrame {
                                            data: bytes,
                                            css_width: st.width,
                                            css_height: st.height,
                                            current_url: st.current_url.clone(),
                                            can_go_back: st.can_go_back,
                                            can_go_forward: st.can_go_forward,
                                        });
                                    }
                                }
                            }
                            _ => {}
                        }
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
                    _ => {}
                }
            }
        });

        let session = Self {
            browser: Some(browser),
            conn,
            session_id,
            state,
            screencast_task: Some(screencast_task),
            op_lock: Arc::new(Mutex::new(())),
        };

        session
            .start_screencast(width, height, DEFAULT_LIVE_SCALE, DEFAULT_LIVE_JPEG_QUALITY)
            .await?;
        if !url.is_empty() && url != "about:blank" {
            session.navigate(url).await?;
        }
        Ok(session)
    }

    async fn start_screencast(
        &self,
        width: u32,
        height: u32,
        scale: f64,
        jpeg_quality: u8,
    ) -> Result<(), CdpError> {
        let max_w = ((width as f64) * scale).round() as u32;
        let max_h = ((height as f64) * scale).round() as u32;
        let _ = self
            .conn
            .send(
                Some(&self.session_id),
                "Page.startScreencast",
                json!({
                    "format": "jpeg",
                    "quality": jpeg_quality.clamp(60, 98),
                    "maxWidth": max_w.clamp(240, 3840),
                    "maxHeight": max_h.clamp(240, 3840),
                    "everyNthFrame": 1,
                }),
                Duration::from_secs(10),
                None,
            )
            .await;
        Ok(())
    }

    async fn stop_screencast(&self) {
        let _ = self
            .conn
            .send(
                Some(&self.session_id),
                "Page.stopScreencast",
                json!({}),
                Duration::from_secs(5),
                None,
            )
            .await;
    }

    pub async fn navigate(&self, url: &str) -> Result<(), CdpError> {
        self.state.lock().await.current_url = url.to_string();
        self.conn
            .send(
                Some(&self.session_id),
                "Page.navigate",
                json!({ "url": url }),
                Duration::from_secs(20),
                None,
            )
            .await?;
        Ok(())
    }

    pub async fn reload(&self) -> Result<(), CdpError> {
        self.conn
            .send(
                Some(&self.session_id),
                "Page.reload",
                json!({}),
                Duration::from_secs(10),
                None,
            )
            .await?;
        Ok(())
    }

    pub async fn go_back(&self) -> Result<(), CdpError> {
        let hist = self
            .conn
            .send(
                Some(&self.session_id),
                "Page.getNavigationHistory",
                json!({}),
                Duration::from_secs(5),
                None,
            )
            .await?;
        let idx = hist
            .get("currentIndex")
            .and_then(Value::as_i64)
            .unwrap_or(0);
        if idx > 0 {
            if let Some(entry) = hist
                .get("entries")
                .and_then(Value::as_array)
                .and_then(|arr| arr.get((idx - 1) as usize))
            {
                let is_blank = entry
                    .get("url")
                    .and_then(Value::as_str)
                    .is_some_and(|u| u == "about:blank");
                if !is_blank {
                    if let Some(entry_id) = entry.get("id").and_then(Value::as_i64) {
                        let _ = self
                            .conn
                            .send(
                                Some(&self.session_id),
                                "Page.navigateToHistoryEntry",
                                json!({ "entryId": entry_id }),
                                Duration::from_secs(5),
                                None,
                            )
                            .await;
                    }
                }
            }
        }
        refresh_history_flags(&self.conn, &self.session_id, &self.state).await;
        Ok(())
    }

    pub async fn go_forward(&self) -> Result<(), CdpError> {
        let hist = self
            .conn
            .send(
                Some(&self.session_id),
                "Page.getNavigationHistory",
                json!({}),
                Duration::from_secs(5),
                None,
            )
            .await?;
        let idx = hist
            .get("currentIndex")
            .and_then(Value::as_i64)
            .unwrap_or(0);
        if let Some(entries) = hist.get("entries").and_then(Value::as_array) {
            if (idx + 1) < entries.len() as i64 {
                let entry = &entries[(idx + 1) as usize];
                let is_blank = entry
                    .get("url")
                    .and_then(Value::as_str)
                    .is_some_and(|u| u == "about:blank");
                if !is_blank {
                    if let Some(entry_id) = entry.get("id").and_then(Value::as_i64) {
                        let _ = self
                            .conn
                            .send(
                                Some(&self.session_id),
                                "Page.navigateToHistoryEntry",
                                json!({ "entryId": entry_id }),
                                Duration::from_secs(5),
                                None,
                            )
                            .await;
                    }
                }
            }
        }
        refresh_history_flags(&self.conn, &self.session_id, &self.state).await;
        Ok(())
    }

    pub async fn current_url(&self) -> String {
        self.state.lock().await.current_url.clone()
    }

    pub async fn resize(&self, width: u32, height: u32, mobile: bool) -> Result<(), CdpError> {
        let (theme, scale, jpeg_quality) = {
            let mut st = self.state.lock().await;
            st.width = width;
            st.height = height;
            st.mobile = mobile;
            (st.theme, st.scale, st.jpeg_quality)
        };
        configure_emulation(
            &self.conn,
            &self.session_id,
            EmulationConfig {
                width,
                height,
                scale,
                mobile,
                theme,
            },
            None,
        )
        .await?;
        self.stop_screencast().await;
        self.start_screencast(width, height, scale, jpeg_quality)
            .await?;
        Ok(())
    }

    pub async fn set_screencast_quality(
        &self,
        scale: f64,
        jpeg_quality: u8,
    ) -> Result<(), CdpError> {
        let clamped_scale = scale.clamp(1.0, 2.0);
        let clamped_quality = jpeg_quality.clamp(60, 98);
        let (w, h, mobile, theme) = {
            let mut st = self.state.lock().await;
            st.scale = clamped_scale;
            st.jpeg_quality = clamped_quality;
            (st.width, st.height, st.mobile, st.theme)
        };
        configure_emulation(
            &self.conn,
            &self.session_id,
            EmulationConfig {
                width: w,
                height: h,
                scale: clamped_scale,
                mobile,
                theme,
            },
            None,
        )
        .await?;
        self.stop_screencast().await;
        self.start_screencast(w, h, clamped_scale, clamped_quality)
            .await?;
        Ok(())
    }

    pub async fn set_theme(&self, theme: PrintTheme) -> Result<(), CdpError> {
        let (w, h, mobile, scale) = {
            let mut st = self.state.lock().await;
            st.theme = theme;
            (st.width, st.height, st.mobile, st.scale)
        };
        configure_emulation(
            &self.conn,
            &self.session_id,
            EmulationConfig {
                width: w,
                height: h,
                scale,
                mobile,
                theme,
            },
            None,
        )
        .await?;
        let _ = self
            .conn
            .send(
                Some(&self.session_id),
                "Runtime.evaluate",
                json!({
                    "expression": format!(
                        "(() => {{ const r = document.documentElement; if (!r) return; \
                         r.classList.remove('light','dark'); r.classList.add({t}); \
                         r.setAttribute('data-theme', {t}); r.style.colorScheme = {t}; }})()",
                        t = serde_json::to_string(theme.as_str()).unwrap()
                    ),
                }),
                Duration::from_secs(5),
                None,
            )
            .await;
        Ok(())
    }

    pub async fn dispatch_mouse(
        &self,
        event_type: &str,
        x: f64,
        y: f64,
        button: &str,
        click_count: u32,
    ) -> Result<(), CdpError> {
        let _ = self
            .conn
            .send(
                Some(&self.session_id),
                "Input.dispatchMouseEvent",
                json!({
                    "type": event_type,
                    "x": x,
                    "y": y,
                    "button": button,
                    "clickCount": click_count,
                }),
                Duration::from_secs(3),
                None,
            )
            .await;
        Ok(())
    }

    pub async fn dispatch_wheel(&self, x: f64, y: f64, dx: f64, dy: f64) -> Result<(), CdpError> {
        let _ = self
            .conn
            .send(
                Some(&self.session_id),
                "Input.dispatchMouseEvent",
                json!({
                    "type": "mouseWheel",
                    "x": x,
                    "y": y,
                    "deltaX": dx,
                    "deltaY": dy,
                }),
                Duration::from_secs(3),
                None,
            )
            .await;
        Ok(())
    }

    pub async fn dispatch_key(
        &self,
        event_type: &str,
        text: &str,
        key: &str,
    ) -> Result<(), CdpError> {
        let mut params = json!({
            "type": event_type,
            "key": key,
        });
        if !text.is_empty() && event_type == "keyDown" {
            params["text"] = Value::String(text.to_string());
        }
        let _ = self
            .conn
            .send(
                Some(&self.session_id),
                "Input.dispatchKeyEvent",
                params,
                Duration::from_secs(3),
                None,
            )
            .await;
        Ok(())
    }

    pub async fn inspect_point(&self, x: f64, y: f64) -> Option<PointInspection> {
        let expression = format!(
            r#"(() => {{
                const raw = document.elementFromPoint({x}, {y});
                if (!raw) return null;
                const el = raw.closest('a,button,[role="button"],[role="tab"],[role="menuitem"],input,select,textarea,label,[data-testid]') || raw;
                const tag = (el.tagName || '').toLowerCase();
                const clean = (s) => (s || '').replace(/\s+/g, ' ').trim().slice(0, 48);
                const label = clean(el.getAttribute && el.getAttribute('aria-label'))
                    || clean(el.getAttribute && el.getAttribute('title'))
                    || clean(el.getAttribute && el.getAttribute('placeholder'))
                    || clean(el.innerText || el.textContent || '')
                    || clean(el.value || '');
                const esc = (v) => String(v).replace(/\\/g, '\\\\').replace(/"/g, '\\"');
                let selector = '';
                const testId = el.getAttribute && el.getAttribute('data-testid');
                if (testId) {{
                    selector = '[data-testid="' + esc(testId) + '"]';
                }} else if (el.id) {{
                    selector = '#' + (window.CSS && CSS.escape ? CSS.escape(el.id) : el.id);
                }} else if (el.getAttribute && el.getAttribute('aria-label')) {{
                    selector = tag + '[aria-label="' + esc(clean(el.getAttribute('aria-label'))) + '"]';
                }} else {{
                    const parts = [];
                    let cur = el;
                    for (let i = 0; i < 3 && cur && cur.tagName; i++) {{
                        let part = cur.tagName.toLowerCase();
                        if (typeof cur.className === 'string') {{
                            const cls = cur.className.split(/\s+/).filter(Boolean).slice(0, 2);
                            if (cls.length) part += '.' + cls.join('.');
                        }}
                        parts.unshift(part);
                        cur = cur.parentElement;
                    }}
                    selector = parts.join(' > ');
                }}
                return {{ label: label || null, selector: selector || null, tag: tag || null }};
            }})()"#,
            x = x,
            y = y
        );

        let res = self
            .conn
            .send(
                Some(&self.session_id),
                "Runtime.evaluate",
                json!({
                    "expression": expression,
                    "returnByValue": true,
                }),
                Duration::from_millis(1500),
                None,
            )
            .await
            .ok()?;

        let val = res.get("result")?.get("value")?;
        if val.is_null() {
            return None;
        }

        Some(PointInspection {
            label: val
                .get("label")
                .and_then(Value::as_str)
                .map(ToString::to_string),
            selector: val
                .get("selector")
                .and_then(Value::as_str)
                .map(ToString::to_string),
            tag: val
                .get("tag")
                .and_then(Value::as_str)
                .map(ToString::to_string),
        })
    }

    pub async fn extract_primary_colors(&self) -> Vec<String> {
        let expression = r#"(() => {
            const scores = new Map();
            const toHex = (r, g, b) => '#' + [r, g, b]
                .map((v) => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0'))
                .join('').toUpperCase();
            const parseColor = (raw) => {
                if (!raw) return null;
                const s = String(raw).trim();
                if (!s || s === 'transparent' || s === 'inherit' || s === 'currentcolor') return null;
                let m = s.match(/^#([0-9a-f]{3}|[0-9a-f]{6})$/i);
                if (m) {
                    let h = m[1];
                    if (h.length === 3) h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2];
                    return [parseInt(h.slice(0, 2), 16), parseInt(h.slice(2, 4), 16), parseInt(h.slice(4, 6), 16), 1];
                }
                m = s.match(/rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)(?:[,\s/]+([\d.]+))?\s*\)/i);
                if (m) {
                    const a = m[4] === undefined ? 1 : parseFloat(m[4]);
                    if (Number.isNaN(a) || a < 0.35) return null;
                    return [parseFloat(m[1]), parseFloat(m[2]), parseFloat(m[3]), a];
                }
                return null;
            };
            const addColor = (raw, weight) => {
                const c = parseColor(raw);
                if (!c) return;
                const [r, g, b] = c;
                const max = Math.max(r, g, b);
                const min = Math.min(r, g, b);
                const chroma = max - min;
                const lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
                // Ignora brancos, pretos e cinzas neutros sem saturação
                if (chroma < 26 || lum > 244 || lum < 18) return;
                const hex = toHex(r, g, b);
                scores.set(hex, (scores.get(hex) || 0) + weight * (1 + chroma / 255));
            };

            // 1. Meta theme-color
            document.querySelectorAll('meta[name="theme-color"]').forEach((m) => {
                addColor(m.getAttribute('content'), 10);
            });

            // 2. CSS custom properties semânticas (mesma origem)
            try {
                const sheets = Array.from(document.styleSheets || []);
                for (const sheet of sheets) {
                    let rules;
                    try {
                        rules = sheet.cssRules;
                    } catch {
                        continue;
                    }
                    if (!rules) continue;
                    const limit = Math.min(rules.length, 150);
                    for (let i = 0; i < limit; i++) {
                        const style = rules[i] && rules[i].style;
                        if (!style) continue;
                        for (let j = 0; j < style.length; j++) {
                            const prop = style[j];
                            if (!prop.startsWith('--')) continue;
                            if (/primary|brand|accent/i.test(prop)) {
                                addColor(style.getPropertyValue(prop), 8);
                            }
                        }
                    }
                }
            } catch {}

            // 3. Botões e CTAs visíveis
            const ctas = Array.from(document.querySelectorAll('button,[role="button"],a[class*="btn"],a[class*="button"],input[type="submit"]')).slice(0, 60);
            for (const el of ctas) {
                const rect = el.getBoundingClientRect();
                if (rect.width < 12 || rect.height < 12) continue;
                const cs = getComputedStyle(el);
                addColor(cs.backgroundColor, 5);
                addColor(cs.borderColor, 1.5);
            }

            // 4. Links, badges e ícones SVG visíveis
            const accents = Array.from(document.querySelectorAll('a,[class*="badge"],[class*="tag"],svg')).slice(0, 80);
            for (const el of accents) {
                const rect = el.getBoundingClientRect();
                if (rect.width < 8 || rect.height < 8) continue;
                const cs = getComputedStyle(el);
                if (el.tagName.toLowerCase() === 'svg') {
                    addColor(cs.fill, 2);
                } else {
                    addColor(cs.color, 2.2);
                    addColor(cs.backgroundColor, 2.5);
                }
            }

            const hexToRgb = (h) => [
                parseInt(h.slice(1, 3), 16),
                parseInt(h.slice(3, 5), 16),
                parseInt(h.slice(5, 7), 16),
            ];
            const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);

            const sorted = Array.from(scores.entries()).sort((a, b) => b[1] - a[1]);
            const picked = [];
            for (const [hex] of sorted) {
                const rgb = hexToRgb(hex);
                if (picked.every((p) => dist(hexToRgb(p), rgb) >= 42)) {
                    picked.push(hex);
                    if (picked.length >= 6) break;
                }
            }
            return picked;
        })()"#;

        let Ok(res) = self
            .conn
            .send(
                Some(&self.session_id),
                "Runtime.evaluate",
                json!({
                    "expression": expression,
                    "returnByValue": true,
                }),
                Duration::from_millis(1500),
                None,
            )
            .await
        else {
            return Vec::new();
        };

        res.get("result")
            .and_then(|r| r.get("value"))
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(Value::as_str)
                    .map(ToString::to_string)
                    .collect()
            })
            .unwrap_or_default()
    }

    pub async fn export_cookies(&self) -> Vec<CookieInput> {
        let Ok(res) = self
            .conn
            .send(
                Some(&self.session_id),
                "Network.getCookies",
                json!({}),
                Duration::from_secs(5),
                None,
            )
            .await
        else {
            return Vec::new();
        };

        res.get("cookies")
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(|c| {
                        let name = c.get("name")?.as_str()?.to_string();
                        let value = c.get("value")?.as_str()?.to_string();
                        let domain = c.get("domain")?.as_str()?.to_string();
                        let path = c
                            .get("path")
                            .and_then(Value::as_str)
                            .unwrap_or("/")
                            .to_string();
                        let secure = c.get("secure").and_then(Value::as_bool).unwrap_or(false);
                        let scheme = if secure { "https" } else { "http" };
                        let host = domain.trim_start_matches('.');
                        Some(CookieInput {
                            name,
                            value,
                            domain: domain.clone(),
                            url: format!("{scheme}://{host}"),
                            path,
                            secure,
                        })
                    })
                    .collect()
            })
            .unwrap_or_default()
    }

    /// Captura a aba interativa atual sem reload (preserva rota SPA, cliques e modais abertos).
    /// Restaura estilos DOM ao final de cada shot e restaura o viewport do preview ao terminar.
    pub async fn capture_live_batch(
        &self,
        mut request: CaptureRequest,
        cancel: CancellationToken,
        on_event: Arc<dyn Fn(CaptureEvent) + Send + Sync>,
    ) -> Result<CaptureSummary, CdpError> {
        let _guard = self.op_lock.lock().await;
        let started = Instant::now();

        let (orig_w, orig_h, orig_mobile, orig_theme, live_url) = {
            let st = self.state.lock().await;
            (
                st.width,
                st.height,
                st.mobile,
                st.theme,
                st.current_url.clone(),
            )
        };
        if !live_url.is_empty() && live_url != "about:blank" {
            request.url = live_url;
        }

        let jobs = build_jobs(&request)?;
        let total = jobs.len();
        let run_dir = make_run_dir(request.output_dir.as_deref())?;

        self.stop_screencast().await;
        on_event(CaptureEvent::Start {
            total,
            engine: "rust-cdp-live".into(),
        });

        let mut shots: Vec<CapturedShot> = Vec::with_capacity(total);
        let mut capture_err: Option<CdpError> = None;

        for (idx, job) in jobs.iter().enumerate() {
            if cancel.is_cancelled() {
                break;
            }
            let shot_started = Instant::now();
            on_event(CaptureEvent::Progress {
                index: idx + 1,
                total,
                done: shots.len(),
                preset_id: job.preset.id.clone(),
                theme: job.theme,
                label: job.label(),
            });

            if let Err(err) = configure_emulation(
                &self.conn,
                &self.session_id,
                EmulationConfig {
                    width: job.preset.width,
                    height: job.preset.height,
                    scale: job.device_scale_factor,
                    mobile: job.preset.mobile,
                    theme: job.theme,
                },
                Some(&cancel),
            )
            .await
            {
                if !matches!(err, CdpError::Cancelled) {
                    capture_err = Some(err);
                }
                break;
            }

            match run_dom_prep_and_capture(&self.conn, &self.session_id, job, true, &cancel).await {
                Ok(raw_png) => {
                    let elapsed = shot_started.elapsed().as_millis() as u64;
                    match persist_shot(raw_png, job, &run_dir, elapsed).await {
                        Ok(shot) => {
                            let done = shots.len() + 1;
                            on_event(CaptureEvent::Shot {
                                index: idx + 1,
                                total,
                                done,
                                preset_id: job.preset.id.clone(),
                                theme: job.theme,
                                label: job.label(),
                                shot: shot.clone(),
                            });
                            shots.push(shot);
                        }
                        Err(err) => {
                            capture_err = Some(err);
                            break;
                        }
                    }
                }
                Err(CdpError::Cancelled) => break,
                Err(err) => {
                    capture_err = Some(err);
                    break;
                }
            }
        }

        // Restaura viewport e retoma o screencast do preview.
        let (orig_scale, orig_quality) = {
            let st = self.state.lock().await;
            (st.scale, st.jpeg_quality)
        };
        let _ = configure_emulation(
            &self.conn,
            &self.session_id,
            EmulationConfig {
                width: orig_w,
                height: orig_h,
                scale: orig_scale,
                mobile: orig_mobile,
                theme: orig_theme,
            },
            None,
        )
        .await;
        let _ = self
            .start_screencast(orig_w, orig_h, orig_scale, orig_quality)
            .await;

        let elapsed_ms = started.elapsed().as_millis() as u64;
        if let Some(err) = capture_err {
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
            engine: "rust-cdp-live".into(),
            output_dir: run_dir.to_string_lossy().to_string(),
        });

        Ok(CaptureSummary {
            output_dir: run_dir.to_string_lossy().to_string(),
            shots,
            elapsed_ms,
            cancelled: false,
        })
    }

    pub fn is_alive(&self) -> bool {
        !self.conn.is_closed()
    }

    pub async fn close(mut self) {
        if let Some(task) = self.screencast_task.take() {
            task.abort();
        }
        if let Some(browser) = self.browser.take() {
            browser.shutdown().await;
        }
    }
}

impl Drop for LiveSession {
    fn drop(&mut self) {
        if let Some(task) = self.screencast_task.take() {
            task.abort();
        }
    }
}
