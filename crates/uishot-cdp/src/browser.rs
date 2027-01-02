use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::Duration;

use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::{Child, Command};
use uuid::Uuid;

use crate::download::find_managed_browser;
use crate::CdpError;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BrowserSource {
    Custom,
    Managed,
    System,
    Playwright,
}

impl BrowserSource {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Custom => "custom",
            Self::Managed => "managed",
            Self::System => "system",
            Self::Playwright => "playwright",
        }
    }
}

#[derive(Debug, Clone)]
pub struct BrowserBinary {
    pub name: String,
    pub path: PathBuf,
    pub source: BrowserSource,
}

fn push_unique(out: &mut Vec<BrowserBinary>, seen: &mut HashSet<PathBuf>, bin: BrowserBinary) {
    let key = fs::canonicalize(&bin.path).unwrap_or_else(|_| bin.path.clone());
    if seen.insert(key) {
        out.push(bin);
    }
}

fn infer_browser_name(path: &Path) -> String {
    for ancestor in path.ancestors() {
        if let Some(ext) = ancestor.extension().and_then(|e| e.to_str()) {
            if ext.eq_ignore_ascii_case("app") {
                if let Some(stem) = ancestor.file_stem().and_then(|s| s.to_str()) {
                    return stem.to_string();
                }
            }
        }
    }
    path.file_stem()
        .and_then(|s| s.to_str())
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| "Custom".into())
}

/// Lista todos os navegadores Chromium encontrados no sistema (sem duplicatas por caminho canônico).
pub fn discover_all_browsers() -> Vec<BrowserBinary> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();

    if let Ok(custom) = std::env::var("UISHOT_CHROME") {
        let p = PathBuf::from(custom.trim());
        if p.is_file() {
            push_unique(
                &mut out,
                &mut seen,
                BrowserBinary {
                    name: "Custom (UISHOT_CHROME)".into(),
                    path: p,
                    source: BrowserSource::Custom,
                },
            );
        }
    } else if let Ok(custom) = std::env::var("PRINT_STUDIO_CHROME") {
        let p = PathBuf::from(custom.trim());
        if p.is_file() {
            push_unique(
                &mut out,
                &mut seen,
                BrowserBinary {
                    name: "Custom (PRINT_STUDIO_CHROME)".into(),
                    path: p,
                    source: BrowserSource::Custom,
                },
            );
        }
    }

    if let Some(managed) = find_managed_browser() {
        push_unique(&mut out, &mut seen, managed);
    }

    #[cfg(target_os = "macos")]
    {
        let apps: [(&str, &str); 9] = [
            (
                "Google Chrome",
                "Google Chrome.app/Contents/MacOS/Google Chrome",
            ),
            (
                "Google Chrome Canary",
                "Google Chrome Canary.app/Contents/MacOS/Google Chrome Canary",
            ),
            (
                "Microsoft Edge",
                "Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
            ),
            (
                "Microsoft Edge Beta",
                "Microsoft Edge Beta.app/Contents/MacOS/Microsoft Edge Beta",
            ),
            (
                "Brave Browser",
                "Brave Browser.app/Contents/MacOS/Brave Browser",
            ),
            ("Arc", "Arc.app/Contents/MacOS/Arc"),
            ("Vivaldi", "Vivaldi.app/Contents/MacOS/Vivaldi"),
            ("Opera", "Opera.app/Contents/MacOS/Opera"),
            ("Chromium", "Chromium.app/Contents/MacOS/Chromium"),
        ];

        let mut app_dirs = vec![PathBuf::from("/Applications")];
        if let Some(home) = std::env::var_os("HOME") {
            app_dirs.push(PathBuf::from(home).join("Applications"));
        }

        for (name, rel) in apps {
            for base in &app_dirs {
                let p = base.join(rel);
                if p.is_file() {
                    push_unique(
                        &mut out,
                        &mut seen,
                        BrowserBinary {
                            name: name.into(),
                            path: p,
                            source: BrowserSource::System,
                        },
                    );
                }
            }
        }

        if let Some(pw) = find_playwright_chromium_macos() {
            push_unique(
                &mut out,
                &mut seen,
                BrowserBinary {
                    name: "Playwright Chromium".into(),
                    path: pw,
                    source: BrowserSource::Playwright,
                },
            );
        }
    }

    #[cfg(target_os = "windows")]
    {
        let mut bases = Vec::new();
        if let Some(pf) = std::env::var_os("ProgramFiles") {
            bases.push(PathBuf::from(pf));
        } else {
            bases.push(PathBuf::from(r"C:\Program Files"));
        }
        if let Some(pf86) = std::env::var_os("ProgramFiles(x86)") {
            bases.push(PathBuf::from(pf86));
        } else {
            bases.push(PathBuf::from(r"C:\Program Files (x86)"));
        }
        if let Some(local) = std::env::var_os("LOCALAPPDATA") {
            bases.push(PathBuf::from(local));
        }

        // Prioriza Microsoft Edge no Windows (pré-instalado e suporta CDP nativamente).
        let candidates: [(&str, &str); 7] = [
            ("Microsoft Edge", r"Microsoft\Edge\Application\msedge.exe"),
            ("Google Chrome", r"Google\Chrome\Application\chrome.exe"),
            (
                "Brave Browser",
                r"BraveSoftware\Brave-Browser\Application\brave.exe",
            ),
            ("Vivaldi", r"Vivaldi\Application\vivaldi.exe"),
            ("Opera", r"Programs\Opera\opera.exe"),
            ("Opera", r"Opera\opera.exe"),
            ("Chromium", r"Chromium\Application\chrome.exe"),
        ];

        for (name, rel) in candidates {
            for base in &bases {
                let p = base.join(rel);
                if p.is_file() {
                    push_unique(
                        &mut out,
                        &mut seen,
                        BrowserBinary {
                            name: name.into(),
                            path: p,
                            source: BrowserSource::System,
                        },
                    );
                }
            }
        }

        if let Some(pw) = find_playwright_chromium_windows() {
            push_unique(
                &mut out,
                &mut seen,
                BrowserBinary {
                    name: "Playwright Chromium".into(),
                    path: pw,
                    source: BrowserSource::Playwright,
                },
            );
        }
    }

    #[cfg(target_os = "linux")]
    {
        let candidates: [(&str, &str); 9] = [
            ("Google Chrome", "/usr/bin/google-chrome"),
            ("Google Chrome Stable", "/usr/bin/google-chrome-stable"),
            ("Microsoft Edge", "/usr/bin/microsoft-edge"),
            ("Microsoft Edge Stable", "/usr/bin/microsoft-edge-stable"),
            ("Chromium", "/usr/bin/chromium"),
            ("Chromium Browser", "/usr/bin/chromium-browser"),
            ("Brave Browser", "/usr/bin/brave-browser"),
            ("Vivaldi", "/usr/bin/vivaldi"),
            ("Chromium (Snap)", "/snap/bin/chromium"),
        ];
        for (name, path) in candidates {
            let p = PathBuf::from(path);
            if p.is_file() {
                push_unique(
                    &mut out,
                    &mut seen,
                    BrowserBinary {
                        name: name.into(),
                        path: p,
                        source: BrowserSource::System,
                    },
                );
            }
        }

        // Busca adicional no PATH
        let path_bins: [(&str, &str); 8] = [
            ("Google Chrome", "google-chrome"),
            ("Google Chrome Stable", "google-chrome-stable"),
            ("Microsoft Edge", "microsoft-edge"),
            ("Microsoft Edge Stable", "microsoft-edge-stable"),
            ("Chromium", "chromium"),
            ("Chromium Browser", "chromium-browser"),
            ("Brave Browser", "brave-browser"),
            ("Vivaldi", "vivaldi"),
        ];
        if let Some(path_var) = std::env::var_os("PATH") {
            for (name, bin_name) in path_bins {
                for dir in std::env::split_paths(&path_var) {
                    let p = dir.join(bin_name);
                    if p.is_file() {
                        push_unique(
                            &mut out,
                            &mut seen,
                            BrowserBinary {
                                name: name.into(),
                                path: p,
                                source: BrowserSource::System,
                            },
                        );
                    }
                }
            }
        }

        if let Some(pw) = find_playwright_chromium_linux() {
            push_unique(
                &mut out,
                &mut seen,
                BrowserBinary {
                    name: "Playwright Chromium".into(),
                    path: pw,
                    source: BrowserSource::Playwright,
                },
            );
        }
    }

    out
}

/// Localiza o navegador Chromium padrão (primeiro da lista descoberta).
pub fn discover_browser() -> Option<BrowserBinary> {
    discover_all_browsers().into_iter().next()
}

/// Resolve o navegador a usar: se `preferred` for um arquivo válido, usa-o; caso contrário, fallback para `discover_browser()`.
pub fn resolve_browser(preferred: Option<&Path>) -> Option<BrowserBinary> {
    if let Some(path) = preferred {
        if path.is_file() {
            let target_canon = fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
            if let Some(found) = discover_all_browsers().into_iter().find(|b| {
                fs::canonicalize(&b.path).unwrap_or_else(|_| b.path.clone()) == target_canon
            }) {
                return Some(found);
            }
            return Some(BrowserBinary {
                name: infer_browser_name(path),
                path: path.to_path_buf(),
                source: BrowserSource::Custom,
            });
        }
    }
    discover_browser()
}

#[cfg(target_os = "macos")]
fn find_playwright_chromium_macos() -> Option<PathBuf> {
    let home = std::env::var_os("HOME")?;
    let cache_dir = PathBuf::from(home).join("Library/Caches/ms-playwright");
    let entries = fs::read_dir(cache_dir).ok()?;
    let mut found = Vec::new();
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if !name.starts_with("chromium-") {
            continue;
        }
        let sub_candidates = [
            entry.path().join("chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"),
            entry.path().join("chrome-mac-x64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"),
            entry.path().join("chrome-mac/Chromium.app/Contents/MacOS/Chromium"),
        ];
        for p in sub_candidates {
            if p.is_file() {
                found.push(p);
            }
        }
    }
    found.sort();
    found.pop()
}

#[cfg(target_os = "windows")]
fn find_playwright_chromium_windows() -> Option<PathBuf> {
    let local_app = std::env::var_os("LOCALAPPDATA")?;
    let cache_dir = PathBuf::from(local_app).join("ms-playwright");
    let entries = fs::read_dir(cache_dir).ok()?;
    let mut found = Vec::new();
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if !name.starts_with("chromium-") {
            continue;
        }
        let sub_candidates = [
            entry.path().join(r"chrome-win64\chrome.exe"),
            entry.path().join(r"chrome-win\chrome.exe"),
        ];
        for p in sub_candidates {
            if p.is_file() {
                found.push(p);
            }
        }
    }
    found.sort();
    found.pop()
}

#[cfg(target_os = "linux")]
fn find_playwright_chromium_linux() -> Option<PathBuf> {
    let home = std::env::var_os("HOME")?;
    let cache_dir = PathBuf::from(home).join(".cache/ms-playwright");
    let entries = fs::read_dir(cache_dir).ok()?;
    let mut found = Vec::new();
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if !name.starts_with("chromium-") {
            continue;
        }
        let sub_candidates = [
            entry.path().join("chrome-linux64/chrome"),
            entry.path().join("chrome-linux/chrome"),
        ];
        for p in sub_candidates {
            if p.is_file() {
                found.push(p);
            }
        }
    }
    found.sort();
    found.pop()
}

pub fn probe_browser_version(binary: &BrowserBinary) -> Option<String> {
    // No Windows, chamar chrome.exe/msedge.exe --version abre janela GUI e não escreve em stdout.
    #[cfg(target_os = "windows")]
    {
        let _ = binary;
        return None;
    }

    // No macOS, lê Contents/Info.plist diretamente sem executar o app em /Applications
    // (evita disparar prompts TCC de Gerenciamento de Apps no startup).
    #[cfg(target_os = "macos")]
    {
        probe_macos_bundle_version(&binary.path)
    }

    #[cfg(target_os = "linux")]
    {
        let out = std::process::Command::new(&binary.path)
            .arg("--version")
            .output()
            .ok()?;
        if !out.status.success() {
            return None;
        }
        let text = String::from_utf8_lossy(&out.stdout).trim().to_string();
        if text.is_empty() {
            None
        } else {
            Some(text)
        }
    }
}

#[cfg(target_os = "macos")]
fn extract_xml_plist_string(xml: &str, key: &str) -> Option<String> {
    let needle = format!("<key>{key}</key>");
    let after_key = xml.find(&needle)?.checked_add(needle.len())?;
    let rest = &xml[after_key..];
    let open_tag = "<string>";
    let close_tag = "</string>";
    let start = rest.find(open_tag)? + open_tag.len();
    let end = rest[start..].find(close_tag)?;
    let value = rest[start..start + end].trim();
    if value.is_empty() {
        None
    } else {
        Some(value.to_string())
    }
}

#[cfg(target_os = "macos")]
fn read_plist_key_with_plutil(plist_path: &Path, key: &str) -> Option<String> {
    let out = std::process::Command::new("/usr/bin/plutil")
        .args(["-extract", key, "raw"])
        .arg(plist_path)
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if text.is_empty() {
        None
    } else {
        Some(text)
    }
}

#[cfg(target_os = "macos")]
fn probe_macos_bundle_version(binary_path: &Path) -> Option<String> {
    let plist_path = binary_path
        .ancestors()
        .find(|p| {
            p.extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("app"))
        })?
        .join("Contents/Info.plist");

    let bytes = fs::read(&plist_path).ok()?;
    if bytes.starts_with(b"bplist") {
        return read_plist_key_with_plutil(&plist_path, "CFBundleShortVersionString")
            .or_else(|| read_plist_key_with_plutil(&plist_path, "CFBundleVersion"));
    }

    let xml = String::from_utf8_lossy(&bytes);
    extract_xml_plist_string(&xml, "CFBundleShortVersionString")
        .or_else(|| extract_xml_plist_string(&xml, "CFBundleVersion"))
}

pub struct BrowserProcess {
    child: Child,
    pub ws_url: String,
    profile_dir: PathBuf,
    cleanup_profile: bool,
    stderr_drain: Option<tokio::task::JoinHandle<()>>,
}

impl BrowserProcess {
    pub async fn launch(
        binary: &BrowserBinary,
        custom_profile_dir: Option<PathBuf>,
    ) -> Result<Self, CdpError> {
        let (profile_dir, cleanup_profile) = match custom_profile_dir {
            Some(dir) => (dir, false),
            None => (
                std::env::temp_dir().join(format!("uishot-chrome-{}", Uuid::new_v4())),
                true,
            ),
        };
        fs::create_dir_all(&profile_dir)?;

        let mut cmd = Command::new(&binary.path);
        cmd.arg("--headless=new")
            .arg("--remote-debugging-port=0")
            .arg(format!("--user-data-dir={}", profile_dir.display()))
            .arg("--no-first-run")
            .arg("--no-default-browser-check")
            .arg("--disable-background-networking")
            .arg("--disable-component-update")
            .arg("--disable-default-apps")
            .arg("--disable-dev-shm-usage")
            .arg("--disable-extensions")
            .arg("--disable-sync")
            .arg("--disable-translate")
            .arg("--hide-scrollbars")
            .arg("--mute-audio")
            .arg("--enable-gpu-rasterization")
            .arg("--ignore-gpu-blocklist")
            .arg("--disable-gpu-sandbox")
            .arg("--metrics-recording-only")
            .arg("about:blank")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .kill_on_drop(true);

        #[cfg(target_os = "windows")]
        {
            // CREATE_NO_WINDOW (0x0800_0000): evita janela de console ao lançar Chrome/Edge no Windows.
            cmd.creation_flags(0x0800_0000);
        }

        let mut child = cmd.spawn().map_err(|e| {
            CdpError::Launch(format!("Falha ao iniciar {}: {e}", binary.path.display()))
        })?;

        let stderr = child
            .stderr
            .take()
            .ok_or_else(|| CdpError::Launch("Sem stderr para ler porta CDP".into()))?;

        let (ws_url, mut lines) = tokio::time::timeout(Duration::from_secs(15), async move {
            let mut reader = BufReader::new(stderr).lines();
            while let Some(line) = reader
                .next_line()
                .await
                .map_err(|e| CdpError::Launch(e.to_string()))?
            {
                if let Some(pos) = line.find("DevTools listening on ") {
                    let url = line[pos + "DevTools listening on ".len()..]
                        .trim()
                        .to_string();
                    if url.starts_with("ws://") || url.starts_with("wss://") {
                        return Ok((url, reader));
                    }
                }
            }
            Err(CdpError::Launch(
                "Chromium encerrou antes de expor o WebSocket DevTools".into(),
            ))
        })
        .await
        .map_err(|_| CdpError::Launch("Timeout aguardando DevTools listening URL".into()))??;

        // Mantém o pipe de stderr aberto e drenado para evitar SIGPIPE no Chromium.
        let stderr_drain =
            tokio::spawn(async move { while let Ok(Some(_)) = lines.next_line().await {} });

        Ok(Self {
            child,
            ws_url,
            profile_dir,
            cleanup_profile,
            stderr_drain: Some(stderr_drain),
        })
    }

    pub async fn shutdown(mut self) {
        if let Some(task) = self.stderr_drain.take() {
            task.abort();
        }
        let _ = self.child.kill().await;
        let _ = self.child.wait().await;
        if self.cleanup_profile {
            let _ = fs::remove_dir_all(&self.profile_dir);
        }
    }
}

impl Drop for BrowserProcess {
    fn drop(&mut self) {
        if let Some(task) = self.stderr_drain.take() {
            task.abort();
        }
        let _ = self.child.start_kill();
        if self.cleanup_profile {
            let _ = fs::remove_dir_all(&self.profile_dir);
        }
    }
}

pub fn default_runs_dir() -> PathBuf {
    #[cfg(target_os = "macos")]
    if let Some(home) = std::env::var_os("HOME") {
        return PathBuf::from(home).join("Library/Caches/uishot/runs");
    }
    #[cfg(not(target_os = "macos"))]
    if let Some(home) = std::env::var_os("HOME").or_else(|| std::env::var_os("LOCALAPPDATA")) {
        return PathBuf::from(home).join(".cache/uishot/runs");
    }
    Path::new(&std::env::temp_dir()).join("uishot-runs")
}
