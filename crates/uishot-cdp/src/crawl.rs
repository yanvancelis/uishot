use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::Arc;
use std::time::{Duration, Instant};

use serde::Deserialize;
use serde_json::{json, Value};
use tokio_util::sync::CancellationToken;
use uishot_core::{
    assert_capture_url, normalize_route_url, normalize_url, parent_path_for, parse_cookie_header,
    route_pattern, sort_routes_hierarchically, CookieInput, DiscoveredRoute, RouteCrawlEvent,
    RouteCrawlRequest,
};

use crate::batch::{apply_cookies, eval_js};
use crate::browser::{resolve_browser, BrowserProcess};
use crate::protocol::CdpConnection;
use crate::CdpError;

const EXTRACT_ROUTES_JS: &str = r#"(() => {
  const title = (document.title || '').trim();
  const links = [];
  const seen = new Set();
  const navSelector = 'nav, aside, header, [role="navigation"], [role="menubar"], [role="menu"], [role="tablist"]';

  for (const el of document.querySelectorAll('a[href]')) {
    const href = (el.getAttribute('href') || '').trim();
    if (!href) continue;
    const isNav = Boolean(el.closest(navSelector));
    const source = isNav ? 'nav' : 'link';
    const key = href + '|' + source;
    if (seen.has(key)) continue;
    seen.add(key);
    links.push({ href, source });
  }

  const framework = [];
  const addFramework = (value) => {
    if (typeof value === 'string' && value.startsWith('/')) {
      framework.push(value);
    }
  };

  try {
    if (window.__BUILD_MANIFEST && Array.isArray(window.__BUILD_MANIFEST.sortedPages)) {
      for (const p of window.__BUILD_MANIFEST.sortedPages) addFramework(p);
    }
  } catch {}

  try {
    if (window.__remixManifest && window.__remixManifest.routes) {
      for (const r of Object.values(window.__remixManifest.routes)) {
        if (r && typeof r.path === 'string') {
          addFramework(r.path.startsWith('/') ? r.path : '/' + r.path);
        }
      }
    }
  } catch {}

  try {
    const vueApp = document.querySelector('#app')?.__vue_app__ || document.querySelector('#__nuxt')?.__vue_app__;
    const router = vueApp?.config?.globalProperties?.$router || window.__VUE_ROUTER__;
    if (router && typeof router.getRoutes === 'function') {
      for (const r of router.getRoutes()) {
        if (r && typeof r.path === 'string') addFramework(r.path);
      }
    }
  } catch {}

  return { title, links, framework };
})()"#;

#[derive(Debug, Deserialize)]
struct ExtractedLink {
    href: String,
    source: String,
}

#[derive(Debug, Deserialize, Default)]
struct ExtractedPage {
    #[serde(default)]
    title: String,
    #[serde(default)]
    links: Vec<ExtractedLink>,
    #[serde(default)]
    framework: Vec<String>,
}

struct CrawlState {
    routes: Vec<DiscoveredRoute>,
    path_index: HashMap<String, usize>,
    pattern_index: HashMap<String, usize>,
    queued_paths: HashSet<String>,
    queue: VecDeque<QueueEntry>,
    max_depth: u8,
    max_routes: usize,
}

impl CrawlState {
    fn register_route(
        &mut self,
        url: String,
        path: String,
        depth: u8,
        source: &str,
        force_enqueue: bool,
        on_event: &Arc<dyn Fn(RouteCrawlEvent) + Send + Sync>,
    ) {
        if let Some(&idx) = self.path_index.get(&path) {
            if source_priority(source) > source_priority(&self.routes[idx].source) {
                self.routes[idx].source = source.to_string();
            }
            return;
        }

        let pattern = route_pattern(&path);
        if let Some(ref pat) = pattern {
            if let Some(&existing_idx) = self.pattern_index.get(pat) {
                self.routes[existing_idx].collapsed_count =
                    self.routes[existing_idx].collapsed_count.saturating_add(1);
                return;
            }
        }

        if self.routes.len() >= self.max_routes {
            return;
        }

        let route = DiscoveredRoute {
            url: url.clone(),
            path: path.clone(),
            parent_path: parent_path_for(&path),
            title: String::new(),
            depth,
            source: source.to_string(),
            pattern: pattern.clone(),
            collapsed_count: 0,
        };

        let idx = self.routes.len();
        self.path_index.insert(path.clone(), idx);
        if let Some(pat) = pattern {
            self.pattern_index.insert(pat, idx);
        }
        self.routes.push(route.clone());
        on_event(RouteCrawlEvent::RouteFound { route });

        if (force_enqueue || depth <= self.max_depth) && self.queued_paths.insert(path.clone()) {
            self.queue.push_back(QueueEntry { url, path, depth });
        }
    }
}

async fn wait_for_load_short(
    events: &mut tokio::sync::broadcast::Receiver<crate::protocol::CdpEvent>,
    session_id: &str,
    timeout: Duration,
    cancel: &CancellationToken,
) -> Result<(), CdpError> {
    let deadline = tokio::time::sleep(timeout);
    tokio::pin!(deadline);
    loop {
        tokio::select! {
            _ = cancel.cancelled() => return Err(CdpError::Cancelled),
            _ = &mut deadline => return Ok(()),
            evt = events.recv() => {
                match evt {
                    Ok(e) if e.session_id.as_deref() == Some(session_id) && e.method == "Page.loadEventFired" => {
                        return Ok(());
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => {
                        return Err(CdpError::Disconnected);
                    }
                    _ => {}
                }
            }
        }
    }
}

fn parse_sitemap_locs(xml: &str) -> Vec<String> {
    let mut locs = Vec::new();
    let mut rest = xml;
    while let Some(start) = rest.find("<loc>") {
        let after = &rest[start + 5..];
        let Some(end) = after.find("</loc>") else {
            break;
        };
        let raw = after[..end].trim();
        if !raw.is_empty() {
            locs.push(raw.replace("&amp;", "&"));
        }
        rest = &after[end + 6..];
    }
    locs
}

async fn fetch_sitemap_urls(base_url: &url::Url) -> Vec<String> {
    let Ok(sitemap_url) = base_url.join("/sitemap.xml") else {
        return Vec::new();
    };
    let Ok(client) = reqwest::Client::builder()
        .timeout(Duration::from_secs(4))
        .user_agent("uishot")
        .build()
    else {
        return Vec::new();
    };
    let Ok(resp) = client.get(sitemap_url).send().await else {
        return Vec::new();
    };
    if !resp.status().is_success() {
        return Vec::new();
    }
    let Ok(body) = resp.text().await else {
        return Vec::new();
    };
    parse_sitemap_locs(&body)
}

#[derive(Clone)]
struct QueueEntry {
    url: String,
    path: String,
    depth: u8,
}

fn source_priority(source: &str) -> u8 {
    match source {
        "root" => 4,
        "nav" => 3,
        "framework" => 2,
        "link" => 1,
        _ => 0,
    }
}

/// Descobre rotas internas (`/` -> pai -> filho) de uma SPA usando o Chromium via CDP.
/// Executa apenas leitura e navegação segura, sem clicar em botões nem submeter formulários.
pub async fn discover_routes(
    request: RouteCrawlRequest,
    extra_cookies: Vec<CookieInput>,
    cancel: CancellationToken,
    on_event: Arc<dyn Fn(RouteCrawlEvent) + Send + Sync>,
) -> Result<Vec<DiscoveredRoute>, CdpError> {
    let started = Instant::now();
    let normalized_start = normalize_url(&request.url);
    let base_url = assert_capture_url(&normalized_start, None)
        .map_err(uishot_core::CoreError::from)?;
    let max_depth = request.max_depth.clamp(1, 3);
    let max_routes = request.max_routes.clamp(1, 60);

    let (start_url, start_path) =
        normalize_route_url(&base_url, base_url.as_str()).unwrap_or_else(|| {
            let p = if base_url.path().is_empty() {
                "/".to_string()
            } else {
                base_url.path().to_string()
            };
            (base_url.to_string(), p)
        });

    let browser_bin =
        resolve_browser(request.browser_path.as_deref()).ok_or(CdpError::BrowserNotFound)?;
    let browser = BrowserProcess::launch(&browser_bin, None).await?;
    let conn = CdpConnection::connect(&browser.ws_url).await?;

    let mut cookies = parse_cookie_header(request.cookie_header.as_deref(), base_url.as_str());
    cookies.extend(extra_cookies);

    let mut state = CrawlState {
        routes: Vec::new(),
        path_index: HashMap::new(),
        pattern_index: HashMap::new(),
        queued_paths: HashSet::new(),
        queue: VecDeque::new(),
        max_depth,
        max_routes,
    };

    state.register_route(start_url, start_path, 0, "root", true, &on_event);

    let crawl_res = async {
        let target = conn
            .send(
                None,
                "Target.createTarget",
                json!({ "url": "about:blank" }),
                Duration::from_secs(10),
                Some(&cancel),
            )
            .await?;
        let target_id = target
            .get("targetId")
            .and_then(Value::as_str)
            .ok_or_else(|| CdpError::Protocol("createTarget sem targetId".into()))?;

        let attach = conn
            .send(
                None,
                "Target.attachToTarget",
                json!({ "targetId": target_id, "flatten": true }),
                Duration::from_secs(10),
                Some(&cancel),
            )
            .await?;
        let session_id = attach
            .get("sessionId")
            .and_then(Value::as_str)
            .ok_or_else(|| CdpError::Protocol("attachToTarget sem sessionId".into()))?
            .to_string();

        conn.send(
            Some(&session_id),
            "Page.enable",
            json!({}),
            Duration::from_secs(10),
            Some(&cancel),
        )
        .await?;
        conn.send(
            Some(&session_id),
            "Runtime.enable",
            json!({}),
            Duration::from_secs(10),
            Some(&cancel),
        )
        .await?;
        conn.send(
            Some(&session_id),
            "Network.enable",
            json!({}),
            Duration::from_secs(10),
            Some(&cancel),
        )
        .await?;
        apply_cookies(&conn, &session_id, &cookies, Some(&cancel)).await?;

        let mut events = conn.subscribe();
        let mut visited = 0usize;

        while let Some(entry) = state.queue.pop_front() {
            if cancel.is_cancelled() {
                return Err(CdpError::Cancelled);
            }

            visited += 1;
            on_event(RouteCrawlEvent::Progress {
                visited,
                discovered: state.routes.len(),
                current_path: entry.path.clone(),
            });

            if conn
                .send(
                    Some(&session_id),
                    "Page.navigate",
                    json!({ "url": entry.url }),
                    Duration::from_secs(15),
                    Some(&cancel),
                )
                .await
                .is_err()
            {
                if cancel.is_cancelled() {
                    return Err(CdpError::Cancelled);
                }
                continue;
            }

            let _ = wait_for_load_short(&mut events, &session_id, Duration::from_secs(10), &cancel)
                .await;

            tokio::select! {
                _ = tokio::time::sleep(Duration::from_millis(250)) => {}
                _ = cancel.cancelled() => return Err(CdpError::Cancelled),
            }

            let extracted: ExtractedPage = eval_js(
                &conn,
                &session_id,
                EXTRACT_ROUTES_JS,
                Duration::from_secs(8),
                Some(&cancel),
            )
            .await
            .ok()
            .and_then(|v| serde_json::from_value(v).ok())
            .unwrap_or_default();

            if let Some(&idx) = state.path_index.get(&entry.path) {
                if state.routes[idx].title.is_empty() && !extracted.title.is_empty() {
                    state.routes[idx].title = extracted.title;
                }
            }

            let next_depth = entry.depth.saturating_add(1);
            if next_depth <= max_depth {
                // Links de menu/navegação primeiro para priorizar a estrutura principal.
                for link in extracted.links.iter().filter(|l| l.source == "nav") {
                    if let Some((u, p)) = normalize_route_url(&base_url, &link.href) {
                        state.register_route(u, p, next_depth, "nav", false, &on_event);
                    }
                }
                for link in extracted.links.iter().filter(|l| l.source != "nav") {
                    if let Some((u, p)) = normalize_route_url(&base_url, &link.href) {
                        state.register_route(u, p, next_depth, "link", false, &on_event);
                    }
                }
                for fw_path in extracted.framework {
                    if let Some((u, p)) = normalize_route_url(&base_url, &fw_path) {
                        state.register_route(u, p, next_depth, "framework", false, &on_event);
                    }
                }
            }

            if entry.depth == 0 && request.include_sitemap && !cancel.is_cancelled() {
                for loc in fetch_sitemap_urls(&base_url).await {
                    if let Some((u, p)) = normalize_route_url(&base_url, &loc) {
                        state.register_route(u, p, 1, "sitemap", false, &on_event);
                    }
                }
            }

            on_event(RouteCrawlEvent::Progress {
                visited,
                discovered: state.routes.len(),
                current_path: entry.path,
            });
        }

        Ok::<(), CdpError>(())
    }
    .await;

    browser.shutdown().await;
    let mut routes = state.routes;
    sort_routes_hierarchically(&mut routes);

    match crawl_res {
        Ok(()) => {
            on_event(RouteCrawlEvent::Done {
                routes: routes.clone(),
                elapsed_ms: started.elapsed().as_millis() as u64,
            });
            Ok(routes)
        }
        Err(CdpError::Cancelled) => {
            on_event(RouteCrawlEvent::Cancelled {
                routes: routes.clone(),
            });
            Ok(routes)
        }
        Err(err) => {
            on_event(RouteCrawlEvent::Error {
                error: err.to_string(),
            });
            Err(err)
        }
    }
}
