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

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ResolvedCustomViewport {
    pub css_width: u32,
    pub css_height: u32,
    pub device_scale_factor: f64,
    pub mobile: bool,
    pub scale_label: String,
}

fn format_scale_label(scale: f64) -> String {
    let rounded = (scale * 100.0).round() / 100.0;
    if (rounded.fract()).abs() < 0.01 {
        format!("{}×", rounded as u32)
    } else if ((rounded * 10.0).fract()).abs() < 0.01 {
        format!("{:.1}×", rounded)
    } else {
        format!("{:.2}×", rounded)
    }
}

/// Calcula o viewport CSS ideal e o `deviceScaleFactor` automático para uma resolução alvo `L×A`,
/// preservando o layout responsivo correto da proporção desejada.
pub fn resolve_custom_viewport(target_w: u32, target_h: u32) -> ResolvedCustomViewport {
    let tw = target_w.clamp(240, 7_680);
    let th = target_h.clamp(240, 7_680);
    let ratio = tw as f64 / th as f64;

    let (ideal_css_w, min_css_w, max_css_w, mobile) = if ratio < 0.72 {
        (390.0, 320.0, 500.0, true)
    } else if ratio <= 1.15 {
        (540.0, 360.0, 960.0, ratio < 0.85 && tw <= 1_200)
    } else {
        (1_280.0, 960.0, 1_920.0, false)
    };

    const CANDIDATES: [f64; 6] = [3.0, 2.5, 2.0, 1.5, 1.25, 1.0];
    let mut best: Option<(f64, bool, f64)> = None; // (scale, is_exact_div, distance)

    for s in CANDIDATES {
        let cw = tw as f64 / s;
        let ch = th as f64 / s;
        if cw < min_css_w || cw > max_css_w || ch < 240.0 {
            continue;
        }
        let exact = (cw.fract()).abs() < 1e-6 && (ch.fract()).abs() < 1e-6;
        let dist = (cw - ideal_css_w).abs();
        let better = match best {
            None => true,
            Some((_, best_exact, best_dist)) => {
                (exact && !best_exact) || (exact == best_exact && dist < best_dist)
            }
        };
        if better {
            best = Some((s, exact, dist));
        }
    }

    let chosen_scale = match best {
        Some((s, _, _)) => s,
        None => {
            let raw = (tw as f64 / ideal_css_w).clamp(1.0, 3.0);
            ((raw * 4.0).round() / 4.0).clamp(1.0, 3.0)
        }
    };

    let css_width = ((tw as f64 / chosen_scale).round() as u32).max(240);
    let css_height = ((th as f64 / chosen_scale).round() as u32).max(240);
    let device_scale_factor = tw as f64 / css_width as f64;
    let scale_label = format_scale_label(device_scale_factor);

    ResolvedCustomViewport {
        css_width,
        css_height,
        device_scale_factor,
        mobile,
        scale_label,
    }
}

pub fn find_preset(id: &str) -> Option<Preset> {
    default_presets().into_iter().find(|p| p.id == id)
}

/// Preset por finalidade que agrupa configuração completa de captura e vídeo,
/// alinhado ao futuro esquema `uishot.toml`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PurposePreset {
    pub id: String,
    pub name: String,
    pub description: String,
    pub preset_ids: Vec<String>,
    #[serde(default)]
    pub include_window: bool,
    #[serde(default)]
    pub custom_width: Option<u32>,
    #[serde(default)]
    pub custom_height: Option<u32>,
    pub themes: Vec<PrintTheme>,
    pub scale: PrintScale,
    #[serde(default)]
    pub full_page: bool,
    pub format: OutputFormat,
    #[serde(default)]
    pub optimize_png: bool,
    #[serde(default)]
    pub recording_quality: Option<String>,
    #[serde(default)]
    pub video_export_profile: Option<String>,
}

pub fn default_purpose_presets() -> Vec<PurposePreset> {
    vec![
        PurposePreset {
            id: "documentacao".into(),
            name: "Documentação".into(),
            description: "Desktop e janela em página inteira, PNG otimizado 2× em claro e escuro."
                .into(),
            preset_ids: vec!["desktop-app".into()],
            include_window: true,
            custom_width: None,
            custom_height: None,
            themes: vec![PrintTheme::Light, PrintTheme::Dark],
            scale: PrintScale::X2,
            full_page: true,
            format: OutputFormat::Png,
            optimize_png: true,
            recording_quality: Some("high".into()),
            video_export_profile: Some("web".into()),
        },
        PurposePreset {
            id: "revisao-pr".into(),
            name: "Revisão de PR".into(),
            description: "Desktop e mobile leves em WebP 1× para anexar rápido em pull requests."
                .into(),
            preset_ids: vec!["desktop-app".into(), "mobile-app".into()],
            include_window: false,
            custom_width: None,
            custom_height: None,
            themes: vec![PrintTheme::Light, PrintTheme::Dark],
            scale: PrintScale::X1,
            full_page: false,
            format: OutputFormat::Webp,
            optimize_png: false,
            recording_quality: Some("web".into()),
            video_export_profile: Some("social".into()),
        },
        PurposePreset {
            id: "hero-landing".into(),
            name: "Hero de landing page".into(),
            description: "Web hero e banner wide em 2× Retina nos temas claro e escuro.".into(),
            preset_ids: vec!["web-hero".into(), "web-wide".into()],
            include_window: false,
            custom_width: None,
            custom_height: None,
            themes: vec![PrintTheme::Light, PrintTheme::Dark],
            scale: PrintScale::X2,
            full_page: false,
            format: OutputFormat::Png,
            optimize_png: false,
            recording_quality: Some("ultra".into()),
            video_export_profile: Some("retina".into()),
        },
        PurposePreset {
            id: "redes-sociais".into(),
            name: "Redes sociais".into(),
            description: "Instagram 4:5, Stories/Reels e LinkedIn em 2× no tema escuro.".into(),
            preset_ids: vec![
                "ig-portrait".into(),
                "ig-story".into(),
                "linkedin-landscape".into(),
            ],
            include_window: false,
            custom_width: None,
            custom_height: None,
            themes: vec![PrintTheme::Dark],
            scale: PrintScale::X2,
            full_page: false,
            format: OutputFormat::Png,
            optimize_png: false,
            recording_quality: Some("high".into()),
            video_export_profile: Some("social".into()),
        },
    ]
}

pub fn find_purpose_preset(id: &str) -> Option<PurposePreset> {
    let needle = id.trim().to_ascii_lowercase();
    if needle.is_empty() {
        return None;
    }
    default_purpose_presets()
        .into_iter()
        .find(|p| p.id.to_ascii_lowercase() == needle)
}

pub fn build_jobs(request: &CaptureRequest) -> Result<Vec<CaptureJob>, CoreError> {
    if request.preset_ids.is_empty() && request.custom_presets.is_empty() {
        return Err(CoreError::EmptyPresets);
    }
    if request.themes.is_empty() {
        return Err(CoreError::EmptyThemes);
    }

    let presets = default_presets();
    let total_presets = request.preset_ids.len() + request.custom_presets.len();
    let mut jobs = Vec::with_capacity(total_presets * request.themes.len());
    let wait_ms = request.wait_ms.min(5_000);
    let open_selector: Option<String> = request
        .open_selector
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.chars().take(300).collect());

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
                device_scale_factor: request.scale.as_f64(),
                exact_pixel_size: None,
                wait_ms,
                full_page: request.full_page,
                open_selector: open_selector.clone(),
                format: request.format,
                optimize_png: request.optimize_png,
            });
        }
    }

    for custom in &request.custom_presets {
        let tw = custom.target_width.clamp(240, 7_680);
        let th = custom.target_height.clamp(240, 7_680);

        let (css_w, css_h, dsf, scale_u8, mobile, exact_pixel_size, hint) =
            if custom.preserve_css_viewport {
                let is_mobile = tw < 600 && th > tw;
                let s = request.scale.value();
                (
                    tw,
                    th,
                    request.scale.as_f64(),
                    s,
                    is_mobile,
                    None,
                    format!("{tw}×{th} · {s}×"),
                )
            } else {
                let resolved = resolve_custom_viewport(tw, th);
                let s = resolved.device_scale_factor.round().clamp(1.0, 3.0) as u8;
                (
                    resolved.css_width,
                    resolved.css_height,
                    resolved.device_scale_factor,
                    s,
                    resolved.mobile,
                    if request.full_page {
                        None
                    } else {
                        Some((tw, th))
                    },
                    format!("{tw}×{th} · {}", resolved.scale_label),
                )
            };

        let synth_preset = Preset {
            id: if custom.id.trim().is_empty() {
                "custom".into()
            } else {
                custom.id.trim().to_string()
            },
            label: if custom.label.trim().is_empty() {
                "Personalizado".into()
            } else {
                custom.label.trim().to_string()
            },
            hint,
            width: css_w,
            height: css_h,
            mobile,
            group: PresetGroup::App,
        };

        for theme in &request.themes {
            jobs.push(CaptureJob {
                url: request.url.clone(),
                preset: synth_preset.clone(),
                theme: *theme,
                scale: PrintScale::new(scale_u8).unwrap_or(PrintScale::X2),
                device_scale_factor: dsf,
                exact_pixel_size,
                wait_ms,
                full_page: request.full_page,
                open_selector: open_selector.clone(),
                format: request.format,
                optimize_png: request.optimize_png,
            });
        }
    }

    Ok(jobs)
}
