pub mod cookies;
pub mod models;
pub mod presets;
pub mod routes;
pub mod url_gate;

pub use cookies::{parse_cookie_header, CookieInput};
pub use models::{
    CaptureEvent, CaptureJob, CaptureRequest, CaptureSummary, CapturedShot, CustomPresetInput,
    MOBILE_UA, OVERLAY_SELECTOR, PRINT_THEME_QUERY, THEME_STORAGE_KEY,
};
pub use presets::{
    build_jobs, default_presets, default_purpose_presets, find_preset, find_purpose_preset,
    resolve_custom_viewport, OutputFormat, Preset, PresetGroup, PrintScale, PrintTheme,
    PurposePreset, ResolvedCustomViewport,
};
pub use routes::{
    normalize_route_url, parent_path_for, route_pattern, sort_routes_hierarchically,
    DiscoveredRoute, RouteCrawlEvent, RouteCrawlRequest,
};
pub use url_gate::{
    assert_capture_url, filename_for, is_local_host, normalize_url, slug_from_url,
    url_with_print_theme, UrlGateError,
};

#[derive(Debug, thiserror::Error)]
pub enum CoreError {
    #[error(transparent)]
    Url(#[from] UrlGateError),
    #[error("Escolha ao menos uma resolução")]
    EmptyPresets,
    #[error("Escolha ao menos um tema")]
    EmptyThemes,
    #[error("Preset desconhecido: {0}")]
    UnknownPreset(String),
    #[error("Escala inválida: {0} (use 1, 2 ou 3)")]
    InvalidScale(u8),
}
