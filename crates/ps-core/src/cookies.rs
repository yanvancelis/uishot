use percent_encoding::percent_decode_str;
use serde::{Deserialize, Serialize};
use url::Url;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CookieInput {
    pub name: String,
    pub value: String,
    pub domain: String,
    pub url: String,
    pub path: String,
    pub secure: bool,
}

/// Converte um header `Cookie: a=1; b=2` em cookies compatíveis com CDP `Network.setCookies`.
/// Para `localhost` e `127.0.0.1`, replica o par como no projeto original.
pub fn parse_cookie_header(header: Option<&str>, target_url: &str) -> Vec<CookieInput> {
    let Some(header) = header.map(str::trim).filter(|s| !s.is_empty()) else {
        return Vec::new();
    };

    let (hostname, secure, origin) = match Url::parse(target_url) {
        Ok(parsed) => {
            let host = parsed.host_str().unwrap_or("localhost").to_string();
            let secure = parsed.scheme() == "https";
            let origin = match parsed.port() {
                Some(port) => format!("{}://{host}:{port}", parsed.scheme()),
                None => format!("{}://{host}", parsed.scheme()),
            };
            (host, secure, origin)
        }
        Err(_) => ("localhost".into(), false, "http://localhost".into()),
    };

    let mut cookies = Vec::new();
    for part in header.split(';') {
        let trimmed = part.trim();
        let Some(eq) = trimmed.find('=') else {
            continue;
        };
        let name = trimmed[..eq].trim();
        if name.is_empty() {
            continue;
        }
        let raw_value = &trimmed[eq + 1..];
        let value = percent_decode_str(raw_value)
            .decode_utf8()
            .map(|cow| cow.into_owned())
            .unwrap_or_else(|_| raw_value.to_string());

        cookies.push(CookieInput {
            name: name.to_string(),
            value,
            domain: hostname.clone(),
            url: origin.clone(),
            path: "/".into(),
            secure,
        });
    }

    let alt_host = match hostname.as_str() {
        "localhost" => Some("127.0.0.1"),
        "127.0.0.1" => Some("localhost"),
        _ => None,
    };

    if let Some(alt) = alt_host {
        let base = cookies.clone();
        for mut c in base {
            c.domain = alt.to_string();
            c.url = c.url.replacen(&hostname, alt, 1);
            cookies.push(c);
        }
    }

    cookies
}
