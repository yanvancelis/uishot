use std::path::PathBuf;
use std::sync::Arc;

use clap::{Parser, Subcommand};
use tokio_util::sync::CancellationToken;
use uishot_cdp::{
    capture_batch, discover_all_browsers, discover_routes, download_chrome_for_testing,
    probe_browser_version, DownloadProgress,
};
use uishot_core::{
    assert_capture_url, default_presets, default_purpose_presets, find_purpose_preset,
    normalize_url, CaptureEvent, CaptureRequest, CustomPresetInput, OutputFormat, PrintScale,
    PrintTheme, RouteCrawlEvent, RouteCrawlRequest,
};
use uishot_imaging::create_zip_from_files;

#[derive(Parser)]
#[command(
    name = "uishot",
    about = "uishot CLI, capture telas em alta definição de qualquer site pelo terminal",
    version
)]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Verifica os navegadores Chromium detectados no sistema
    Doctor,
    /// Baixa e instala o Chrome for Testing gerenciado pelo uishot
    InstallBrowser,
    /// Lista os presets de resolução disponíveis
    Presets,
    /// Mapeia rotas internas (index, pai, filho) de um site ou SPA
    Map {
        /// URL inicial (http/https)
        url: String,
        /// Profundidade máxima de navegação (1 a 3)
        #[arg(long, default_value_t = 2)]
        depth: u8,
        /// Quantidade máxima de rotas descobertas (1 a 60)
        #[arg(long, default_value_t = 20)]
        max_routes: usize,
        /// Header Cookie opcional para sites autenticados
        #[arg(long)]
        cookie: Option<String>,
        /// Caminho explícito de um navegador Chromium
        #[arg(long)]
        browser: Option<PathBuf>,
    },
    /// Captura uma URL em lote (resolução × tema × DPI)
    Capture {
        /// URL alvo (http/https)
        url: String,
        /// Preset por finalidade (ex: documentacao, revisao-pr, hero-landing, redes-sociais)
        #[arg(long)]
        purpose: Option<String>,
        /// Lista de presets separados por vírgula (ex: desktop-app,mobile-app)
        #[arg(long)]
        presets: Option<String>,
        /// Temas separados por vírgula (dark,light)
        #[arg(long)]
        themes: Option<String>,
        /// DPI (1, 2 ou 3)
        #[arg(long)]
        scale: Option<u8>,
        /// Formato de saída (png ou webp)
        #[arg(long)]
        format: Option<String>,
        /// Otimizar PNG com oxipng (lossless)
        #[arg(long, default_value_t = false)]
        optimize: bool,
        /// Desativa otimização PNG mesmo se o preset --purpose ativar
        #[arg(long, default_value_t = false, conflicts_with = "optimize")]
        no_optimize: bool,
        /// Captura a página inteira verticalmente (por padrão captura apenas o viewport visível)
        #[arg(long, default_value_t = false)]
        full_page: bool,
        /// Captura apenas o viewport visível mesmo se o preset --purpose ativar página inteira
        #[arg(long, default_value_t = false, conflicts_with = "full_page")]
        no_full_page: bool,
        /// Resolução personalizada alvo no formato LxA (ex: 1920x1080) com escala automática
        #[arg(long)]
        custom: Option<String>,
        /// Espera extra (ms) após o carregamento
        #[arg(long, default_value_t = 400)]
        wait_ms: u64,
        /// Seletor CSS clicado antes do print para abrir modal/drawer
        #[arg(long)]
        open_selector: Option<String>,
        /// Header Cookie opcional para sites autenticados
        #[arg(long)]
        cookie: Option<String>,
        /// Concorrência máxima de workers CDP (1..=6)
        #[arg(long, default_value_t = 4)]
        concurrency: usize,
        /// Diretório de saída (padrão: cache do uishot)
        #[arg(long, short)]
        out: Option<PathBuf>,
        /// Caminho explícito de um navegador Chromium (ex: Microsoft Edge, Brave, Chrome)
        #[arg(long)]
        browser: Option<PathBuf>,
        /// Gera um arquivo ZIP ao final da captura
        #[arg(long, default_value_t = false)]
        zip: bool,
    },
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("warn")),
        )
        .init();

    let cli = Cli::parse();
    if let Err(err) = run(cli).await {
        eprintln!("Erro: {err}");
        std::process::exit(1);
    }
}

async fn run(cli: Cli) -> Result<(), Box<dyn std::error::Error>> {
    match cli.command {
        Commands::Doctor => {
            let browsers = discover_all_browsers();
            if browsers.is_empty() {
                eprintln!("✗ Nenhum navegador Chromium encontrado.");
                eprintln!("  Instale Google Chrome, Microsoft Edge ou Brave, defina UISHOT_CHROME");
                eprintln!("  ou execute: uishot install-browser");
                std::process::exit(1);
            }
            println!(
                "✓ {} navegador(es) Chromium encontrado(s):\n",
                browsers.len()
            );
            for (idx, bin) in browsers.iter().enumerate() {
                let marker = if idx == 0 { "*" } else { " " };
                let version = probe_browser_version(bin).unwrap_or_else(|| "desconhecida".into());
                println!("{marker} {} [{}]", bin.name, bin.source.as_str());
                println!("    Caminho: {}", bin.path.display());
                println!("    Versão:  {version}");
            }
            println!("\n* padrão automático");
            Ok(())
        }
        Commands::InstallBrowser => {
            let last_pct = Arc::new(std::sync::Mutex::new(None::<u64>));
            let last_phase = Arc::new(std::sync::Mutex::new(String::new()));
            let on_progress: Arc<dyn Fn(DownloadProgress) + Send + Sync> =
                Arc::new(move |p: DownloadProgress| {
                    let mut phase_guard = last_phase.lock().unwrap();
                    let phase_changed = *phase_guard != p.phase;
                    if phase_changed {
                        *phase_guard = p.phase.clone();
                    }
                    drop(phase_guard);

                    if let Some(pct) = p
                        .downloaded_bytes
                        .saturating_mul(100)
                        .checked_div(p.total_bytes)
                    {
                        let mut pct_guard = last_pct.lock().unwrap();
                        let pct_changed = *pct_guard != Some(pct) && (pct % 5 == 0 || pct == 100);
                        if phase_changed || pct_changed {
                            *pct_guard = Some(pct);
                            let dl_mb = p.downloaded_bytes as f64 / (1024.0 * 1024.0);
                            let tot_mb = p.total_bytes as f64 / (1024.0 * 1024.0);
                            println!("  {} ({dl_mb:.1} / {tot_mb:.1} MB, {pct}%)", p.phase);
                        }
                    } else if phase_changed {
                        println!("  {}", p.phase);
                    }
                });

            let bin = download_chrome_for_testing(on_progress).await?;
            println!("\n✓ Navegador instalado: {}", bin.name);
            println!("  Caminho: {}", bin.path.display());
            Ok(())
        }
        Commands::Presets => {
            println!("Presets de resolução (--presets):");
            for p in default_presets() {
                let mobile = if p.mobile { " [mobile]" } else { "" };
                println!(
                    "  {:<20} {:>4}×{:<4}  ({:<6})  {}{}",
                    p.id,
                    p.width,
                    p.height,
                    p.group.label(),
                    p.label,
                    mobile
                );
            }
            println!("\nPresets por finalidade (--purpose):");
            for p in default_purpose_presets() {
                let themes = p
                    .themes
                    .iter()
                    .map(|t| t.as_str())
                    .collect::<Vec<_>>()
                    .join(",");
                let devices = p.preset_ids.join(",");
                let page_mode = if p.full_page { "full-page" } else { "viewport" };
                let video = p.video_export_profile.as_deref().unwrap_or("-");
                println!(
                    "  {:<16} {:<22} {}×  {}  {}  {}  vídeo:{}  [{}]",
                    p.id,
                    p.name,
                    p.scale.value(),
                    p.format.extension().to_uppercase(),
                    page_mode,
                    themes,
                    video,
                    devices
                );
            }
            Ok(())
        }
        Commands::Map {
            url,
            depth,
            max_routes,
            cookie,
            browser,
        } => {
            let req = RouteCrawlRequest {
                url,
                max_depth: depth,
                max_routes,
                include_sitemap: true,
                cookie_header: cookie,
                browser_path: browser,
            };
            let cancel = CancellationToken::new();
            let on_event: Arc<dyn Fn(RouteCrawlEvent) + Send + Sync> = Arc::new(|evt| match evt {
                RouteCrawlEvent::Progress {
                    visited,
                    discovered,
                    current_path,
                } => {
                    eprint!("\r  Visitando {current_path} ({visited} visitadas, {discovered} encontradas)   ");
                }
                RouteCrawlEvent::Done { elapsed_ms, .. } => {
                    eprintln!(
                        "\r✓ Mapeamento concluído em {:.2}s                              ",
                        elapsed_ms as f64 / 1000.0
                    );
                }
                RouteCrawlEvent::Error { error } => {
                    eprintln!("\nErro: {error}");
                }
                _ => {}
            });

            let routes = discover_routes(req, Vec::new(), cancel, on_event).await?;
            println!("\n{} rota(s) encontrada(s):\n", routes.len());
            for r in routes {
                let indent = "  ".repeat(r.depth as usize);
                let extra = if r.collapsed_count > 0 {
                    format!(" (+{} similares)", r.collapsed_count)
                } else {
                    String::new()
                };
                let title = if r.title.is_empty() {
                    String::new()
                } else {
                    format!("  ({})", r.title)
                };
                println!("{indent}{:<28} [{}]{extra}{title}", r.path, r.source);
            }
            Ok(())
        }
        Commands::Capture {
            url,
            purpose,
            presets,
            themes,
            scale,
            format,
            optimize,
            no_optimize,
            full_page,
            no_full_page,
            custom,
            wait_ms,
            open_selector,
            cookie,
            concurrency,
            out,
            browser,
            zip,
        } => {
            let normalized = normalize_url(&url);
            let allowlist = std::env::var("CAPTURE_URL_ALLOWLIST").ok();
            let parsed_url = assert_capture_url(&normalized, allowlist.as_deref())?;

            let purpose_preset = if let Some(raw_purpose) = purpose.as_deref() {
                match find_purpose_preset(raw_purpose) {
                    Some(p) => Some(p),
                    None => {
                        let valid_ids = default_purpose_presets()
                            .into_iter()
                            .map(|p| p.id)
                            .collect::<Vec<_>>()
                            .join(", ");
                        return Err(format!(
                            "Preset por finalidade desconhecido: {raw_purpose} (válidos: {valid_ids})"
                        )
                        .into());
                    }
                }
            } else {
                None
            };

            let preset_ids: Vec<String> = if let Some(raw_presets) = presets.as_deref() {
                raw_presets
                    .split(',')
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string)
                    .collect()
            } else if let Some(p) = &purpose_preset {
                p.preset_ids.clone()
            } else {
                vec!["desktop-app".into(), "mobile-app".into()]
            };

            let parsed_themes: Vec<PrintTheme> = if let Some(raw_themes) = themes.as_deref() {
                raw_themes
                    .split(',')
                    .filter_map(PrintTheme::parse)
                    .collect()
            } else if let Some(p) = &purpose_preset {
                p.themes.clone()
            } else {
                vec![PrintTheme::Dark, PrintTheme::Light]
            };

            let parsed_scale = if let Some(s) = scale {
                PrintScale::new(s)?
            } else if let Some(p) = &purpose_preset {
                p.scale
            } else {
                PrintScale::X2
            };

            let parsed_format = if let Some(raw_fmt) = format.as_deref() {
                OutputFormat::parse(raw_fmt)
                    .ok_or_else(|| format!("Formato inválido: {raw_fmt} (use png ou webp)"))?
            } else if let Some(p) = &purpose_preset {
                p.format
            } else {
                OutputFormat::Png
            };

            let resolved_optimize = if optimize {
                true
            } else if no_optimize {
                false
            } else {
                purpose_preset
                    .as_ref()
                    .map(|p| p.optimize_png)
                    .unwrap_or(false)
            } && parsed_format == OutputFormat::Png;

            let resolved_full_page = if full_page {
                true
            } else if no_full_page {
                false
            } else {
                purpose_preset
                    .as_ref()
                    .map(|p| p.full_page)
                    .unwrap_or(false)
            };

            let mut custom_presets = Vec::new();
            if let Some(raw_custom) = custom.as_deref() {
                let normalized_custom = raw_custom.trim().to_ascii_lowercase().replace('×', "x");
                let (w_str, h_str) = normalized_custom.split_once('x').ok_or_else(|| {
                    format!("--custom inválido: {raw_custom} (use LxA, ex: 1920x1080)")
                })?;
                let target_width: u32 = w_str
                    .trim()
                    .parse()
                    .map_err(|_| format!("Largura inválida em --custom: {raw_custom}"))?;
                let target_height: u32 = h_str
                    .trim()
                    .parse()
                    .map_err(|_| format!("Altura inválida em --custom: {raw_custom}"))?;
                custom_presets.push(CustomPresetInput {
                    id: "custom".into(),
                    label: "Personalizado".into(),
                    target_width,
                    target_height,
                    preserve_css_viewport: false,
                });
            } else if let Some(p) = &purpose_preset {
                if let (Some(target_width), Some(target_height)) = (p.custom_width, p.custom_height)
                {
                    custom_presets.push(CustomPresetInput {
                        id: "custom".into(),
                        label: "Personalizado".into(),
                        target_width,
                        target_height,
                        preserve_css_viewport: false,
                    });
                }
            }

            let req = CaptureRequest {
                url: parsed_url.to_string(),
                preset_ids,
                custom_presets,
                themes: parsed_themes,
                scale: parsed_scale,
                wait_ms,
                full_page: resolved_full_page,
                open_selector,
                cookie_header: cookie,
                format: parsed_format,
                optimize_png: resolved_optimize,
                concurrency,
                output_dir: out,
                browser_path: browser,
            };

            let cancel = CancellationToken::new();
            let on_event: Arc<dyn Fn(CaptureEvent) + Send + Sync> = Arc::new(|event| match event {
                CaptureEvent::Start { total, engine } => {
                    println!("Iniciando {total} captura(s) via {engine}…");
                }
                CaptureEvent::Shot {
                    done,
                    total,
                    label,
                    shot,
                    ..
                } => {
                    let kb = shot.bytes_len as f64 / 1024.0;
                    println!(
                        "  [{done}/{total}] {label:<28} {}×{}  {:>7.1} KB  ({} ms) -> {}",
                        shot.pixel_width, shot.pixel_height, kb, shot.elapsed_ms, shot.filename
                    );
                }
                CaptureEvent::Cancelled { done, total } => {
                    println!("Cancelado ({done}/{total} concluídos).");
                }
                CaptureEvent::Error { error } => {
                    eprintln!("Erro durante captura: {error}");
                }
                CaptureEvent::Done {
                    done,
                    elapsed_ms,
                    output_dir,
                    ..
                } => {
                    println!(
                        "\n✓ {done} print(s) em {:.2}s → {output_dir}",
                        elapsed_ms as f64 / 1000.0
                    );
                }
                CaptureEvent::Progress { .. } => {}
            });

            let summary = capture_batch(req, Vec::new(), cancel, on_event).await?;

            if zip && !summary.shots.is_empty() {
                let entries: Vec<(String, PathBuf)> = summary
                    .shots
                    .iter()
                    .map(|s| (s.filename.clone(), PathBuf::from(&s.file_path)))
                    .collect();
                let zip_path = PathBuf::from(&summary.output_dir).join("prints.zip");
                let size = create_zip_from_files(&entries, &zip_path)?;
                println!(
                    "✓ ZIP criado: {} ({:.1} KB)",
                    zip_path.display(),
                    size as f64 / 1024.0
                );
            }

            Ok(())
        }
    }
}
