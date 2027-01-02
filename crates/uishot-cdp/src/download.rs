use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use futures_util::StreamExt;
use serde::Deserialize;

use crate::browser::{BrowserBinary, BrowserSource};
use crate::CdpError;

const CFT_METADATA_URL: &str =
    "https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json";
const PROGRESS_EMIT_INTERVAL_BYTES: u64 = 256 * 1024;

#[derive(Debug, Clone)]
pub struct DownloadProgress {
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
    pub phase: String,
}

#[derive(Debug, Deserialize)]
struct CftMetadata {
    channels: CftChannels,
}

#[derive(Debug, Deserialize)]
struct CftChannels {
    #[serde(rename = "Stable")]
    stable: CftChannel,
}

#[derive(Debug, Deserialize)]
struct CftChannel {
    version: String,
    downloads: CftDownloads,
}

#[derive(Debug, Deserialize)]
struct CftDownloads {
    chrome: Vec<CftDownloadItem>,
}

#[derive(Debug, Deserialize)]
struct CftDownloadItem {
    platform: String,
    url: String,
}

/// Diretório persistente do Chrome for Testing gerenciado pelo uishot.
pub fn managed_browser_dir() -> PathBuf {
    #[cfg(target_os = "macos")]
    if let Some(home) = std::env::var_os("HOME") {
        return PathBuf::from(home).join("Library/Application Support/uishot/browser");
    }

    #[cfg(target_os = "windows")]
    if let Some(local_app) = std::env::var_os("LOCALAPPDATA") {
        return PathBuf::from(local_app).join(r"uishot\browser");
    }

    #[cfg(target_os = "linux")]
    {
        if let Some(xdg) = std::env::var_os("XDG_DATA_HOME") {
            return PathBuf::from(xdg).join("uishot/browser");
        }
        if let Some(home) = std::env::var_os("HOME") {
            return PathBuf::from(home).join(".local/share/uishot/browser");
        }
    }

    std::env::temp_dir().join("uishot-browser")
}

/// Identificador de plataforma usado pela API oficial do Chrome for Testing.
pub fn current_cft_platform() -> Option<&'static str> {
    if cfg!(all(target_os = "macos", target_arch = "aarch64")) {
        Some("mac-arm64")
    } else if cfg!(all(target_os = "macos", target_arch = "x86_64")) {
        Some("mac-x64")
    } else if cfg!(all(target_os = "windows", target_arch = "x86_64")) {
        Some("win64")
    } else if cfg!(all(target_os = "windows", target_arch = "x86")) {
        Some("win32")
    } else if cfg!(all(target_os = "linux", target_arch = "x86_64")) {
        Some("linux64")
    } else {
        None
    }
}

fn find_cft_executable_in_dir(version_dir: &Path) -> Option<PathBuf> {
    let candidates: [&str; 5] = [
        "chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing",
        "chrome-mac-x64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing",
        "chrome-win64/chrome.exe",
        "chrome-win32/chrome.exe",
        "chrome-linux64/chrome",
    ];
    for rel in candidates {
        let p = version_dir.join(rel);
        if p.is_file() {
            return Some(p);
        }
    }
    None
}

/// Localiza uma instalação gerenciada do Chrome for Testing já baixada pelo app.
pub fn find_managed_browser() -> Option<BrowserBinary> {
    let root = managed_browser_dir();
    let entries = fs::read_dir(&root).ok()?;
    let mut versions: Vec<(String, PathBuf)> = Vec::new();
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_dir() {
            continue;
        }
        let name = entry.file_name().to_string_lossy().to_string();
        if name.ends_with(".tmp") || name.starts_with('.') {
            continue;
        }
        if let Some(exec) = find_cft_executable_in_dir(&path) {
            versions.push((name, exec));
        }
    }
    versions.sort_by(|a, b| a.0.cmp(&b.0));
    let (version, path) = versions.pop()?;
    Some(BrowserBinary {
        name: format!("Chrome for Testing ({version})"),
        path,
        source: BrowserSource::Managed,
    })
}

fn extract_archive(zip_path: &Path, dest_dir: &Path) -> Result<(), CdpError> {
    #[cfg(target_os = "macos")]
    {
        let status = std::process::Command::new("/usr/bin/ditto")
            .arg("-xk")
            .arg(zip_path)
            .arg(dest_dir)
            .status()
            .map_err(|e| CdpError::Download(format!("Falha ao executar ditto: {e}")))?;
        if !status.success() {
            return Err(CdpError::Download(format!(
                "ditto falhou ao extrair pacote (status: {status})"
            )));
        }
        Ok(())
    }

    #[cfg(not(target_os = "macos"))]
    {
        let file = File::open(zip_path)
            .map_err(|e| CdpError::Download(format!("Falha ao abrir zip: {e}")))?;
        let mut archive = zip::ZipArchive::new(file)
            .map_err(|e| CdpError::Download(format!("Zip inválido: {e}")))?;

        for i in 0..archive.len() {
            let mut entry = archive
                .by_index(i)
                .map_err(|e| CdpError::Download(format!("Erro lendo entrada zip: {e}")))?;
            let Some(enclosed) = entry.enclosed_name() else {
                continue;
            };
            let out_path = dest_dir.join(enclosed);

            #[cfg(unix)]
            let mode = entry.unix_mode();

            #[cfg(unix)]
            let is_symlink = mode.map(|m| (m & 0o170000) == 0o120000).unwrap_or(false);
            #[cfg(not(unix))]
            let is_symlink = false;

            if is_symlink {
                #[cfg(unix)]
                {
                    use std::io::Read;
                    let mut target = String::new();
                    entry
                        .read_to_string(&mut target)
                        .map_err(|e| CdpError::Download(format!("Erro lendo symlink: {e}")))?;
                    if let Some(parent) = out_path.parent() {
                        fs::create_dir_all(parent)?;
                    }
                    let _ = fs::remove_file(&out_path);
                    std::os::unix::fs::symlink(target, &out_path).map_err(|e| {
                        CdpError::Download(format!(
                            "Falha ao criar symlink {}: {e}",
                            out_path.display()
                        ))
                    })?;
                }
                continue;
            }

            if entry.is_dir() {
                fs::create_dir_all(&out_path)?;
                continue;
            }

            if let Some(parent) = out_path.parent() {
                fs::create_dir_all(parent)?;
            }
            let mut out_file = File::create(&out_path).map_err(|e| {
                CdpError::Download(format!("Falha ao criar {}: {e}", out_path.display()))
            })?;
            std::io::copy(&mut entry, &mut out_file).map_err(|e| {
                CdpError::Download(format!("Falha ao extrair {}: {e}", out_path.display()))
            })?;

            #[cfg(unix)]
            if let Some(m) = mode {
                use std::os::unix::fs::PermissionsExt;
                let _ = fs::set_permissions(&out_path, fs::Permissions::from_mode(m));
            }
        }
        Ok(())
    }
}

fn cleanup_old_versions(root: &Path, keep_version: &str) {
    let Ok(entries) = fs::read_dir(root) else {
        return;
    };
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().to_string();
        if name == keep_version {
            continue;
        }
        let path = entry.path();
        if path.is_dir() {
            let _ = fs::remove_dir_all(&path);
        } else if name.ends_with(".zip") || name.ends_with(".zip.part") {
            let _ = fs::remove_file(&path);
        }
    }
}

/// Baixa e instala a versão Stable mais recente do Chrome for Testing para a plataforma atual.
pub async fn download_chrome_for_testing(
    on_progress: Arc<dyn Fn(DownloadProgress) + Send + Sync>,
) -> Result<BrowserBinary, CdpError> {
    let platform = current_cft_platform().ok_or_else(|| {
        CdpError::Download(format!(
            "Plataforma sem pacote oficial do Chrome for Testing ({}/{})",
            std::env::consts::OS,
            std::env::consts::ARCH
        ))
    })?;

    on_progress(DownloadProgress {
        downloaded_bytes: 0,
        total_bytes: 0,
        phase: "Consultando versão mais recente…".into(),
    });

    let client = reqwest::Client::builder()
        .user_agent("uishot")
        .build()
        .map_err(|e| CdpError::Download(format!("Falha ao criar cliente HTTP: {e}")))?;

    let metadata: CftMetadata = client
        .get(CFT_METADATA_URL)
        .send()
        .await
        .map_err(|e| CdpError::Download(format!("Falha ao consultar metadados: {e}")))?
        .error_for_status()
        .map_err(|e| CdpError::Download(format!("Servidor retornou erro: {e}")))?
        .json()
        .await
        .map_err(|e| CdpError::Download(format!("Resposta JSON inválida: {e}")))?;

    let version = metadata.channels.stable.version;
    let download_url = metadata
        .channels
        .stable
        .downloads
        .chrome
        .into_iter()
        .find(|item| item.platform == platform)
        .map(|item| item.url)
        .ok_or_else(|| {
            CdpError::Download(format!(
                "Nenhum binário encontrado para {platform} na versão {version}"
            ))
        })?;

    let root = managed_browser_dir();
    fs::create_dir_all(&root)?;

    let part_path = root.join(format!("cft-{version}.zip.part"));
    let zip_path = root.join(format!("cft-{version}.zip"));
    let staging_dir = root.join(format!("{version}.tmp"));
    let final_dir = root.join(&version);

    let _ = fs::remove_file(&part_path);
    let _ = fs::remove_file(&zip_path);
    let _ = fs::remove_dir_all(&staging_dir);

    let response = client
        .get(&download_url)
        .send()
        .await
        .map_err(|e| CdpError::Download(format!("Falha ao iniciar download: {e}")))?
        .error_for_status()
        .map_err(|e| CdpError::Download(format!("Erro HTTP ao baixar: {e}")))?;

    let total_bytes = response.content_length().unwrap_or(0);
    let dl_phase = format!("Baixando Chrome for Testing {version}…");
    on_progress(DownloadProgress {
        downloaded_bytes: 0,
        total_bytes,
        phase: dl_phase.clone(),
    });

    let mut file = File::create(&part_path)
        .map_err(|e| CdpError::Download(format!("Falha ao criar arquivo temporário: {e}")))?;
    let mut stream = response.bytes_stream();
    let mut downloaded: u64 = 0;
    let mut last_emit: u64 = 0;

    while let Some(chunk) = stream.next().await {
        let bytes = chunk.map_err(|e| CdpError::Download(format!("Erro durante download: {e}")))?;
        file.write_all(&bytes)
            .map_err(|e| CdpError::Download(format!("Erro gravando download: {e}")))?;
        downloaded = downloaded.saturating_add(bytes.len() as u64);
        if downloaded.saturating_sub(last_emit) >= PROGRESS_EMIT_INTERVAL_BYTES
            || (total_bytes > 0 && downloaded >= total_bytes)
        {
            last_emit = downloaded;
            on_progress(DownloadProgress {
                downloaded_bytes: downloaded,
                total_bytes,
                phase: dl_phase.clone(),
            });
        }
    }
    file.flush()
        .map_err(|e| CdpError::Download(format!("Erro finalizando arquivo: {e}")))?;
    drop(file);

    fs::rename(&part_path, &zip_path)
        .map_err(|e| CdpError::Download(format!("Falha ao renomear pacote: {e}")))?;

    on_progress(DownloadProgress {
        downloaded_bytes: total_bytes.max(downloaded),
        total_bytes: total_bytes.max(downloaded),
        phase: "Extraindo Chrome for Testing…".into(),
    });

    fs::create_dir_all(&staging_dir)?;
    let zip_clone = zip_path.clone();
    let staging_clone = staging_dir.clone();
    let extract_res =
        tokio::task::spawn_blocking(move || extract_archive(&zip_clone, &staging_clone))
            .await
            .map_err(|e| CdpError::Internal(e.to_string()))?;

    if let Err(err) = extract_res {
        let _ = fs::remove_dir_all(&staging_dir);
        let _ = fs::remove_file(&zip_path);
        return Err(err);
    }

    let _ = fs::remove_dir_all(&final_dir);
    fs::rename(&staging_dir, &final_dir)
        .map_err(|e| CdpError::Download(format!("Falha ao mover instalação: {e}")))?;

    let _ = fs::remove_file(&zip_path);
    cleanup_old_versions(&root, &version);

    let bin = find_managed_browser().ok_or_else(|| {
        CdpError::Download("Executável do Chrome for Testing não encontrado após extração".into())
    })?;

    on_progress(DownloadProgress {
        downloaded_bytes: total_bytes.max(downloaded),
        total_bytes: total_bytes.max(downloaded),
        phase: format!("{} pronto", bin.name),
    });

    Ok(bin)
}
