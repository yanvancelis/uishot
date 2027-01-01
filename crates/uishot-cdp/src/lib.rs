pub mod batch;
pub mod browser;
pub mod crawl;
pub mod download;
pub mod live;
pub mod localhost;
pub mod protocol;

pub use batch::capture_batch;
pub use browser::{
    default_runs_dir, discover_all_browsers, discover_browser, probe_browser_version,
    resolve_browser, BrowserBinary, BrowserSource,
};
pub use crawl::discover_routes;
pub use download::{
    current_cft_platform, download_chrome_for_testing, find_managed_browser, managed_browser_dir,
    DownloadProgress,
};
pub use live::{LiveFrame, LiveSession, PointInspection};
pub use localhost::{discover_localhost_services, LocalhostService};

#[derive(Debug, thiserror::Error)]
pub enum CdpError {
    #[error(transparent)]
    Core(#[from] uishot_core::CoreError),
    #[error(transparent)]
    Imaging(#[from] uishot_imaging::ImagingError),
    #[error("Nenhum navegador Chromium encontrado (Chrome, Edge, Brave ou Chromium). Defina UISHOT_CHROME se estiver em um caminho customizado.")]
    BrowserNotFound,
    #[error("Falha ao iniciar navegador: {0}")]
    Launch(String),
    #[error("Erro WebSocket CDP: {0}")]
    WebSocket(String),
    #[error("Erro de protocolo CDP: {0}")]
    Protocol(String),
    #[error("Timeout CDP em {0}")]
    Timeout(String),
    #[error("Conexão CDP encerrada")]
    Disconnected,
    #[error("Erro ao executar JS na página: {0}")]
    JsEval(String),
    #[error("Captura cancelada")]
    Cancelled,
    #[error("Erro de IO: {0}")]
    Io(#[from] std::io::Error),
    #[error("Falha ao baixar Chromium: {0}")]
    Download(String),
    #[error("Erro interno: {0}")]
    Internal(String),
}
