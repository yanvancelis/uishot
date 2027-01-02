use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use tokio::runtime::Runtime;
use tokio::sync::Mutex as AsyncMutex;
use tokio_util::sync::CancellationToken;
use uishot_cdp::{
    capture_batch, discover_all_browsers, discover_browser, discover_localhost_services,
    discover_routes, download_chrome_for_testing, probe_browser_version, BrowserBinary,
    DownloadProgress, LiveFrame, LiveSession,
};
use uishot_core::{
    assert_capture_url, default_presets, default_purpose_presets, normalize_url,
    resolve_custom_viewport, CaptureEvent, CaptureRequest, CustomPresetInput, DiscoveredRoute,
    OutputFormat, PrintScale, PrintTheme, RouteCrawlEvent, RouteCrawlRequest,
};
use uishot_imaging::create_zip_from_files;

uniffi::setup_scaffolding!();

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum FfiError {
    #[error("{message}")]
    Message { message: String },
}

impl From<String> for FfiError {
    fn from(message: String) -> Self {
        Self::Message { message }
    }
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiPreset {
    pub id: String,
    pub label: String,
    pub hint: String,
    pub width: u32,
    pub height: u32,
    pub mobile: bool,
    pub group: String,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiPurposePreset {
    pub id: String,
    pub name: String,
    pub description: String,
    pub preset_ids: Vec<String>,
    pub include_window: bool,
    pub custom_width: Option<u32>,
    pub custom_height: Option<u32>,
    pub themes: Vec<String>,
    pub scale: u8,
    pub full_page: bool,
    pub format: String,
    pub optimize_png: bool,
    pub recording_quality: Option<String>,
    pub video_export_profile: Option<String>,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiCustomPreset {
    pub id: String,
    pub label: String,
    pub target_width: u32,
    pub target_height: u32,
    pub preserve_css_viewport: bool,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiResolvedCustom {
    pub css_width: u32,
    pub css_height: u32,
    pub device_scale_factor: f64,
    pub mobile: bool,
    pub scale_label: String,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiCaptureRequest {
    pub url: String,
    pub preset_ids: Vec<String>,
    pub custom_presets: Vec<FfiCustomPreset>,
    pub themes: Vec<String>,
    pub scale: u8,
    pub wait_ms: u64,
    pub full_page: bool,
    pub open_selector: Option<String>,
    pub cookie_header: Option<String>,
    pub format: String,
    pub optimize_png: bool,
    pub concurrency: u32,
    pub output_dir: Option<String>,
    pub inherit_live_cookies: bool,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiCapturedShot {
    pub filename: String,
    pub file_path: String,
    pub thumbnail_path: String,
    pub mime: String,
    pub preset_id: String,
    pub theme: String,
    pub scale: u8,
    pub css_width: u32,
    pub css_height: u32,
    pub pixel_width: u32,
    pub pixel_height: u32,
    pub bytes_len: u64,
    pub elapsed_ms: u64,
}

#[derive(Debug, Clone, uniffi::Enum)]
pub enum FfiCaptureEvent {
    Start {
        total: u32,
        engine: String,
    },
    Progress {
        index: u32,
        total: u32,
        done: u32,
        preset_id: String,
        theme: String,
        label: String,
    },
    Shot {
        index: u32,
        total: u32,
        done: u32,
        preset_id: String,
        theme: String,
        label: String,
        shot: FfiCapturedShot,
    },
    Done {
        total: u32,
        done: u32,
        elapsed_ms: u64,
        engine: String,
        output_dir: String,
    },
    Cancelled {
        done: u32,
        total: u32,
    },
    Error {
        error: String,
    },
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiZipEntry {
    pub filename: String,
    pub file_path: String,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiLiveFrame {
    pub jpeg_data: Vec<u8>,
    pub css_width: u32,
    pub css_height: u32,
    pub current_url: String,
    pub can_go_back: bool,
    pub can_go_forward: bool,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiPointInspection {
    pub label: Option<String>,
    pub selector: Option<String>,
    pub tag: Option<String>,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiLocalhostService {
    pub port: u16,
    pub url: String,
    pub display_address: String,
    pub title: String,
    pub process_name: String,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiBrowserInfo {
    pub name: String,
    pub path: String,
    pub source: String,
    pub version: Option<String>,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiDownloadProgress {
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
    pub phase: String,
}

#[uniffi::export(callback_interface)]
pub trait CaptureEventListener: Send + Sync {
    fn on_event(&self, event: FfiCaptureEvent);
}

#[uniffi::export(callback_interface)]
pub trait LiveFrameListener: Send + Sync {
    fn on_frame(&self, frame: FfiLiveFrame);
}

#[uniffi::export(callback_interface)]
pub trait BrowserDownloadListener: Send + Sync {
    fn on_progress(&self, progress: FfiDownloadProgress);
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiRouteCrawlRequest {
    pub url: String,
    pub max_depth: u8,
    pub max_routes: u32,
    pub include_sitemap: bool,
    pub cookie_header: Option<String>,
    pub inherit_live_cookies: bool,
}

#[derive(Debug, Clone, uniffi::Record)]
pub struct FfiDiscoveredRoute {
    pub url: String,
    pub path: String,
    pub parent_path: Option<String>,
    pub title: String,
    pub depth: u8,
    pub source: String,
    pub pattern: Option<String>,
    pub collapsed_count: u32,
}

#[derive(Debug, Clone, uniffi::Enum)]
pub enum FfiRouteCrawlEvent {
    Progress {
        visited: u32,
        discovered: u32,
        current_path: String,
    },
    RouteFound {
        route: FfiDiscoveredRoute,
    },
    Done {
        routes: Vec<FfiDiscoveredRoute>,
        elapsed_ms: u64,
    },
    Cancelled {
        routes: Vec<FfiDiscoveredRoute>,
    },
    Error {
        error: String,
    },
}

#[uniffi::export(callback_interface)]
pub trait RouteCrawlEventListener: Send + Sync {
    fn on_event(&self, event: FfiRouteCrawlEvent);
}

fn map_route(r: DiscoveredRoute) -> FfiDiscoveredRoute {
    FfiDiscoveredRoute {
        url: r.url,
        path: r.path,
        parent_path: r.parent_path,
        title: r.title,
        depth: r.depth,
        source: r.source,
        pattern: r.pattern,
        collapsed_count: r.collapsed_count,
    }
}

fn map_crawl_event(evt: RouteCrawlEvent) -> FfiRouteCrawlEvent {
    match evt {
        RouteCrawlEvent::Progress {
            visited,
            discovered,
            current_path,
        } => FfiRouteCrawlEvent::Progress {
            visited: visited as u32,
            discovered: discovered as u32,
            current_path,
        },
        RouteCrawlEvent::RouteFound { route } => FfiRouteCrawlEvent::RouteFound {
            route: map_route(route),
        },
        RouteCrawlEvent::Done { routes, elapsed_ms } => FfiRouteCrawlEvent::Done {
            routes: routes.into_iter().map(map_route).collect(),
            elapsed_ms,
        },
        RouteCrawlEvent::Cancelled { routes } => FfiRouteCrawlEvent::Cancelled {
            routes: routes.into_iter().map(map_route).collect(),
        },
        RouteCrawlEvent::Error { error } => FfiRouteCrawlEvent::Error { error },
    }
}

fn map_browser_info(bin: BrowserBinary) -> FfiBrowserInfo {
    let version = probe_browser_version(&bin);
    FfiBrowserInfo {
        name: bin.name,
        path: bin.path.to_string_lossy().to_string(),
        source: bin.source.as_str().to_string(),
        version,
    }
}

fn map_event(event: CaptureEvent) -> FfiCaptureEvent {
    match event {
        CaptureEvent::Start { total, engine } => FfiCaptureEvent::Start {
            total: total as u32,
            engine,
        },
        CaptureEvent::Progress {
            index,
            total,
            done,
            preset_id,
            theme,
            label,
        } => FfiCaptureEvent::Progress {
            index: index as u32,
            total: total as u32,
            done: done as u32,
            preset_id,
            theme: theme.as_str().to_string(),
            label,
        },
        CaptureEvent::Shot {
            index,
            total,
            done,
            preset_id,
            theme,
            label,
            shot,
        } => FfiCaptureEvent::Shot {
            index: index as u32,
            total: total as u32,
            done: done as u32,
            preset_id,
            theme: theme.as_str().to_string(),
            label,
            shot: FfiCapturedShot {
                filename: shot.filename,
                file_path: shot.file_path,
                thumbnail_path: shot.thumbnail_path,
                mime: shot.mime,
                preset_id: shot.preset_id,
                theme: shot.theme.as_str().to_string(),
                scale: shot.scale,
                css_width: shot.css_width,
                css_height: shot.css_height,
                pixel_width: shot.pixel_width,
                pixel_height: shot.pixel_height,
                bytes_len: shot.bytes_len,
                elapsed_ms: shot.elapsed_ms,
            },
        },
        CaptureEvent::Done {
            total,
            done,
            elapsed_ms,
            engine,
            output_dir,
        } => FfiCaptureEvent::Done {
            total: total as u32,
            done: done as u32,
            elapsed_ms,
            engine,
            output_dir,
        },
        CaptureEvent::Cancelled { done, total } => FfiCaptureEvent::Cancelled {
            done: done as u32,
            total: total as u32,
        },
        CaptureEvent::Error { error } => FfiCaptureEvent::Error { error },
    }
}

fn convert_request(
    req: &FfiCaptureRequest,
    preferred_browser: Option<PathBuf>,
) -> Result<CaptureRequest, FfiError> {
    let normalized = normalize_url(&req.url);
    let url = assert_capture_url(&normalized, None).map_err(|e| FfiError::Message {
        message: e.to_string(),
    })?;
    let scale = PrintScale::new(req.scale).map_err(|e| FfiError::Message {
        message: e.to_string(),
    })?;
    let format = OutputFormat::parse(&req.format).unwrap_or(OutputFormat::Png);
    let themes: Vec<PrintTheme> = req
        .themes
        .iter()
        .filter_map(|t| PrintTheme::parse(t))
        .collect();

    Ok(CaptureRequest {
        url: url.to_string(),
        preset_ids: req.preset_ids.clone(),
        custom_presets: req
            .custom_presets
            .iter()
            .map(|c| CustomPresetInput {
                id: c.id.clone(),
                label: c.label.clone(),
                target_width: c.target_width,
                target_height: c.target_height,
                preserve_css_viewport: c.preserve_css_viewport,
            })
            .collect(),
        themes,
        scale,
        wait_ms: req.wait_ms,
        full_page: req.full_page,
        open_selector: req.open_selector.clone(),
        cookie_header: req.cookie_header.clone(),
        format,
        optimize_png: req.optimize_png,
        concurrency: req.concurrency.clamp(1, 6) as usize,
        output_dir: req.output_dir.as_deref().map(PathBuf::from),
        browser_path: preferred_browser,
    })
}

#[derive(uniffi::Object)]
pub struct UishotEngine {
    rt: Runtime,
    active_jobs: Arc<Mutex<HashMap<String, CancellationToken>>>,
    live_session: Arc<AsyncMutex<Option<Arc<LiveSession>>>>,
    preferred_browser: Arc<Mutex<Option<PathBuf>>>,
}

#[uniffi::export]
impl UishotEngine {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        let rt = tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .worker_threads(4)
            .build()
            .expect("Falha ao criar runtime Tokio do uishot");

        Arc::new(Self {
            rt,
            active_jobs: Arc::new(Mutex::new(HashMap::new())),
            live_session: Arc::new(AsyncMutex::new(None)),
            preferred_browser: Arc::new(Mutex::new(None)),
        })
    }

    pub fn detect_browser(&self) -> Option<String> {
        let bin = discover_browser()?;
        let version = probe_browser_version(&bin).unwrap_or_default();
        if version.is_empty() {
            Some(bin.name)
        } else {
            Some(format!("{} ({})", bin.name, version))
        }
    }

    pub fn list_browsers(&self) -> Vec<FfiBrowserInfo> {
        discover_all_browsers()
            .into_iter()
            .map(map_browser_info)
            .collect()
    }

    pub fn list_localhost_services(&self) -> Vec<FfiLocalhostService> {
        self.rt.block_on(async move {
            discover_localhost_services()
                .await
                .into_iter()
                .map(|s| FfiLocalhostService {
                    port: s.port,
                    url: s.url,
                    display_address: s.display_address,
                    title: s.title,
                    process_name: s.process_name,
                })
                .collect()
        })
    }

    pub fn set_preferred_browser(&self, path: Option<String>) {
        let next = path
            .map(|p| p.trim().to_string())
            .filter(|p| !p.is_empty())
            .map(PathBuf::from);
        *self.preferred_browser.lock().unwrap() = next;
    }

    pub fn download_managed_browser(
        &self,
        listener: Box<dyn BrowserDownloadListener>,
    ) -> Result<FfiBrowserInfo, FfiError> {
        let listener: Arc<dyn BrowserDownloadListener> = Arc::from(listener);
        self.rt.block_on(async move {
            let on_progress: Arc<dyn Fn(DownloadProgress) + Send + Sync> =
                Arc::new(move |p: DownloadProgress| {
                    listener.on_progress(FfiDownloadProgress {
                        downloaded_bytes: p.downloaded_bytes,
                        total_bytes: p.total_bytes,
                        phase: p.phase,
                    });
                });
            let bin = download_chrome_for_testing(on_progress)
                .await
                .map_err(|e| FfiError::Message {
                    message: e.to_string(),
                })?;
            Ok(map_browser_info(bin))
        })
    }

    pub fn list_presets(&self) -> Vec<FfiPreset> {
        default_presets()
            .into_iter()
            .map(|p| FfiPreset {
                id: p.id,
                label: p.label,
                hint: p.hint,
                width: p.width,
                height: p.height,
                mobile: p.mobile,
                group: p.group.as_str().to_string(),
            })
            .collect()
    }

    pub fn list_purpose_presets(&self) -> Vec<FfiPurposePreset> {
        default_purpose_presets()
            .into_iter()
            .map(|p| FfiPurposePreset {
                id: p.id,
                name: p.name,
                description: p.description,
                preset_ids: p.preset_ids,
                include_window: p.include_window,
                custom_width: p.custom_width,
                custom_height: p.custom_height,
                themes: p
                    .themes
                    .into_iter()
                    .map(|t| t.as_str().to_string())
                    .collect(),
                scale: p.scale.value(),
                full_page: p.full_page,
                format: p.format.extension().to_string(),
                optimize_png: p.optimize_png,
                recording_quality: p.recording_quality,
                video_export_profile: p.video_export_profile,
            })
            .collect()
    }

    pub fn resolve_custom_preset(
        &self,
        target_width: u32,
        target_height: u32,
    ) -> FfiResolvedCustom {
        let r = resolve_custom_viewport(target_width, target_height);
        FfiResolvedCustom {
            css_width: r.css_width,
            css_height: r.css_height,
            device_scale_factor: r.device_scale_factor,
            mobile: r.mobile,
            scale_label: r.scale_label,
        }
    }

    pub fn start_batch(
        &self,
        request: FfiCaptureRequest,
        listener: Box<dyn CaptureEventListener>,
    ) -> String {
        let job_id = uuid::Uuid::new_v4().to_string();
        let cancel = CancellationToken::new();
        {
            self.active_jobs
                .lock()
                .unwrap()
                .insert(job_id.clone(), cancel.clone());
        }

        let listener: Arc<dyn CaptureEventListener> = Arc::from(listener);
        let jobs = Arc::clone(&self.active_jobs);
        let live_holder = Arc::clone(&self.live_session);
        let job_id_bg = job_id.clone();

        let preferred = self.preferred_browser.lock().unwrap().clone();

        self.rt.spawn(async move {
            let core_req = match convert_request(&request, preferred) {
                Ok(r) => r,
                Err(err) => {
                    listener.on_event(FfiCaptureEvent::Error {
                        error: err.to_string(),
                    });
                    jobs.lock().unwrap().remove(&job_id_bg);
                    return;
                }
            };

            let extra_cookies = if request.inherit_live_cookies {
                let maybe_live = live_holder.lock().await.clone();
                if let Some(live) = maybe_live {
                    live.export_cookies().await
                } else {
                    Vec::new()
                }
            } else {
                Vec::new()
            };

            let cb = {
                let listener = Arc::clone(&listener);
                Arc::new(move |evt: CaptureEvent| {
                    listener.on_event(map_event(evt));
                })
            };

            let _ = capture_batch(core_req, extra_cookies, cancel, cb).await;
            jobs.lock().unwrap().remove(&job_id_bg);
        });

        job_id
    }

    pub fn live_capture_batch(
        &self,
        request: FfiCaptureRequest,
        listener: Box<dyn CaptureEventListener>,
    ) -> String {
        let job_id = uuid::Uuid::new_v4().to_string();
        let cancel = CancellationToken::new();
        {
            self.active_jobs
                .lock()
                .unwrap()
                .insert(job_id.clone(), cancel.clone());
        }

        let listener: Arc<dyn CaptureEventListener> = Arc::from(listener);
        let jobs = Arc::clone(&self.active_jobs);
        let live_holder = Arc::clone(&self.live_session);
        let job_id_bg = job_id.clone();

        let preferred = self.preferred_browser.lock().unwrap().clone();

        self.rt.spawn(async move {
            let maybe_live = live_holder.lock().await.clone();
            let Some(live) = maybe_live else {
                listener.on_event(FfiCaptureEvent::Error {
                    error: "Preview ao vivo não está ativo. Carregue uma URL primeiro.".into(),
                });
                jobs.lock().unwrap().remove(&job_id_bg);
                return;
            };

            let core_req = match convert_request(&request, preferred) {
                Ok(r) => r,
                Err(err) => {
                    listener.on_event(FfiCaptureEvent::Error {
                        error: err.to_string(),
                    });
                    jobs.lock().unwrap().remove(&job_id_bg);
                    return;
                }
            };

            let cb = {
                let listener = Arc::clone(&listener);
                Arc::new(move |evt: CaptureEvent| {
                    listener.on_event(map_event(evt));
                })
            };

            let _ = live.capture_live_batch(core_req, cancel, cb).await;
            jobs.lock().unwrap().remove(&job_id_bg);
        });

        job_id
    }

    pub fn cancel_batch(&self, job_id: String) {
        if let Some(tok) = self.active_jobs.lock().unwrap().get(&job_id) {
            tok.cancel();
        }
    }

    pub fn start_route_crawl(
        &self,
        request: FfiRouteCrawlRequest,
        listener: Box<dyn RouteCrawlEventListener>,
    ) -> String {
        let job_id = uuid::Uuid::new_v4().to_string();
        let cancel = CancellationToken::new();
        {
            self.active_jobs
                .lock()
                .unwrap()
                .insert(job_id.clone(), cancel.clone());
        }

        let listener: Arc<dyn RouteCrawlEventListener> = Arc::from(listener);
        let jobs = Arc::clone(&self.active_jobs);
        let live_holder = Arc::clone(&self.live_session);
        let preferred = self.preferred_browser.lock().unwrap().clone();
        let job_id_bg = job_id.clone();

        self.rt.spawn(async move {
            let extra_cookies = if request.inherit_live_cookies {
                let maybe_live = live_holder.lock().await.clone();
                if let Some(live) = maybe_live {
                    live.export_cookies().await
                } else {
                    Vec::new()
                }
            } else {
                Vec::new()
            };

            let core_req = RouteCrawlRequest {
                url: request.url,
                max_depth: request.max_depth,
                max_routes: request.max_routes.clamp(1, 60) as usize,
                include_sitemap: request.include_sitemap,
                cookie_header: request.cookie_header,
                browser_path: preferred,
            };

            let cb = {
                let listener = Arc::clone(&listener);
                Arc::new(move |evt: RouteCrawlEvent| {
                    listener.on_event(map_crawl_event(evt));
                })
            };

            let _ = discover_routes(core_req, extra_cookies, cancel, cb).await;
            jobs.lock().unwrap().remove(&job_id_bg);
        });

        job_id
    }

    pub fn export_zip(
        &self,
        entries: Vec<FfiZipEntry>,
        dest_path: String,
    ) -> Result<u64, FfiError> {
        let pairs: Vec<(String, PathBuf)> = entries
            .into_iter()
            .map(|e| (e.filename, PathBuf::from(e.file_path)))
            .collect();
        create_zip_from_files(&pairs, PathBuf::from(dest_path).as_path()).map_err(|e| {
            FfiError::Message {
                message: e.to_string(),
            }
        })
    }

    pub fn live_open(
        &self,
        url: String,
        width: u32,
        height: u32,
        mobile: bool,
        theme: String,
        frame_listener: Box<dyn LiveFrameListener>,
    ) -> Result<(), FfiError> {
        let normalized = normalize_url(&url);
        let parsed = assert_capture_url(&normalized, None).map_err(|e| FfiError::Message {
            message: e.to_string(),
        })?;
        let parsed_theme = PrintTheme::parse(&theme).unwrap_or(PrintTheme::Dark);
        let listener: Arc<dyn LiveFrameListener> = Arc::from(frame_listener);

        let preferred = self.preferred_browser.lock().unwrap().clone();
        let holder = Arc::clone(&self.live_session);
        self.rt.block_on(async move {
            let mut guard = holder.lock().await;
            if let Some(old) = guard.take() {
                if let Ok(owned) = Arc::try_unwrap(old) {
                    owned.close().await;
                }
            }

            let on_frame = Arc::new(move |frame: LiveFrame| {
                listener.on_frame(FfiLiveFrame {
                    jpeg_data: frame.data,
                    css_width: frame.css_width,
                    css_height: frame.css_height,
                    current_url: frame.current_url,
                    can_go_back: frame.can_go_back,
                    can_go_forward: frame.can_go_forward,
                });
            });

            let session = LiveSession::open(
                parsed.as_str(),
                width,
                height,
                mobile,
                parsed_theme,
                preferred.as_deref(),
                on_frame,
            )
            .await
            .map_err(|e| FfiError::Message {
                message: e.to_string(),
            })?;

            *guard = Some(Arc::new(session));
            Ok(())
        })
    }

    pub fn live_navigate(&self, url: String) -> Result<(), FfiError> {
        let normalized = normalize_url(&url);
        let parsed = assert_capture_url(&normalized, None).map_err(|e| FfiError::Message {
            message: e.to_string(),
        })?;
        let holder = Arc::clone(&self.live_session);
        self.rt.block_on(async move {
            let maybe = holder.lock().await.clone();
            let Some(live) = maybe else {
                return Err(FfiError::Message {
                    message: "Sessão de preview encerrada".into(),
                });
            };
            if !live.is_alive() {
                return Err(FfiError::Message {
                    message: "Sessão de preview encerrada".into(),
                });
            }
            live.navigate(parsed.as_str())
                .await
                .map_err(|e| FfiError::Message {
                    message: e.to_string(),
                })?;
            Ok(())
        })
    }

    pub fn live_reload(&self) {
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live.reload().await;
            }
        });
    }

    pub fn live_go_back(&self) {
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live.go_back().await;
            }
        });
    }

    pub fn live_go_forward(&self) {
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live.go_forward().await;
            }
        });
    }

    pub fn live_resize(&self, width: u32, height: u32, mobile: bool) {
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live.resize(width, height, mobile).await;
            }
        });
    }

    pub fn live_set_theme(&self, theme: String) {
        let parsed = PrintTheme::parse(&theme).unwrap_or(PrintTheme::Dark);
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live.set_theme(parsed).await;
            }
        });
    }

    pub fn live_set_screencast_quality(&self, scale: f64, jpeg_quality: u8) {
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live.set_screencast_quality(scale, jpeg_quality).await;
            }
        });
    }

    pub fn live_mouse(&self, event_type: String, x: f64, y: f64, button: String, click_count: u32) {
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live
                    .dispatch_mouse(&event_type, x, y, &button, click_count)
                    .await;
            }
        });
    }

    pub fn live_wheel(&self, x: f64, y: f64, dx: f64, dy: f64) {
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live.dispatch_wheel(x, y, dx, dy).await;
            }
        });
    }

    pub fn live_key(&self, event_type: String, text: String, key: String) {
        let holder = Arc::clone(&self.live_session);
        self.rt.spawn(async move {
            if let Some(live) = holder.lock().await.clone() {
                let _ = live.dispatch_key(&event_type, &text, &key).await;
            }
        });
    }

    pub fn live_inspect_point(&self, x: f64, y: f64) -> Option<FfiPointInspection> {
        let holder = Arc::clone(&self.live_session);
        self.rt.block_on(async move {
            let live = holder.lock().await.clone()?;
            if !live.is_alive() {
                return None;
            }
            let info = live.inspect_point(x, y).await?;
            Some(FfiPointInspection {
                label: info.label,
                selector: info.selector,
                tag: info.tag,
            })
        })
    }

    pub fn live_extract_primary_colors(&self) -> Vec<String> {
        let holder = Arc::clone(&self.live_session);
        self.rt.block_on(async move {
            let Some(live) = holder.lock().await.clone() else {
                return Vec::new();
            };
            if !live.is_alive() {
                return Vec::new();
            }
            live.extract_primary_colors().await
        })
    }

    pub fn live_close(&self) {
        let holder = Arc::clone(&self.live_session);
        self.rt.block_on(async move {
            if let Some(old) = holder.lock().await.take() {
                if let Ok(owned) = Arc::try_unwrap(old) {
                    owned.close().await;
                }
            }
        });
    }
}
