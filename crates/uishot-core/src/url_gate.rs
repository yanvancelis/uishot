use url::Url;

use crate::presets::PrintTheme;

pub const PRINT_THEME_QUERY: &str = "print_theme";

#[derive(Debug, thiserror::Error)]
pub enum UrlGateError {
    #[error("URL inválida")]
    InvalidUrl,
    #[error("Use http ou https")]
    UnsupportedScheme,
    #[error("Host não permitido: {0}")]
    HostNotAllowed(String),
}

pub fn is_local_host(host: &str) -> bool {
    let trimmed = host.trim();
    let hostname = if let Some(rest) = trimmed.strip_prefix('[') {
        rest.split(']').next().unwrap_or("")
    } else if trimmed.matches(':').count() == 1 {
        trimmed.split(':').next().unwrap_or("")
    } else {
        trimmed
    }
    .to_ascii_lowercase();

    hostname == "localhost"
        || hostname == "127.0.0.1"
        || hostname == "::1"
        || hostname == "0.0.0.0"
        || hostname.ends_with(".localhost")
}

/// Normaliza uma entrada do usuário adicionando `https://` quando não há esquema.
pub fn normalize_url(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return "about:blank".into();
    }
    let lower = trimmed.to_ascii_lowercase();
    if lower.starts_with("http://") || lower.starts_with("https://") {
        trimmed.to_string()
    } else if lower.starts_with("localhost") || lower.starts_with("127.0.0.1") {
        format!("http://{trimmed}")
    } else {
        format!("https://{trimmed}")
    }
}

/// Valida uma URL alvo contra esquema http(s) e uma allowlist opcional (vírgula-separada ou `*`).
pub fn assert_capture_url(raw: &str, allowlist: Option<&str>) -> Result<Url, UrlGateError> {
    let parsed = Url::parse(raw.trim()).map_err(|_| UrlGateError::InvalidUrl)?;
    if parsed.scheme() != "http" && parsed.scheme() != "https" {
        return Err(UrlGateError::UnsupportedScheme);
    }

    if let Some(raw_list) = allowlist
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != "*")
    {
        let hostname = parsed
            .host_str()
            .unwrap_or("")
            .trim_matches(|c| c == '[' || c == ']')
            .to_ascii_lowercase();

        let allowed: Vec<String> = raw_list
            .split(',')
            .map(|s| s.trim().to_ascii_lowercase())
            .filter(|s| !s.is_empty())
            .collect();

        let ok = allowed.iter().any(|entry| {
            hostname == *entry
                || hostname.ends_with(&format!(".{entry}"))
                || (entry == "localhost" && is_local_host(&hostname))
        });

        if !ok {
            return Err(UrlGateError::HostNotAllowed(hostname));
        }
    }

    Ok(parsed)
}

pub fn url_with_print_theme(raw_url: &str, theme: PrintTheme) -> String {
    if let Ok(mut parsed) = Url::parse(raw_url) {
        let mut pairs: Vec<(String, String)> = parsed
            .query_pairs()
            .filter(|(k, _)| k != PRINT_THEME_QUERY)
            .map(|(k, v)| (k.into_owned(), v.into_owned()))
            .collect();
        pairs.push((PRINT_THEME_QUERY.to_string(), theme.as_str().to_string()));
        {
            let mut ser = parsed.query_pairs_mut();
            ser.clear();
            for (k, v) in pairs {
                ser.append_pair(&k, &v);
            }
        }
        parsed.to_string()
    } else {
        raw_url.to_string()
    }
}

pub fn slug_from_url(raw_url: &str) -> String {
    let Ok(parsed) = Url::parse(raw_url) else {
        return "pagina".into();
    };
    let mut collapsed = String::new();
    let mut prev_underscore = false;
    for ch in parsed.path().chars() {
        if ch == '/' {
            if !prev_underscore && !collapsed.is_empty() {
                collapsed.push('_');
                prev_underscore = true;
            }
        } else {
            collapsed.push(ch);
            prev_underscore = false;
        }
    }
    let trimmed = collapsed.trim_matches('_');
    if trimmed.is_empty() {
        "home".into()
    } else {
        trimmed.chars().take(40).collect()
    }
}

pub fn filename_for(
    raw_url: &str,
    preset_id: &str,
    theme: PrintTheme,
    scale: u8,
    extension: &str,
) -> String {
    format!(
        "{}_{}_{}_{}x.{}",
        slug_from_url(raw_url),
        theme.as_str(),
        preset_id,
        scale,
        extension
    )
}
