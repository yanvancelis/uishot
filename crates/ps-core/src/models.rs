use std::path::PathBuf;

use serde::{Deserialize, Serialize};

use crate::presets::{OutputFormat, Preset, PrintScale, PrintTheme};

pub const THEME_STORAGE_KEY: &str = "print-studio-theme";
pub const PRINT_THEME_QUERY: &str = "print_theme";

pub const MOBILE_UA: &str =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1";

pub const OVERLAY_SELECTOR: &str = concat!(
    r#"[aria-modal="true"],"#,
    r#"[role="dialog"],"#,
    r#"[data-slot="sheet-portal"],"#,
    r#"[data-slot="dialog-portal"],"#,
    r#"[data-slot="drawer-portal"],"#,
    r#"[data-slot="alert-dialog-portal"],"#,
    r#"[data-slot="drawer-popup"],"#,
    r#"[data-slot="drawer-overlay"],"#,
    r#"[data-slot="drawer-content"],"#,
    r#"[data-slot="sheet-content"],"#,
    r#"[data-slot="drawer"],"#,
    r#"[data-print-drawer],"#,
    r#"[data-base-ui-portal]"#
);

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CustomPresetInput {
    pub id: String,
    pub label: String,
    pub target_width: u32,
    pub target_height: u32,
    #[serde(default)]
    pub preserve_css_viewport: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CaptureRequest {
    pub url: String,
    pub preset_ids: Vec<String>,
    pub custom_presets: Vec<CustomPresetInput>,
    pub themes: Vec<PrintTheme>,
    pub scale: PrintScale,
    pub wait_ms: u64,
    pub full_page: bool,
    pub open_selector: Option<String>,
    pub cookie_header: Option<String>,
    pub format: OutputFormat,
    pub optimize_png: bool,
    pub concurrency: usize,
    pub output_dir: Option<PathBuf>,
    #[serde(default)]
    pub browser_path: Option<PathBuf>,
}

impl Default for CaptureRequest {
    fn default() -> Self {
        Self {
            url: String::new(),
            preset_ids: vec!["desktop-app".into(), "mobile-app".into()],
            custom_presets: Vec::new(),
            themes: vec![PrintTheme::Dark, PrintTheme::Light],
            scale: PrintScale::X2,
            wait_ms: 400,
            full_page: false,
            open_selector: None,
            cookie_header: None,
            format: OutputFormat::Png,
            optimize_png: false,
            concurrency: 4,
            output_dir: None,
            browser_path: None,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CaptureJob {
    pub url: String,
    pub preset: Preset,
    pub theme: PrintTheme,
    pub scale: PrintScale,
    pub device_scale_factor: f64,
    pub exact_pixel_size: Option<(u32, u32)>,
    pub wait_ms: u64,
    pub full_page: bool,
    pub open_selector: Option<String>,
    pub format: OutputFormat,
    pub optimize_png: bool,
}

impl CaptureJob {
    pub fn label(&self) -> String {
        format!("{} · {}", self.preset.label, self.theme.as_str())
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CapturedShot {
    pub filename: String,
    pub file_path: String,
    pub thumbnail_path: String,
    pub mime: String,
    pub preset_id: String,
    pub theme: PrintTheme,
    pub scale: u8,
    pub css_width: u32,
    pub css_height: u32,
    pub pixel_width: u32,
    pub pixel_height: u32,
    pub bytes_len: u64,
    pub elapsed_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "lowercase")]
pub enum CaptureEvent {
    Start {
        total: usize,
        engine: String,
    },
    Progress {
        index: usize,
        total: usize,
        done: usize,
        preset_id: String,
        theme: PrintTheme,
        label: String,
    },
    Shot {
        index: usize,
        total: usize,
        done: usize,
        preset_id: String,
        theme: PrintTheme,
        label: String,
        shot: CapturedShot,
    },
    Done {
        total: usize,
        done: usize,
        elapsed_ms: u64,
        engine: String,
        output_dir: String,
    },
    Cancelled {
        done: usize,
        total: usize,
    },
    Error {
        error: String,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CaptureSummary {
    pub output_dir: String,
    pub shots: Vec<CapturedShot>,
    pub elapsed_ms: u64,
    pub cancelled: bool,
}
