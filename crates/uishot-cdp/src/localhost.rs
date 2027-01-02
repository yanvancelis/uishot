use std::collections::BTreeMap;
use std::time::Duration;

use futures_util::future::join_all;

const MAX_CANDIDATES: usize = 32;
const MAX_BODY_BYTES: usize = 65_536;

const BLOCKED_PROCESS_PATTERNS: &[&str] = &[
    "rapportd",
    "controlce",
    "airplay",
    "logioptio",
    "postgres",
    "mysqld",
    "mariadbd",
    "redis",
    "mongod",
    "memcached",
    "figma",
    "ipnextens",
    "antigravi",
    "language_",
    "google",
    "chrome",
    "msedge",
    "brave",
    "firefox",
    "safari",
    "uishot",
    "dropbox",
    "onedrive",
    "spotify",
    "slack",
    "discord",
    "zoom",
    "teams",
    "mdnsrespo",
    "sharingd",
    "identitys",
    "cupsd",
    "launchd",
    "ssh",
];

const BLOCKED_PORTS: &[u16] = &[5432, 3306, 6379, 27017, 11211, 5672, 9200, 9300];

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalhostService {
    pub port: u16,
    pub url: String,
    pub display_address: String,
    pub title: String,
    pub process_name: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct CandidatePort {
    port: u16,
    process_name: String,
    has_ipv4: bool,
    has_ipv6: bool,
}

fn is_blocked_process(name: &str) -> bool {
    let lower = name.to_ascii_lowercase();
    BLOCKED_PROCESS_PATTERNS
        .iter()
        .any(|pattern| lower.contains(pattern))
}

fn is_common_dev_port(port: u16) -> bool {
    port == 80
        || (3000..=3010).contains(&port)
        || (4000..=4325).contains(&port)
        || (5000..=5199).contains(&port)
        || (8000..=8899).contains(&port)
        || (9000..=9099).contains(&port)
}

#[cfg(any(target_os = "macos", test))]
fn parse_host_port(token: &str) -> Option<(String, u16)> {
    let idx = token.rfind(':')?;
    let host = &token[..idx];
    let port_str = &token[idx + 1..];
    let port = port_str.parse::<u16>().ok()?;
    Some((host.to_string(), port))
}

#[cfg(any(target_os = "macos", test))]
fn parse_lsof_output(output: &str) -> Vec<CandidatePort> {
    let mut by_port: BTreeMap<u16, CandidatePort> = BTreeMap::new();

    for line in output.lines().skip(1) {
        let tokens: Vec<&str> = line.split_whitespace().collect();
        if tokens.len() < 9 {
            continue;
        }
        let Some(listen_idx) = tokens.iter().rposition(|t| *t == "(LISTEN)") else {
            continue;
        };
        if listen_idx == 0 {
            continue;
        }
        let process_name = tokens[0];
        if is_blocked_process(process_name) {
            continue;
        }

        let ip_family = tokens.get(4).copied().unwrap_or("");
        let addr_token = tokens[listen_idx - 1];
        let Some((host, port)) = parse_host_port(addr_token) else {
            continue;
        };

        if port < 1024 && port != 80 {
            continue;
        }
        if BLOCKED_PORTS.contains(&port) {
            continue;
        }

        let is_wildcard = host == "*" || host == "0.0.0.0" || host == "[::]" || host == "::";
        let is_v4_loopback = host == "127.0.0.1";
        let is_v6_loopback = host == "[::1]" || host == "::1";
        if !is_wildcard && !is_v4_loopback && !is_v6_loopback {
            continue;
        }

        let add_v4 = is_v4_loopback || (is_wildcard && ip_family != "IPv6");
        let add_v6 = is_v6_loopback || (is_wildcard && ip_family == "IPv6");

        let entry = by_port.entry(port).or_insert_with(|| CandidatePort {
            port,
            process_name: process_name.to_string(),
            has_ipv4: false,
            has_ipv6: false,
        });
        entry.has_ipv4 |= add_v4;
        entry.has_ipv6 |= add_v6;
    }

    let mut candidates: Vec<CandidatePort> = by_port.into_values().collect();
    candidates.sort_by_key(|c| (!is_common_dev_port(c.port), c.port));
    candidates.truncate(MAX_CANDIDATES);
    candidates
}

#[cfg(target_os = "macos")]
async fn discover_candidates() -> Vec<CandidatePort> {
    let mut cmd = tokio::process::Command::new("/usr/sbin/lsof");
    cmd.args(["-nP", "-iTCP", "-sTCP:LISTEN"]);
    let result = tokio::time::timeout(Duration::from_secs(2), cmd.output()).await;
    let Ok(Ok(output)) = result else {
        return Vec::new();
    };
    let stdout = String::from_utf8_lossy(&output.stdout);
    parse_lsof_output(&stdout)
}

#[cfg(not(target_os = "macos"))]
async fn discover_candidates() -> Vec<CandidatePort> {
    const FALLBACK_PORTS: &[u16] = &[
        3000, 3001, 3002, 3333, 4000, 4173, 4200, 4321, 5000, 5173, 5174, 5175, 5500, 8000, 8080,
        8081, 8888, 9000,
    ];
    FALLBACK_PORTS
        .iter()
        .copied()
        .map(|port| CandidatePort {
            port,
            process_name: String::new(),
            has_ipv4: true,
            has_ipv6: true,
        })
        .collect()
}

fn build_probe_client() -> Option<reqwest::Client> {
    reqwest::Client::builder()
        .timeout(Duration::from_millis(750))
        .connect_timeout(Duration::from_millis(350))
        .redirect(reqwest::redirect::Policy::limited(3))
        .no_proxy()
        .build()
        .ok()
}

fn probe_urls(candidate: &CandidatePort) -> Vec<String> {
    let mut urls = Vec::with_capacity(2);
    if candidate.has_ipv4 {
        urls.push(format!("http://127.0.0.1:{}/", candidate.port));
    }
    if candidate.has_ipv6 {
        urls.push(format!("http://[::1]:{}/", candidate.port));
    }
    if urls.is_empty() {
        urls.push(format!("http://127.0.0.1:{}/", candidate.port));
        urls.push(format!("http://[::1]:{}/", candidate.port));
    }
    urls
}

fn is_acceptable_status(status: reqwest::StatusCode) -> bool {
    status.is_success() || status.as_u16() == 401 || status.as_u16() == 403
}

fn is_html_content_type(headers: &reqwest::header::HeaderMap) -> bool {
    headers
        .get(reqwest::header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .map(|v| {
            let lower = v.to_ascii_lowercase();
            lower.contains("text/html") || lower.contains("application/xhtml+xml")
        })
        .unwrap_or(false)
}

fn decode_html_entities(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut rest = input;

    while let Some(amp_idx) = rest.find('&') {
        out.push_str(&rest[..amp_idx]);
        let after_amp = &rest[amp_idx + 1..];
        let Some(semi_idx) = after_amp.find(';') else {
            out.push('&');
            rest = after_amp;
            continue;
        };
        if semi_idx > 12 {
            out.push('&');
            rest = after_amp;
            continue;
        }
        let entity = &after_amp[..semi_idx];
        let decoded: Option<char> = match entity {
            "amp" => Some('&'),
            "lt" => Some('<'),
            "gt" => Some('>'),
            "quot" => Some('"'),
            "apos" => Some('\''),
            "nbsp" => Some(' '),
            s if s.starts_with("#x") || s.starts_with("#X") => u32::from_str_radix(&s[2..], 16)
                .ok()
                .and_then(char::from_u32),
            s if s.starts_with('#') => s[1..].parse::<u32>().ok().and_then(char::from_u32),
            _ => None,
        };

        if let Some(ch) = decoded {
            out.push(ch);
            rest = &after_amp[semi_idx + 1..];
        } else {
            out.push('&');
            rest = after_amp;
        }
    }

    out.push_str(rest);
    out
}

fn extract_html_title(html: &str) -> Option<String> {
    let lower = html.to_ascii_lowercase();
    let mut search_from = 0usize;

    while let Some(rel_start) = lower[search_from..].find("<title") {
        let tag_start = search_from + rel_start;
        let after_name = tag_start + "<title".len();
        let next_byte = lower.as_bytes().get(after_name).copied();
        if !matches!(next_byte, Some(b'>' | b' ' | b'\t' | b'\r' | b'\n' | b'/')) {
            search_from = after_name;
            continue;
        }
        let rel_close_gt = lower[after_name..].find('>')?;
        let open_end = after_name + rel_close_gt;
        if lower[..open_end].ends_with('/') {
            search_from = open_end + 1;
            continue;
        }
        let content_start = open_end + 1;
        let rel_end_tag = lower[content_start..].find("</title")?;
        let raw_title = &html[content_start..content_start + rel_end_tag];
        let decoded = decode_html_entities(raw_title);
        let collapsed: String = decoded.split_whitespace().collect::<Vec<_>>().join(" ");
        if !collapsed.is_empty() {
            return Some(collapsed);
        }
        return None;
    }

    None
}

async fn read_body_prefix(resp: &mut reqwest::Response) -> Vec<u8> {
    let mut buf = Vec::with_capacity(8192);
    while buf.len() < MAX_BODY_BYTES {
        match resp.chunk().await {
            Ok(Some(chunk)) => {
                let remaining = MAX_BODY_BYTES - buf.len();
                let take = chunk.len().min(remaining);
                buf.extend_from_slice(&chunk[..take]);
                if take < chunk.len() {
                    break;
                }
                // Para assim que </title> aparecer para não baixar bundles grandes.
                if let Ok(s) = std::str::from_utf8(&buf) {
                    if s.to_ascii_lowercase().contains("</title") {
                        break;
                    }
                }
            }
            _ => break,
        }
    }
    buf
}

async fn probe_candidate(
    client: &reqwest::Client,
    candidate: CandidatePort,
) -> Option<LocalhostService> {
    for url in probe_urls(&candidate) {
        let Ok(mut resp) = client.get(&url).send().await else {
            continue;
        };
        if !is_acceptable_status(resp.status()) {
            continue;
        }
        if !is_html_content_type(resp.headers()) {
            return None;
        }
        let body = read_body_prefix(&mut resp).await;
        let html = String::from_utf8_lossy(&body);
        let title =
            extract_html_title(&html).unwrap_or_else(|| format!("localhost:{}", candidate.port));
        return Some(LocalhostService {
            port: candidate.port,
            url: format!("http://localhost:{}", candidate.port),
            display_address: format!("localhost:{}", candidate.port),
            title,
            process_name: candidate.process_name,
        });
    }
    None
}

/// Descobre servidores HTTP locais servindo HTML (ex: Vite, Next.js, Django, etc.).
pub async fn discover_localhost_services() -> Vec<LocalhostService> {
    let candidates = discover_candidates().await;
    if candidates.is_empty() {
        return Vec::new();
    }
    let Some(client) = build_probe_client() else {
        return Vec::new();
    };

    let results = join_all(candidates.into_iter().map(|c| probe_candidate(&client, c))).await;
    let mut services: Vec<LocalhostService> = results.into_iter().flatten().collect();
    services.sort_by_key(|s| s.port);
    services
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[test]
    fn extracts_title_and_decodes_entities() {
        let html = r#"<!doctype html><html><head><TITLE lang="pt-BR">
            Meu &amp; Projeto &#8226; &quot;Dev&quot; &#x27;Local&#39; &lt;v1&gt;
        </TITLE></head><body>ok</body></html>"#;
        assert_eq!(
            extract_html_title(html).as_deref(),
            Some("Meu & Projeto • \"Dev\" 'Local' <v1>")
        );

        assert_eq!(
            extract_html_title("<html><head><title>   </title></head></html>"),
            None
        );
        assert_eq!(
            extract_html_title("<html><body>sem titulo</body></html>"),
            None
        );
        assert_eq!(
            extract_html_title("<titlex>Errado</titlex><title>Certo</title>").as_deref(),
            Some("Certo")
        );
    }

    #[test]
    fn parses_lsof_with_ipv6_only_vite_and_filters_noise() {
        let sample = "\
COMMAND     PID USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
rapportd  61774 user   10u  IPv4 0x123      0t0  TCP *:59084 (LISTEN)
ControlCe  1234 user    8u  IPv4 0x123      0t0  TCP *:5000 (LISTEN)
postgres   2000 user    7u  IPv4 0x123      0t0  TCP 127.0.0.1:5432 (LISTEN)
node      36702 user   20u  IPv6 0x123      0t0  TCP [::1]:5174 (LISTEN)
Cursor    69981 user   21u  IPv4 0x123      0t0  TCP 127.0.0.1:3000 (LISTEN)
Cursor    69981 user   22u  IPv6 0x123      0t0  TCP [::1]:3000 (LISTEN)
python3   99999 user    5u  IPv4 0x123      0t0  TCP *:8080 (LISTEN)
";
        let parsed = parse_lsof_output(sample);
        assert_eq!(parsed.len(), 3);

        let vite = parsed.iter().find(|c| c.port == 5174).unwrap();
        assert!(!vite.has_ipv4);
        assert!(vite.has_ipv6);
        assert_eq!(vite.process_name, "node");

        let cursor = parsed.iter().find(|c| c.port == 3000).unwrap();
        assert!(cursor.has_ipv4);
        assert!(cursor.has_ipv6);

        let py = parsed.iter().find(|c| c.port == 8080).unwrap();
        assert!(py.has_ipv4);
        assert!(!py.has_ipv6);
    }

    #[tokio::test]
    async fn probes_real_local_http_server() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();

        let server = tokio::spawn(async move {
            let (mut stream, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 1024];
            let _ = stream.read(&mut buf).await;
            let body = "<!doctype html><html><head><title>Meu App Local</title></head><body>oi</body></html>";
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                body.len(),
                body
            );
            let _ = stream.write_all(resp.as_bytes()).await;
            let _ = stream.flush().await;
        });

        let client = build_probe_client().unwrap();
        let found = probe_candidate(
            &client,
            CandidatePort {
                port,
                process_name: "test-server".into(),
                has_ipv4: true,
                has_ipv6: false,
            },
        )
        .await;

        server.await.unwrap();
        let service = found.expect("deve detectar servidor HTML local");
        assert_eq!(service.port, port);
        assert_eq!(service.url, format!("http://localhost:{port}"));
        assert_eq!(service.display_address, format!("localhost:{port}"));
        assert_eq!(service.title, "Meu App Local");
        assert_eq!(service.process_name, "test-server");
    }
}
