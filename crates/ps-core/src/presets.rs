use serde::{Deserialize, Serialize};

use crate::models::{CaptureJob, CaptureRequest};
use crate::CoreError;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PresetGroup {
    App,
    Web,
    Social,
}

impl PresetGroup {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::App => "app",
            Self::Web => "web",
            Self::Social => "social",
        }
    }

    pub fn label(&self) -> &'static str {
        match self {
            Self::App => "App",
            Self::Web => "Web",
            Self::Social => "Social",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PrintTheme {
    Dark,
    Light,
}

impl PrintTheme {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Dark => "dark",
            Self::Light => "light",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "dark" | "escuro" => Some(Self::Dark),
            "light" | "claro" => Some(Self::Light),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum OutputFormat {
    Png,
    Webp,
}

impl OutputFormat {
    pub fn extension(&self) -> &'static str {
        match self {
            Self::Png => "png",
            Self::Webp => "webp",
        }
    }

    pub fn mime(&self) -> &'static str {
        match self {
            Self::Png => "image/png",
            Self::Webp => "image/webp",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "png" => Some(Self::Png),
            "webp" => Some(Self::Webp),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(try_from = "u8", into = "u8")]
pub struct PrintScale(u8);

impl PrintScale {
    pub const X1: Self = Self(1);
    pub const X2: Self = Self(2);
    pub const X3: Self = Self(3);

    pub fn new(value: u8) -> Result<Self, CoreError> {
        match value {
            1..=3 => Ok(Self(value)),
            other => Err(CoreError::InvalidScale(other)),
        }
    }

    pub fn value(&self) -> u8 {
        self.0
    }

    pub fn as_f64(&self) -> f64 {
        self.0 as f64
    }
}

impl Default for PrintScale {
    fn default() -> Self {
        Self::X2
    }
}

impl TryFrom<u8> for PrintScale {
    type Error = CoreError;

    fn try_from(value: u8) -> Result<Self, Self::Error> {
        Self::new(value)
    }
}

impl From<PrintScale> for u8 {
    fn from(value: PrintScale) -> Self {
        value.0
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Preset {
    pub id: String,
    pub label: String,
    pub hint: String,
    pub width: u32,
    pub height: u32,
    pub mobile: bool,
    pub group: PresetGroup,
}

impl Preset {
    pub fn pixel_size(&self, scale: PrintScale) -> (u32, u32) {
        let s = scale.value() as u32;
        (self.width * s, self.height * s)
    }
}

pub fn default_presets() -> Vec<Preset> {
    vec![
        Preset {
            id: "desktop-app".into(),
            label: "Desktop app".into(),
            hint: "1440×900 · 16:10".into(),
            width: 1440,
            height: 900,
            mobile: false,
            group: PresetGroup::App,
        },
        Preset {
            id: "mobile-app".into(),
            label: "Mobile app".into(),
            hint: "390×844 · iPhone".into(),
            width: 390,
            height: 844,
            mobile: true,
            group: PresetGroup::App,
        },
        Preset {
            id: "tablet-app".into(),
            label: "Tablet".into(),
            hint: "820×1180 · iPad".into(),
            width: 820,
            height: 1180,
            mobile: true,
            group: PresetGroup::App,
        },
        Preset {
            id: "mobile-app-large".into(),
            label: "Mobile large".into(),
            hint: "430×932 · Pro Max".into(),
            width: 430,
            height: 932,
            mobile: true,
            group: PresetGroup::App,
        },
        Preset {
            id: "web-hero".into(),
            label: "Web hero".into(),
            hint: "1440×810 · 16:9".into(),
            width: 1440,
            height: 810,
            mobile: false,
            group: PresetGroup::Web,
        },
        Preset {
            id: "web-wide".into(),
            label: "Web wide".into(),
            hint: "1600×900 · banner".into(),
            width: 1600,
            height: 900,
            mobile: false,
            group: PresetGroup::Web,
        },
        Preset {
            id: "desktop-ui-hd".into(),
            label: "Desktop UI HD".into(),
            hint: "1106×1002 · prints antigos".into(),
            width: 1106,
            height: 1002,
            mobile: false,
            group: PresetGroup::Web,
        },
        Preset {
            id: "ig-portrait".into(),
            label: "Instagram 4:5".into(),
            hint: "1080×1350".into(),
            width: 1080,
            height: 1350,
            mobile: false,
            group: PresetGroup::Social,
        },
        Preset {
            id: "ig-story".into(),
            label: "Stories / Reels".into(),
            hint: "1080×1920".into(),
            width: 1080,
            height: 1920,
            mobile: false,
            group: PresetGroup::Social,
        },
        Preset {
            id: "linkedin-landscape".into(),
            label: "LinkedIn".into(),
            hint: "1200×627".into(),
            width: 1200,
            height: 627,
            mobile: false,
            group: PresetGroup::Social,
        },
    ]
}

pub fn find_preset(id: &str) -> Option<Preset> {
    default_presets().into_iter().find(|p| p.id == id)
}

pub fn build_jobs(request: &CaptureRequest) -> Result<Vec<CaptureJob>, CoreError> {
    if request.preset_ids.is_empty() {
        return Err(CoreError::EmptyPresets);
    }
    if request.themes.is_empty() {
        return Err(CoreError::EmptyThemes);
    }

    let presets = default_presets();
    let mut jobs = Vec::with_capacity(request.preset_ids.len() * request.themes.len());

    for preset_id in &request.preset_ids {
        let preset = presets
            .iter()
            .find(|p| p.id == *preset_id)
            .cloned()
            .ok_or_else(|| CoreError::UnknownPreset(preset_id.clone()))?;

        for theme in &request.themes {
            jobs.push(CaptureJob {
                url: request.url.clone(),
                preset: preset.clone(),
                theme: *theme,
                scale: request.scale,
                wait_ms: request.wait_ms.min(5_000),
                full_page: request.full_page,
                open_selector: request
                    .open_selector
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(|s| s.chars().take(300).collect()),
                format: request.format,
                optimize_png: request.optimize_png,
            });
        }
    }

    Ok(jobs)
}
