use std::path::PathBuf;
use std::time::Duration;

use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio_util::sync::CancellationToken;
use uishot_cdp::{capture_batch, discover_browser, discover_routes};
use uishot_core::{
    CaptureEvent, CaptureRequest, CustomPresetInput, OutputFormat, PrintScale, PrintTheme,
    RouteCrawlEvent, RouteCrawlRequest,
};
use uishot_imaging::{create_zip_from_files, read_png_dimensions};

const TEST_HTML: &str = r#"<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8" />
  <title>uishot Test</title>
  <style>
    :root { --bg: #f5f5f7; --fg: #1d1d1f; --card: #ffffff; }
    html.dark { --bg: #111113; --fg: #f5f5f7; --card: #1d1d20; }
    body {
      margin: 0; font-family: -apple-system, system-ui, sans-serif;
      background: var(--bg); color: var(--fg); min-height: 1200px;
    }
    header { padding: 32px; background: var(--card); border-bottom: 1px solid rgba(128,128,128,.2); }
    .hero { padding: 48px 32px; }
    .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 16px; padding: 0 32px 64px; }
    .card { padding: 24px; border-radius: 12px; background: var(--card); }
    #modal {
      display: none; position: fixed; inset: 40px; padding: 24px;
      border-radius: 16px; background: #0a84ff; color: white; z-index: 9999;
    }
    #modal.open { display: block; }
  </style>
</head>
<body>
  <header><h1>uishot E2E</h1></header>
  <section class="hero">
    <p>Página local de teste para captura paralela em Rust + CDP.</p>
    <button id="open-btn" onclick="document.getElementById('modal').classList.add('open'); document.getElementById('modal').setAttribute('role','dialog');">
      Abrir modal
    </button>
  </section>
  <section class="grid">
    <div class="card">Card 1</div>
    <div class="card">Card 2</div>
    <div class="card">Card 3</div>
    <div class="card">Card 4</div>
  </section>
  <div id="modal"><h2>Modal Aberto!</h2></div>
</body>
</html>
"#;

async fn start_test_server() -> String {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        while let Ok((mut stream, _)) = listener.accept().await {
            tokio::spawn(async move {
                let mut buf = [0u8; 2048];
                let _ = stream.read(&mut buf).await;
                let resp = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    TEST_HTML.len(),
                    TEST_HTML
                );
                let _ = stream.write_all(resp.as_bytes()).await;
            });
        }
    });
    format!("http://{addr}/dashboard")
}

#[tokio::test]
async fn e2e_parallel_capture_modal_and_zip() {
    if discover_browser().is_none() {
        eprintln!("Pulando teste E2E: nenhum Chromium encontrado.");
        return;
    }

    let url = start_test_server().await;
    let out_dir = std::env::temp_dir().join(format!("uishot-e2e-{}", uuid::Uuid::new_v4()));
    let _ = std::fs::remove_dir_all(&out_dir);

    let req = CaptureRequest {
        url: url.clone(),
        preset_ids: vec!["desktop-app".into(), "mobile-app".into()],
        custom_presets: vec![CustomPresetInput {
            id: "custom".into(),
            label: "Personalizado".into(),
            target_width: 1920,
            target_height: 1080,
            preserve_css_viewport: false,
        }],
        themes: vec![PrintTheme::Dark, PrintTheme::Light],
        scale: PrintScale::X2,
        wait_ms: 150,
        full_page: false,
        open_selector: None,
        cookie_header: Some("session=abc123".into()),
        format: OutputFormat::Png,
        optimize_png: false,
        concurrency: 4,
        output_dir: Some(out_dir.clone()),
        browser_path: None,
    };

    let cancel = CancellationToken::new();
    let on_event = std::sync::Arc::new(|_evt: CaptureEvent| {});
    let summary = capture_batch(req, Vec::new(), cancel, on_event)
        .await
        .expect("captura paralela deve funcionar");

    assert!(!summary.cancelled);
    assert_eq!(summary.shots.len(), 6);

    let desktop_shot = summary
        .shots
        .iter()
        .find(|s| s.preset_id == "desktop-app" && s.theme == PrintTheme::Dark)
        .unwrap();
    let bytes = std::fs::read(&desktop_shot.file_path).unwrap();
    let (w, h) = read_png_dimensions(&bytes).unwrap();
    assert_eq!(
        (w, h),
        (2880, 1800),
        "captura padrão deve ser viewport exato 2880×1800, obteve {w}×{h}"
    );
    assert!(std::path::Path::new(&desktop_shot.thumbnail_path).exists());

    let custom_shot = summary
        .shots
        .iter()
        .find(|s| s.preset_id == "custom" && s.theme == PrintTheme::Light)
        .unwrap();
    let custom_bytes = std::fs::read(&custom_shot.file_path).unwrap();
    assert_eq!(read_png_dimensions(&custom_bytes), Some((1920, 1080)));

    let entries: Vec<(String, PathBuf)> = summary
        .shots
        .iter()
        .map(|s| (s.filename.clone(), PathBuf::from(&s.file_path)))
        .collect();
    let zip_path = out_dir.join("bundle.zip");
    let zip_size = create_zip_from_files(&entries, &zip_path).unwrap();
    assert!(zip_size > 1024);

    // Captura com openSelector abrindo modal
    let modal_dir = std::env::temp_dir().join(format!("uishot-e2e-modal-{}", uuid::Uuid::new_v4()));
    let modal_req = CaptureRequest {
        url,
        preset_ids: vec!["desktop-app".into()],
        custom_presets: vec![],
        themes: vec![PrintTheme::Dark],
        scale: PrintScale::X1,
        wait_ms: 100,
        full_page: false,
        open_selector: Some("#open-btn".into()),
        cookie_header: None,
        format: OutputFormat::Png,
        optimize_png: false,
        concurrency: 1,
        output_dir: Some(modal_dir.clone()),
        browser_path: None,
    };
    let modal_summary = capture_batch(
        modal_req,
        Vec::new(),
        CancellationToken::new(),
        std::sync::Arc::new(|_| {}),
    )
    .await
    .unwrap();
    assert_eq!(modal_summary.shots.len(), 1);
    let modal_bytes = std::fs::read(&modal_summary.shots[0].file_path).unwrap();
    assert_eq!(read_png_dimensions(&modal_bytes), Some((1440, 900)));

    let _ = std::fs::remove_dir_all(&out_dir);
    let _ = std::fs::remove_dir_all(&modal_dir);
}

#[tokio::test]
async fn e2e_cancel_token_stops_batch() {
    if discover_browser().is_none() {
        return;
    }
    let url = start_test_server().await;
    let out_dir = std::env::temp_dir().join(format!("uishot-e2e-cancel-{}", uuid::Uuid::new_v4()));
    let cancel = CancellationToken::new();
    let cancel_trigger = cancel.clone();
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_millis(50)).await;
        cancel_trigger.cancel();
    });

    let req = CaptureRequest {
        url,
        preset_ids: vec!["desktop-app".into(), "mobile-app".into(), "ig-story".into()],
        custom_presets: vec![],
        themes: vec![PrintTheme::Dark, PrintTheme::Light],
        scale: PrintScale::X1,
        wait_ms: 500,
        full_page: true,
        open_selector: None,
        cookie_header: None,
        format: OutputFormat::Png,
        optimize_png: false,
        concurrency: 2,
        output_dir: Some(out_dir.clone()),
        browser_path: None,
    };

    let summary = capture_batch(req, Vec::new(), cancel, std::sync::Arc::new(|_| {}))
        .await
        .unwrap();
    assert!(summary.cancelled);
    assert!(summary.shots.len() < 6);
    let _ = std::fs::remove_dir_all(&out_dir);
}

async fn start_spa_crawl_server() -> String {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        while let Ok((mut stream, _)) = listener.accept().await {
            tokio::spawn(async move {
                let mut buf = [0u8; 4096];
                let n = stream.read(&mut buf).await.unwrap_or(0);
                let req_str = String::from_utf8_lossy(&buf[..n]);
                let path = req_str
                    .lines()
                    .next()
                    .and_then(|l| l.split_whitespace().nth(1))
                    .unwrap_or("/");

                let (status, content_type, body) = match path {
                    "/" => (
                        "200 OK",
                        "text/html; charset=utf-8",
                        r#"<!doctype html><html><head><title>Início</title></head><body>
                        <nav><a href="/dashboard">Dashboard</a><a href="/clientes/101">Cliente A</a><a href="/clientes/202">Cliente B</a><a href="/logout">Sair</a></nav>
                        <a href="https://external.example.com/nope">Externo</a>
                        </body></html>"#,
                    ),
                    "/dashboard" => (
                        "200 OK",
                        "text/html; charset=utf-8",
                        r#"<!doctype html><html><head><title>Dashboard</title></head><body>
                        <aside><a href="/dashboard/relatorios">Relatórios</a></aside>
                        </body></html>"#,
                    ),
                    "/dashboard/relatorios" => (
                        "200 OK",
                        "text/html; charset=utf-8",
                        r#"<!doctype html><html><head><title>Relatórios</title></head><body><h1>Relatórios</h1></body></html>"#,
                    ),
                    "/clientes/101" | "/clientes/202" => (
                        "200 OK",
                        "text/html; charset=utf-8",
                        r#"<!doctype html><html><head><title>Cliente</title></head><body><h1>Detalhe</h1></body></html>"#,
                    ),
                    _ => ("404 Not Found", "text/plain; charset=utf-8", "not found"),
                };
                let resp = format!(
                    "HTTP/1.1 {status}\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                );
                let _ = stream.write_all(resp.as_bytes()).await;
            });
        }
    });
    format!("http://{addr}/")
}

#[tokio::test]
async fn e2e_route_crawl_discovers_hierarchy_and_filters() {
    if discover_browser().is_none() {
        return;
    }

    let url = start_spa_crawl_server().await;
    let req = RouteCrawlRequest {
        url,
        max_depth: 2,
        max_routes: 20,
        include_sitemap: false,
        cookie_header: None,
        browser_path: None,
    };

    let routes = discover_routes(
        req,
        Vec::new(),
        CancellationToken::new(),
        std::sync::Arc::new(|_evt: RouteCrawlEvent| {}),
    )
    .await
    .expect("mapeamento de rotas deve funcionar");

    let paths: Vec<&str> = routes.iter().map(|r| r.path.as_str()).collect();
    assert_eq!(
        paths,
        vec!["/", "/clientes/101", "/dashboard", "/dashboard/relatorios"]
    );
    let cliente = routes.iter().find(|r| r.path == "/clientes/101").unwrap();
    assert_eq!(cliente.pattern.as_deref(), Some("/clientes/:id"));
    assert_eq!(cliente.collapsed_count, 1);
    assert!(!paths.contains(&"/logout"));
}
