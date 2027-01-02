use uishot_core::{
    assert_capture_url, build_jobs, default_presets, default_purpose_presets, filename_for,
    find_preset, find_purpose_preset, is_local_host, normalize_route_url, normalize_url,
    parent_path_for, parse_cookie_header, resolve_custom_viewport, route_pattern, slug_from_url,
    sort_routes_hierarchically, url_with_print_theme, CaptureRequest, CoreError, CustomPresetInput,
    DiscoveredRoute, OutputFormat, PrintScale, PrintTheme, PurposePreset,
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

    let themed = url_with_print_theme(
        "https://example.com/a?foo=1&print_theme=light",
        PrintTheme::Dark,
    );
    assert!(themed.contains("foo=1"));
    assert!(themed.contains("print_theme=dark"));
    assert!(!themed.contains("print_theme=light"));

    assert_eq!(slug_from_url("https://example.com/"), "home");
    assert_eq!(
        slug_from_url("https://example.com/app/dashboard/"),
        "app_dashboard"
    );
    assert_eq!(
        filename_for(
            "https://example.com/app/dashboard",
            "desktop-app",
            PrintTheme::Dark,
            2,
            OutputFormat::Png.extension()
        ),
        "app_dashboard_dark_desktop-app_2x.png"
    );
}

#[test]
fn cookie_parser_decodes_and_duplicates_loopback() {
    let cookies = parse_cookie_header(
        Some("session=abc%20123; theme=dark"),
        "http://localhost:3333/home",
    );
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

#[test]
fn default_capture_is_viewport_only() {
    let req = CaptureRequest::default();
    assert!(!req.full_page);
    assert!(req.custom_presets.is_empty());
}

#[test]
fn resolve_custom_viewport_picks_clean_scales() {
    let r4k = resolve_custom_viewport(3840, 2160);
    assert_eq!((r4k.css_width, r4k.css_height), (1280, 720));
    assert!(!r4k.mobile);
    assert_eq!(r4k.scale_label, "3×");

    let r1440p = resolve_custom_viewport(2560, 1440);
    assert_eq!((r1440p.css_width, r1440p.css_height), (1280, 720));
    assert!(!r1440p.mobile);
    assert_eq!(r1440p.scale_label, "2×");

    let r1080p = resolve_custom_viewport(1920, 1080);
    assert_eq!((r1080p.css_width, r1080p.css_height), (1280, 720));
    assert!(!r1080p.mobile);
    assert_eq!(r1080p.scale_label, "1.5×");

    let rstory = resolve_custom_viewport(1080, 1920);
    assert_eq!((rstory.css_width, rstory.css_height), (360, 640));
    assert!(rstory.mobile);
    assert_eq!(rstory.scale_label, "3×");

    let rig = resolve_custom_viewport(1080, 1350);
    assert_eq!((rig.css_width, rig.css_height), (540, 675));
    assert_eq!(rig.scale_label, "2×");

    let rsq = resolve_custom_viewport(1080, 1080);
    assert_eq!((rsq.css_width, rsq.css_height), (540, 540));
    assert_eq!(rsq.scale_label, "2×");
}

#[test]
fn build_jobs_allows_custom_only() {
    let req = CaptureRequest {
        url: "https://example.com".into(),
        preset_ids: vec![],
        custom_presets: vec![CustomPresetInput {
            id: "custom".into(),
            label: "Personalizado".into(),
            target_width: 1920,
            target_height: 1080,
            preserve_css_viewport: false,
        }],
        themes: vec![PrintTheme::Light],
        full_page: false,
        ..Default::default()
    };

    let jobs = build_jobs(&req).unwrap();
    assert_eq!(jobs.len(), 1);
    assert_eq!(jobs[0].preset.id, "custom");
    assert_eq!((jobs[0].preset.width, jobs[0].preset.height), (1280, 720));
    assert!((jobs[0].device_scale_factor - 1.5).abs() < 1e-6);
    assert_eq!(jobs[0].exact_pixel_size, Some((1920, 1080)));
}

#[test]
fn build_jobs_preserves_css_viewport_for_window_capture() {
    let req = CaptureRequest {
        url: "https://example.com".into(),
        preset_ids: vec![],
        custom_presets: vec![CustomPresetInput {
            id: "window".into(),
            label: "Janela".into(),
            target_width: 924,
            target_height: 668,
            preserve_css_viewport: true,
        }],
        themes: vec![PrintTheme::Light],
        scale: PrintScale::X2,
        full_page: false,
        ..Default::default()
    };

    let jobs = build_jobs(&req).unwrap();
    assert_eq!(jobs.len(), 1);
    assert_eq!(jobs[0].preset.id, "window");
    assert_eq!((jobs[0].preset.width, jobs[0].preset.height), (924, 668));
    assert!((jobs[0].device_scale_factor - 2.0).abs() < 1e-6);
    assert_eq!(jobs[0].exact_pixel_size, None);
    assert!(!jobs[0].preset.mobile);
}

#[test]
fn route_normalization_filters_and_patterns() {
    let base = url::Url::parse("https://app.example.com/dashboard").unwrap();

    assert_eq!(
        normalize_route_url(&base, "/settings/?utm_source=x&tab=plan#top"),
        Some((
            "https://app.example.com/settings?tab=plan".into(),
            "/settings".into()
        ))
    );
    assert_eq!(
        normalize_route_url(&base, "/"),
        Some(("https://app.example.com/".into(), "/".into()))
    );
    assert!(normalize_route_url(&base, "https://other.example.com/x").is_none());
    assert!(normalize_route_url(&base, "/logout").is_none());
    assert!(normalize_route_url(&base, "/users/sign-out").is_none());
    assert!(normalize_route_url(&base, "/api/users").is_none());
    assert!(normalize_route_url(&base, "/static/logo.png").is_none());
    assert!(normalize_route_url(&base, "/users/[id]").is_none());
    assert!(normalize_route_url(&base, "javascript:void(0)").is_none());

    assert_eq!(route_pattern("/orders/12345"), Some("/orders/:id".into()));
    assert_eq!(
        route_pattern("/clients/550e8400-e29b-41d4-a716-446655440000/invoices"),
        Some("/clients/:id/invoices".into())
    );
    assert_eq!(route_pattern("/dashboard/reports"), None);

    assert_eq!(parent_path_for("/"), None);
    assert_eq!(parent_path_for("/dashboard"), Some("/".into()));
    assert_eq!(
        parent_path_for("/dashboard/reports"),
        Some("/dashboard".into())
    );

    let mut routes = vec![
        DiscoveredRoute {
            url: "https://app.example.com/settings".into(),
            path: "/settings".into(),
            parent_path: Some("/".into()),
            title: "Settings".into(),
            depth: 1,
            source: "nav".into(),
            pattern: None,
            collapsed_count: 0,
        },
        DiscoveredRoute {
            url: "https://app.example.com/dashboard/reports".into(),
            path: "/dashboard/reports".into(),
            parent_path: Some("/dashboard".into()),
            title: "Reports".into(),
            depth: 2,
            source: "link".into(),
            pattern: None,
            collapsed_count: 0,
        },
        DiscoveredRoute {
            url: "https://app.example.com/".into(),
            path: "/".into(),
            parent_path: None,
            title: "Home".into(),
            depth: 0,
            source: "root".into(),
            pattern: None,
            collapsed_count: 0,
        },
        DiscoveredRoute {
            url: "https://app.example.com/dashboard".into(),
            path: "/dashboard".into(),
            parent_path: Some("/".into()),
            title: "Dashboard".into(),
            depth: 1,
            source: "nav".into(),
            pattern: None,
            collapsed_count: 0,
        },
    ];
    sort_routes_hierarchically(&mut routes);
    let paths: Vec<&str> = routes.iter().map(|r| r.path.as_str()).collect();
    assert_eq!(
        paths,
        vec!["/", "/dashboard", "/dashboard/reports", "/settings"]
    );
}

#[test]
fn purpose_presets_reference_valid_catalog_and_lookup() {
    let presets = default_purpose_presets();
    assert_eq!(presets.len(), 4);

    let expected_ids = [
        "documentacao",
        "revisao-pr",
        "hero-landing",
        "redes-sociais",
    ];
    for id in expected_ids {
        let found = find_purpose_preset(id).expect("preset integrado deve existir");
        assert_eq!(found.id, id);
        assert!(!found.name.is_empty());
        assert!(!found.description.is_empty());
        assert!(!found.themes.is_empty());
        assert!(!found.preset_ids.is_empty() || found.include_window);
        for dev_id in &found.preset_ids {
            assert!(
                find_preset(dev_id).is_some(),
                "dispositivo desconhecido {dev_id} em {id}"
            );
        }

        let json = serde_json::to_string(&found).unwrap();
        let decoded: PurposePreset = serde_json::from_str(&json).unwrap();
        assert_eq!(decoded, found);
    }

    assert!(find_purpose_preset("  DOCUMENTACAO ").is_some());
    assert!(find_purpose_preset("inexistente").is_none());
    assert!(find_purpose_preset("   ").is_none());
}
