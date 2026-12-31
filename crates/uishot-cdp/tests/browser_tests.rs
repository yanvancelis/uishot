use std::collections::HashSet;
use std::fs;
use std::path::Path;

use uishot_cdp::{
    current_cft_platform, discover_all_browsers, resolve_browser, BrowserSource,
};

#[test]
fn current_cft_platform_matches_host() {
    let platform = current_cft_platform();
    if cfg!(all(target_os = "macos", target_arch = "aarch64")) {
        assert_eq!(platform, Some("mac-arm64"));
    } else if cfg!(all(target_os = "macos", target_arch = "x86_64")) {
        assert_eq!(platform, Some("mac-x64"));
    } else if cfg!(all(target_os = "windows", target_arch = "x86_64")) {
        assert_eq!(platform, Some("win64"));
    } else if cfg!(all(target_os = "windows", target_arch = "x86")) {
        assert_eq!(platform, Some("win32"));
    } else if cfg!(all(target_os = "linux", target_arch = "x86_64")) {
        assert_eq!(platform, Some("linux64"));
    }
}

#[test]
fn discover_all_browsers_has_no_canonical_duplicates() {
    let browsers = discover_all_browsers();
    let mut seen = HashSet::new();
    for b in &browsers {
        assert!(b.path.is_file(), "caminho não existe: {}", b.path.display());
        let canon = fs::canonicalize(&b.path).unwrap_or_else(|_| b.path.clone());
        assert!(
            seen.insert(canon),
            "navegador duplicado encontrado: {} ({})",
            b.name,
            b.path.display()
        );
    }
}

#[test]
fn resolve_browser_falls_back_on_missing_path_and_accepts_existing_file() {
    let missing = Path::new("/nao/existe/uishot-browser-fake");
    let resolved_fallback = resolve_browser(Some(missing));
    let auto = discover_all_browsers().into_iter().next();
    assert_eq!(
        resolved_fallback.as_ref().map(|b| &b.path),
        auto.as_ref().map(|b| &b.path)
    );

    if let Some(first) = discover_all_browsers().into_iter().last() {
        let resolved = resolve_browser(Some(&first.path)).expect("deve resolver browser existente");
        assert_eq!(
            fs::canonicalize(&resolved.path).ok(),
            fs::canonicalize(&first.path).ok()
        );
    }

    let tmp_file = std::env::temp_dir().join(format!("uishot-fake-browser-{}", uuid::Uuid::new_v4()));
    fs::write(&tmp_file, b"fake").unwrap();
    let resolved_custom = resolve_browser(Some(&tmp_file)).expect("deve aceitar arquivo custom");
    assert_eq!(resolved_custom.source, BrowserSource::Custom);
    let _ = fs::remove_file(&tmp_file);
}
