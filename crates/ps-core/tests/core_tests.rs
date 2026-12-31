use ps_core::{
    assert_capture_url, build_jobs, default_presets, filename_for, find_preset, is_local_host,
    normalize_url, parse_cookie_header, slug_from_url, url_with_print_theme, CaptureRequest,
    CoreError, OutputFormat, PrintScale, PrintTheme,
};

#[test]
fn presets_match_legacy_catalog() {
    let presets = default_presets();
    assert_eq!(presets.len(), 10);
    let desktop = find_preset("desktop-app").unwrap();
    assert_eq!((desktop.width, desktop.height), (1440, 900));
    assert_eq!(desktop.pixel_size(PrintScale::X2), (2880, 1800));
    let tablet = find_preset("tablet-app").unwrap();
    assert!(tablet.mobile);
    assert_eq!((tablet.width, tablet.height), (820, 1180));
    let mobile = find_preset("mobile-app").unwrap();
    assert!(mobile.mobile);
    assert_eq!((mobile.width, mobile.height), (390, 844));
    assert!(find_preset("unknown").is_none());
}

#[test]
fn build_jobs_expands_cartesian_product_and_validates() {
    let req = CaptureRequest {
        url: "https://example.com".into(),
        preset_ids: vec!["desktop-app".into(), "mobile-app".into(), "ig-story".into()],
        themes: vec![PrintTheme::Dark, PrintTheme::Light],
        scale: PrintScale::X3,
        wait_ms: 99_999,
        open_selector: Some("  button.open  ".into()),
        ..Default::default()
    };

    let jobs = build_jobs(&req).unwrap();
    assert_eq!(jobs.len(), 6);
    assert_eq!(jobs[0].wait_ms, 5_000);
    assert_eq!(jobs[0].open_selector.as_deref(), Some("button.open"));

    let empty_presets = CaptureRequest {
        preset_ids: vec![],
        ..req.clone()
    };
    assert!(matches!(
        build_jobs(&empty_presets),
        Err(CoreError::EmptyPresets)
    ));

    let empty_themes = CaptureRequest {
        themes: vec![],
        ..req.clone()
    };
    assert!(matches!(
        build_jobs(&empty_themes),
        Err(CoreError::EmptyThemes)
    ));

    let bad_preset = CaptureRequest {
        preset_ids: vec!["nao-existe".into()],
        ..req
    };
    assert!(matches!(
        build_jobs(&bad_preset),
        Err(CoreError::UnknownPreset(_))
    ));
}

#[test]
fn url_gate_and_naming_behave_as_expected() {
    assert!(is_local_host("localhost:3333"));
    assert!(is_local_host("127.0.0.1"));
    assert!(is_local_host("[::1]:8080"));
    assert!(is_local_host("app.localhost"));
    assert!(!is_local_host("example.com"));

    assert_eq!(normalize_url("example.com"), "https://example.com");
    assert_eq!(normalize_url("localhost:3000"), "http://localhost:3000");
    assert_eq!(normalize_url("http://a.test/x"), "http://a.test/x");

    assert!(assert_capture_url("https://example.com", None).is_ok());
    assert!(assert_capture_url("ftp://example.com", None).is_err());
    assert!(assert_capture_url("https://sub.example.com", Some("example.com")).is_ok());
    assert!(assert_capture_url("http://127.0.0.1:4000", Some("localhost")).is_ok());
    assert!(assert_capture_url("https://evil.com", Some("localhost,example.com")).is_err());

    let themed = url_with_print_theme("https://example.com/a?foo=1&print_theme=light", PrintTheme::Dark);
    assert!(themed.contains("foo=1"));
    assert!(themed.contains("print_theme=dark"));
    assert!(!themed.contains("print_theme=light"));

    assert_eq!(slug_from_url("https://example.com/"), "home");
    assert_eq!(slug_from_url("https://example.com/app/dashboard/"), "app_dashboard");
    assert_eq!(
        filename_for("https://example.com/app/dashboard", "desktop-app", PrintTheme::Dark, 2, OutputFormat::Png.extension()),
        "app_dashboard_dark_desktop-app_2x.png"
    );
}

#[test]
fn cookie_parser_decodes_and_duplicates_loopback() {
    let cookies = parse_cookie_header(Some("session=abc%20123; theme=dark"), "http://localhost:3333/home");
    assert_eq!(cookies.len(), 4);
    assert_eq!(cookies[0].name, "session");
    assert_eq!(cookies[0].value, "abc 123");
    assert_eq!(cookies[0].domain, "localhost");
    assert_eq!(cookies[2].domain, "127.0.0.1");
    assert_eq!(cookies[2].url, "http://127.0.0.1:3333");

    let remote = parse_cookie_header(Some("tok=xyz"), "https://app.example.com");
    assert_eq!(remote.len(), 1);
    assert!(remote[0].secure);
    assert_eq!(remote[0].domain, "app.example.com");
}
