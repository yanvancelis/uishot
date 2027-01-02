use std::collections::HashSet;
use std::fs;
use std::path::Path;

use uishot_cdp::{
    current_cft_platform, discover_all_browsers, probe_browser_version, resolve_browser,
    BrowserBinary, BrowserSource,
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

    let tmp_file =
        std::env::temp_dir().join(format!("uishot-fake-browser-{}", uuid::Uuid::new_v4()));
    fs::write(&tmp_file, b"fake").unwrap();
    let resolved_custom = resolve_browser(Some(&tmp_file)).expect("deve aceitar arquivo custom");
    assert_eq!(resolved_custom.source, BrowserSource::Custom);
    let _ = fs::remove_file(&tmp_file);
}

#[cfg(target_os = "macos")]
#[test]
fn probe_browser_version_reads_plist_without_spawning_on_macos() {
    let root = std::env::temp_dir().join(format!("uishot-fake-app-{}", uuid::Uuid::new_v4()));
    let app_dir = root.join("FakeBrowser.app");
    let macos_dir = app_dir.join("Contents/MacOS");
    let bin_path = macos_dir.join("FakeBrowser");
    let plist_path = app_dir.join("Contents/Info.plist");

    fs::create_dir_all(&macos_dir).unwrap();
    // Arquivo vazio e não-executável: garante que o código não executou o binário.
    fs::write(&bin_path, b"").unwrap();
    fs::write(
        &plist_path,
        r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleShortVersionString</key>
  <string>123.4.5.6</string>
</dict>
</plist>"#,
    )
    .unwrap();

    let bin = BrowserBinary {
        name: "FakeBrowser".into(),
        path: bin_path,
        source: BrowserSource::System,
    };
    assert_eq!(probe_browser_version(&bin), Some("123.4.5.6".into()));

    let _ = fs::remove_dir_all(&root);
}
