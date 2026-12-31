use std::path::PathBuf;
use std::sync::Arc;

use clap::{Parser, Subcommand};
use ps_cdp::{capture_batch, discover_browser, probe_browser_version};
use ps_core::{
    assert_capture_url, default_presets, normalize_url, CaptureEvent, CaptureRequest,
    CustomPresetInput, OutputFormat, PrintScale, PrintTheme,
};
use ps_imaging::create_zip_from_files;
use tokio_util::sync::CancellationToken;

#[derive(Parser)]
#[command(
    name = "ps-cli",
    about = "Print Studio CLI — captura HD em paralelo via Rust + CDP",
    version
)]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Verifica o navegador Chromium detectado no sistema
    Doctor,
    /// Lista os presets de resolução disponíveis
    Presets,
    /// Captura uma URL em lote (resolução × tema × DPI)
    Capture {
        /// URL alvo (http/https)
        url: String,
        /// Lista de presets separados por vírgula (ex: desktop-app,mobile-app)
        #[arg(long, default_value = "desktop-app,mobile-app")]
        presets: String,
        /// Temas separados por vírgula (dark,light)
        #[arg(long, default_value = "dark,light")]
        themes: String,
        /// DPI (1, 2 ou 3)
        #[arg(long, default_value_t = 2)]
        scale: u8,
        /// Formato de saída (png ou webp)
        #[arg(long, default_value = "png")]
        format: String,
        /// Otimizar PNG com oxipng (lossless)
        #[arg(long, default_value_t = false)]
        optimize: bool,
        /// Captura a página inteira verticalmente (por padrão captura apenas o viewport visível)
        #[arg(long, default_value_t = false)]
        full_page: bool,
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
        /// Diretório de saída (padrão: cache do Print Studio)
        #[arg(long, short)]
        out: Option<PathBuf>,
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
            match discover_browser() {
                Some(bin) => {
                    let version = probe_browser_version(&bin).unwrap_or_else(|| "desconhecida".into());
                    println!("✓ Navegador encontrado: {}", bin.name);
                    println!("  Caminho: {}", bin.path.display());
                    println!("  Versão:  {version}");
                }
                None => {
                    eprintln!("✗ Nenhum navegador Chromium encontrado.");
                    eprintln!("  Instale Google Chrome, Brave ou Microsoft Edge, ou defina PRINT_STUDIO_CHROME.");
                    std::process::exit(1);
                }
            }
            Ok(())
        }
        Commands::Presets => {
            for p in default_presets() {
                let mobile = if p.mobile { " [mobile]" } else { "" };
                println!(
                    "{:<20} {:>4}×{:<4}  ({:<6})  {}{}",
                    p.id,
                    p.width,
                    p.height,
                    p.group.label(),
                    p.label,
                    mobile
                );
            }
            Ok(())
        }
        Commands::Capture {
            url,
            presets,
            themes,
            scale,
            format,
            optimize,
            full_page,
            custom,
            wait_ms,
            open_selector,
            cookie,
            concurrency,
            out,
            zip,
        } => {
            let normalized = normalize_url(&url);
            let allowlist = std::env::var("CAPTURE_URL_ALLOWLIST").ok();
            let parsed_url = assert_capture_url(&normalized, allowlist.as_deref())?;

            let preset_ids: Vec<String> = presets
                .split(',')
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .collect();

            let parsed_themes: Vec<PrintTheme> = themes
                .split(',')
                .filter_map(PrintTheme::parse)
                .collect();

            let parsed_scale = PrintScale::new(scale)?;
            let parsed_format = OutputFormat::parse(&format)
                .ok_or_else(|| format!("Formato inválido: {format} (use png ou webp)"))?;

            let mut custom_presets = Vec::new();
            if let Some(raw_custom) = custom.as_deref() {
                let normalized_custom = raw_custom.trim().to_ascii_lowercase().replace('×', "x");
                let (w_str, h_str) = normalized_custom
                    .split_once('x')
                    .ok_or_else(|| format!("--custom inválido: {raw_custom} (use LxA, ex: 1920x1080)"))?;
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
            }

            let req = CaptureRequest {
                url: parsed_url.to_string(),
                preset_ids,
                custom_presets,
                themes: parsed_themes,
                scale: parsed_scale,
                wait_ms,
                full_page,
                open_selector,
                cookie_header: cookie,
                format: parsed_format,
                optimize_png: optimize,
                concurrency,
                output_dir: out,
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
