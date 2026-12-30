pub mod batch;
pub mod browser;
pub mod live;
pub mod protocol;

pub use batch::capture_batch;
pub use browser::{default_runs_dir, discover_browser, probe_browser_version, BrowserBinary};
pub use live::{LiveFrame, LiveSession};

#[derive(Debug, thiserror::Error)]
pub enum CdpError {
    #[error(transparent)]
    Core(#[from] ps_core::CoreError),
    #[error(transparent)]
    Imaging(#[from] ps_imaging::ImagingError),
    #[error("Nenhum navegador Chromium encontrado (Chrome, Edge, Brave ou Chromium). Defina PRINT_STUDIO_CHROME se estiver em um caminho customizado.")]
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
    #[error("Erro interno: {0}")]
    Internal(String),
}
