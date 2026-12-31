use std::collections::HashSet;
use std::path::PathBuf;

use serde::{Deserialize, Serialize};
use url::Url;

const IGNORED_EXTENSIONS: &[&str] = &[
    ".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg", ".ico", ".avif", ".bmp", ".pdf", ".zip",
    ".tar", ".gz", ".css", ".js", ".mjs", ".cjs", ".map", ".woff", ".woff2", ".ttf", ".otf",
    ".eot", ".mp4", ".webm", ".mov", ".mp3", ".wav", ".xml", ".json", ".txt", ".csv",
];

const IGNORED_PATH_PREFIXES: &[&str] = &["/api/", "/_next/", "/static/", "/assets/"];

const IGNORED_SEGMENTS: &[&str] = &[
    "logout",
    "log-out",
    "signout",
    "sign-out",
    "sair",
    "logoff",
    "delete",
    "remove",
    "excluir",
];

const TRACKING_PARAMS: &[&str] = &["fbclid", "gclid", "mc_cid", "mc_eid", "print_theme"];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RouteCrawlRequest {
    pub url: String,
    pub max_depth: u8,
    pub max_routes: usize,
    pub include_sitemap: bool,
    pub cookie_header: Option<String>,
    pub browser_path: Option<PathBuf>,
}

impl Default for RouteCrawlRequest {
    fn default() -> Self {
        Self {
            url: String::new(),
            max_depth: 2,
            max_routes: 20,
            include_sitemap: true,
            cookie_header: None,
            browser_path: None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DiscoveredRoute {
    pub url: String,
    pub path: String,
    pub parent_path: Option<String>,
    pub title: String,
    pub depth: u8,
    pub source: String,
    pub pattern: Option<String>,
    pub collapsed_count: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "lowercase")]
pub enum RouteCrawlEvent {
    Progress {
        visited: usize,
        discovered: usize,
        current_path: String,
    },
    RouteFound {
        route: DiscoveredRoute,
    },
    Done {
        routes: Vec<DiscoveredRoute>,
        elapsed_ms: u64,
    },
    Cancelled {
        routes: Vec<DiscoveredRoute>,
    },
    Error {
        error: String,
    },
}

/// Normaliza uma URL encontrada na página e retorna `(url_normalizada, path_normalizado)`.
/// Rejeita origens externas, assets, endpoints de API, templates dinâmicos e ações destrutivas.
pub fn normalize_route_url(base: &Url, href: &str) -> Option<(String, String)> {
    let trimmed = href.trim();
    if trimmed.is_empty() {
        return None;
    }
    let lower = trimmed.to_ascii_lowercase();
    if lower.starts_with("javascript:")
        || lower.starts_with("mailto:")
        || lower.starts_with("tel:")
        || lower.starts_with("data:")
        || lower.starts_with("blob:")
        || lower.starts_with('#')
    {
        return None;
    }

    let mut resolved = base.join(trimmed).ok()?;
    if resolved.scheme() != base.scheme()
        || resolved.host_str() != base.host_str()
        || resolved.port_or_known_default() != base.port_or_known_default()
    {
        return None;
    }

    resolved.set_fragment(None);

    // Normaliza caminho removendo barra final (exceto na raiz "/").
    let raw_path = resolved.path();
    let norm_path = if raw_path.len() > 1 {
        raw_path.trim_end_matches('/').to_string()
    } else if raw_path.is_empty() {
        "/".to_string()
    } else {
        raw_path.to_string()
    };
    let norm_path = if norm_path.is_empty() {
        "/".to_string()
    } else {
        norm_path
    };

    let lower_path = norm_path.to_ascii_lowercase();
    if IGNORED_PATH_PREFIXES
        .iter()
        .any(|prefix| lower_path.starts_with(prefix) || lower_path == prefix.trim_end_matches('/'))
    {
        return None;
    }
    if IGNORED_EXTENSIONS
        .iter()
        .any(|ext| lower_path.ends_with(ext))
    {
        return None;
    }

    // Rejeita templates de rota não resolvidos (ex: /users/[id], /orders/:id, /*).
    if norm_path.contains('[')
        || norm_path.contains(']')
        || norm_path.contains(':')
        || norm_path.contains('*')
        || norm_path.contains('{')
        || norm_path.contains('}')
    {
        return None;
    }

    // Evita rotas destrutivas ou de logout.
    if norm_path
        .split('/')
        .filter(|s| !s.is_empty())
        .any(|seg| IGNORED_SEGMENTS.contains(&seg.to_ascii_lowercase().as_str()))
    {
        return None;
    }

    resolved.set_path(&norm_path);

    // Remove parâmetros de rastreio mantendo parâmetros funcionais (ex: ?tab=billing).
    let kept_pairs: Vec<(String, String)> = resolved
        .query_pairs()
        .filter(|(k, _)| {
            let kl = k.to_ascii_lowercase();
            !kl.starts_with("utm_") && !TRACKING_PARAMS.contains(&kl.as_str())
        })
        .map(|(k, v)| (k.into_owned(), v.into_owned()))
        .collect();

    if kept_pairs.is_empty() {
        resolved.set_query(None);
    } else {
        let mut pairs = resolved.query_pairs_mut();
        pairs.clear();
        for (k, v) in kept_pairs {
            pairs.append_pair(&k, &v);
        }
    }

    Some((resolved.to_string(), norm_path))
}

fn is_uuid_like(seg: &str) -> bool {
    let bytes = seg.as_bytes();
    if bytes.len() != 36 {
        return false;
    }
    for (i, &b) in bytes.iter().enumerate() {
        if i == 8 || i == 13 || i == 18 || i == 23 {
            if b != b'-' {
                return false;
            }
        } else if !b.is_ascii_hexdigit() {
            return false;
        }
    }
    true
}

fn is_dynamic_segment(seg: &str) -> bool {
    if seg.is_empty() {
        return false;
    }
    if seg.chars().all(|c| c.is_ascii_digit()) {
        return true;
    }
    if is_uuid_like(seg) {
        return true;
    }
    // Hash hexadecimal longo (>= 16 chars, ex: ObjectId / SHA truncado).
    if seg.len() >= 16 && seg.chars().all(|c| c.is_ascii_hexdigit()) {
        return true;
    }
    false
}

/// Detecta segmentos dinâmicos (IDs numéricos, UUIDs, hashes hex) e devolve o padrão normalizado.
pub fn route_pattern(path: &str) -> Option<String> {
    let mut changed = false;
    let segments: Vec<&str> = path.split('/').collect();
    let mapped: Vec<&str> = segments
        .into_iter()
        .map(|seg| {
            if is_dynamic_segment(seg) {
                changed = true;
                ":id"
            } else {
                seg
            }
        })
        .collect();
    if changed {
        Some(mapped.join("/"))
    } else {
        None
    }
}

/// Calcula o caminho pai de uma rota normalizada (`"/"` -> `None`, `"/a"` -> `Some("/")`, `"/a/b"` -> `Some("/a")`).
pub fn parent_path_for(path: &str) -> Option<String> {
    let trimmed = if path.len() > 1 {
        path.trim_end_matches('/')
    } else {
        path
    };
    if trimmed.is_empty() || trimmed == "/" {
        return None;
    }
    match trimmed.rfind('/') {
        Some(0) => Some("/".to_string()),
        Some(pos) => Some(trimmed[..pos].to_string()),
        None => Some("/".to_string()),
    }
}

/// Ordena as rotas colocando `"/"` primeiro e filhos agrupados logo abaixo dos respectivos pais.
pub fn sort_routes_hierarchically(routes: &mut [DiscoveredRoute]) {
    let existing: HashSet<String> = routes.iter().map(|r| r.path.clone()).collect();
    routes.sort_by(|a, b| {
        if a.path == "/" && b.path != "/" {
            return std::cmp::Ordering::Less;
        }
        if b.path == "/" && a.path != "/" {
            return std::cmp::Ordering::Greater;
        }
        // Ordenação lexicográfica de segmentos mantém cada pai imediatamente antes dos filhos.
        let a_segs: Vec<&str> = a.path.split('/').filter(|s| !s.is_empty()).collect();
        let b_segs: Vec<&str> = b.path.split('/').filter(|s| !s.is_empty()).collect();
        let cmp = a_segs.cmp(&b_segs);
        if cmp != std::cmp::Ordering::Equal {
            return cmp;
        }
        let a_has_parent = a
            .parent_path
            .as_ref()
            .is_some_and(|p| existing.contains(p));
        let b_has_parent = b
            .parent_path
            .as_ref()
            .is_some_and(|p| existing.contains(p));
        b_has_parent.cmp(&a_has_parent).then_with(|| a.url.cmp(&b.url))
    });
}
