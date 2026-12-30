use std::fs;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::Duration;

use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::{Child, Command};
use uuid::Uuid;

use crate::CdpError;

#[derive(Debug, Clone)]
pub struct BrowserBinary {
    pub name: String,
    pub path: PathBuf,
}

/// Localiza Chrome, Brave, Edge, Chromium ou cache do Playwright automaticamente.
pub fn discover_browser() -> Option<BrowserBinary> {
    if let Ok(custom) = std::env::var("PRINT_STUDIO_CHROME") {
        let p = PathBuf::from(custom.trim());
        if p.is_file() {
            return Some(BrowserBinary {
                name: "Custom (PRINT_STUDIO_CHROME)".into(),
                path: p,
            });
        }
    }

    #[cfg(target_os = "macos")]
    {
        let candidates = [
            ("Google Chrome", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
            ("Brave Browser", "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser"),
            ("Microsoft Edge", "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge"),
            ("Chromium", "/Applications/Chromium.app/Contents/MacOS/Chromium"),
        ];
        for (name, path) in candidates {
            let p = PathBuf::from(path);
            if p.is_file() {
                return Some(BrowserBinary {
                    name: name.into(),
                    path: p,
                });
            }
        }
        if let Some(pw) = find_playwright_chromium_macos() {
            return Some(BrowserBinary {
                name: "Playwright Chromium".into(),
                path: pw,
            });
        }
    }

    #[cfg(target_os = "windows")]
    {
        let mut candidates = vec![
            ("Google Chrome", PathBuf::from(r"C:\Program Files\Google\Chrome\Application\chrome.exe")),
            ("Google Chrome (x86)", PathBuf::from(r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe")),
            ("Microsoft Edge", PathBuf::from(r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe")),
            ("Microsoft Edge", PathBuf::from(r"C:\Program Files\Microsoft\Edge\Application\msedge.exe")),
            ("Brave Browser", PathBuf::from(r"C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe")),
        ];
        if let Ok(local_app) = std::env::var("LOCALAPPDATA") {
            candidates.push((
                "Google Chrome (User)",
                Path::new(&local_app).join(r"Google\Chrome\Application\chrome.exe"),
            ));
        }
        for (name, p) in candidates {
            if p.is_file() {
                return Some(BrowserBinary {
                    name: name.into(),
                    path: p,
                });
            }
        }
    }

    #[cfg(target_os = "linux")]
    {
        let candidates = [
            ("Google Chrome", "/usr/bin/google-chrome"),
            ("Google Chrome Stable", "/usr/bin/google-chrome-stable"),
            ("Chromium", "/usr/bin/chromium"),
            ("Chromium Browser", "/usr/bin/chromium-browser"),
            ("Brave Browser", "/usr/bin/brave-browser"),
            ("Microsoft Edge", "/usr/bin/microsoft-edge"),
        ];
        for (name, path) in candidates {
            let p = PathBuf::from(path);
            if p.is_file() {
                return Some(BrowserBinary {
                    name: name.into(),
                    path: p,
                });
            }
        }
    }

    None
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

pub fn probe_browser_version(binary: &BrowserBinary) -> Option<String> {
    let out = std::process::Command::new(&binary.path)
        .arg("--version")
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if text.is_empty() { None } else { Some(text) }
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
                std::env::temp_dir().join(format!("print-studio-chrome-{}", Uuid::new_v4())),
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

        let mut child = cmd
            .spawn()
            .map_err(|e| CdpError::Launch(format!("Falha ao iniciar {}: {e}", binary.path.display())))?;

        let stderr = child
            .stderr
            .take()
            .ok_or_else(|| CdpError::Launch("Sem stderr para ler porta CDP".into()))?;

        let (ws_url, mut lines) = tokio::time::timeout(Duration::from_secs(15), async move {
            let mut reader = BufReader::new(stderr).lines();
            while let Some(line) = reader.next_line().await.map_err(|e| CdpError::Launch(e.to_string()))? {
                if let Some(pos) = line.find("DevTools listening on ") {
                    let url = line[pos + "DevTools listening on ".len()..].trim().to_string();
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
        let stderr_drain = tokio::spawn(async move {
            while let Ok(Some(_)) = lines.next_line().await {}
        });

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
        return PathBuf::from(home).join("Library/Caches/PrintStudio/runs");
    }
    #[cfg(not(target_os = "macos"))]
    if let Some(home) = std::env::var_os("HOME").or_else(|| std::env::var_os("LOCALAPPDATA")) {
        return PathBuf::from(home).join(".cache/print-studio/runs");
    }
    Path::new(&std::env::temp_dir()).join("print-studio-runs")
}
