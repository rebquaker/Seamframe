// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Seamframe contributors

//! Update check and self-update from GitHub Releases.
//!
//! - `check` asks the GitHub API for the latest published release (drafts and
//!   pre-releases are not returned) and compares its tag with this build's version.
//! - `install` downloads the Windows `.zip`, checks it against the `.sha256` asset,
//!   extracts it to a staging folder and starts a small PowerShell script. The script
//!   waits for this process to exit, copies the new files over the install folder and
//!   starts the app again.
//!
//! Self-update only runs from a deployed copy (Qt DLLs next to the executable, folder
//! writable). A development build in `target/` only gets the notice and the link.

use parking_lot::Mutex;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};

pub const REPO: &str = "rebquaker/Seamframe";
pub const VERSION: &str = env!("CARGO_PKG_VERSION");
const ASSET_SUFFIX: &str = "-windows-x64.zip";
const USER_AGENT: &str = concat!("Seamframe/", env!("CARGO_PKG_VERSION"), " (update check)");

/// What QML sees (serialized to JSON).
#[derive(Clone, Debug, Serialize, Default)]
pub struct UpdateState {
    /// Version of this build.
    pub current: String,
    /// idle, checking, up_to_date, available, downloading, installing, restarting, error
    pub state: String,
    /// Latest release version, without the leading "v".
    pub latest: String,
    /// Release page on GitHub.
    pub url: String,
    /// True when this copy can replace itself (deployed and writable).
    pub can_install: bool,
    /// 0..1 while downloading.
    pub progress: f32,
    /// Error detail (English, technical).
    pub error: String,
    #[serde(skip)]
    asset_url: String,
    #[serde(skip)]
    sha_url: String,
}

pub type Reporter = Arc<dyn Fn(&UpdateState) + Send + Sync>;

static STATE: Mutex<Option<UpdateState>> = Mutex::new(None);
static BUSY: Mutex<bool> = Mutex::new(false);

pub fn snapshot() -> UpdateState {
    STATE.lock().get_or_insert_with(snapshot_default).clone()
}

fn update(report: &Reporter, f: impl FnOnce(&mut UpdateState)) {
    let s = {
        let mut g = STATE.lock();
        let s = g.get_or_insert_with(snapshot_default);
        f(s);
        s.clone()
    };
    report(&s);
}

fn snapshot_default() -> UpdateState {
    UpdateState {
        current: VERSION.to_string(),
        state: "idle".into(),
        can_install: install_dir().is_some(),
        ..Default::default()
    }
}

/// Runs `job` on a worker thread unless another update job is running.
fn spawn_job(name: &str, job: impl FnOnce() + Send + 'static) {
    {
        let mut b = BUSY.lock();
        if *b {
            return;
        }
        *b = true;
    }
    let r = std::thread::Builder::new().name(name.into()).spawn(move || {
        job();
        *BUSY.lock() = false;
    });
    if r.is_err() {
        *BUSY.lock() = false;
    }
}

fn agent() -> ureq::Agent {
    use ureq::tls::{RootCerts, TlsConfig, TlsProvider};
    ureq::Agent::config_builder()
        .tls_config(
            TlsConfig::builder()
                .provider(TlsProvider::NativeTls)
                .root_certs(RootCerts::PlatformVerifier)
                .build(),
        )
        .timeout_connect(Some(Duration::from_secs(10)))
        .timeout_recv_response(Some(Duration::from_secs(20)))
        .user_agent(USER_AGENT)
        .build()
        .new_agent()
}

#[derive(Deserialize)]
struct Release {
    tag_name: String,
    html_url: String,
    #[serde(default)]
    assets: Vec<Asset>,
}

#[derive(Deserialize)]
struct Asset {
    name: String,
    browser_download_url: String,
}

/// "v1.2.3" / "1.2.3-beta" -> (1, 2, 3). Missing parts count as 0.
fn parse_version(s: &str) -> Option<(u64, u64, u64)> {
    let core = s.trim().trim_start_matches(['v', 'V']);
    let core = core.split(['-', '+']).next()?;
    let mut it = core.split('.').map(|p| p.parse::<u64>());
    let major = it.next()?.ok()?;
    let minor = it.next().unwrap_or(Ok(0)).ok()?;
    let patch = it.next().unwrap_or(Ok(0)).ok()?;
    Some((major, minor, patch))
}

fn is_newer(latest: &str, current: &str) -> bool {
    match (parse_version(latest), parse_version(current)) {
        (Some(l), Some(c)) => l > c,
        _ => false,
    }
}

pub fn check(report: Reporter) {
    spawn_job("update-check", move || {
        update(&report, |s| {
            s.state = "checking".into();
            s.error.clear();
        });
        match fetch_latest() {
            Ok(rel) => {
                let latest = rel.tag_name.trim_start_matches(['v', 'V']).to_string();
                let asset = rel.assets.iter().find(|a| a.name.ends_with(ASSET_SUFFIX));
                let sha = asset.and_then(|a| {
                    let want = format!("{}.sha256", a.name);
                    rel.assets.iter().find(|x| x.name == want)
                });
                let newer = is_newer(&latest, VERSION);
                log::info!("update check: current {VERSION}, latest {latest}, newer: {newer}");
                update(&report, |s| {
                    s.latest = latest;
                    s.url = rel.html_url;
                    s.asset_url = asset.map(|a| a.browser_download_url.clone()).unwrap_or_default();
                    s.sha_url = sha.map(|a| a.browser_download_url.clone()).unwrap_or_default();
                    s.can_install = install_dir().is_some() && !s.asset_url.is_empty() && !s.sha_url.is_empty();
                    s.state = if newer { "available" } else { "up_to_date" }.into();
                });
            }
            Err(e) => {
                log::warn!("update check failed: {e}");
                update(&report, |s| {
                    s.state = "error".into();
                    s.error = e;
                });
            }
        }
    });
}

fn fetch_latest() -> Result<Release, String> {
    let url = format!("https://api.github.com/repos/{REPO}/releases/latest");
    let mut res = agent()
        .get(&url)
        .header("Accept", "application/vnd.github+json")
        .header("X-GitHub-Api-Version", "2022-11-28")
        .call()
        .map_err(|e| match e {
            ureq::Error::StatusCode(404) => "no published release yet".to_string(),
            e => e.to_string(),
        })?;
    res.body_mut().read_json::<Release>().map_err(|e| e.to_string())
}

/// Folder this copy runs from, if it is a deployed bundle that we may overwrite.
fn install_dir() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let dir = exe.parent()?.to_path_buf();
    // windeployqt puts the Qt DLLs next to the executable; a cargo build does not.
    if !dir.join("Qt6Core.dll").is_file() {
        return None;
    }
    let probe = dir.join(".seamframe-write-test");
    let ok = std::fs::File::create(&probe).is_ok();
    let _ = std::fs::remove_file(&probe);
    ok.then_some(dir)
}

/// Downloads, verifies and stages the update, then starts the replace script.
/// On success the state becomes "restarting" and the app should close itself.
pub fn install(report: Reporter) {
    spawn_job("update-install", move || {
        let s = snapshot();
        if s.state != "available" || !s.can_install {
            return;
        }
        update(&report, |s| {
            s.state = "downloading".into();
            s.progress = 0.0;
            s.error.clear();
        });
        let progress = {
            let report = report.clone();
            move |p: f32| update(&report, |s| s.progress = p)
        };
        match download_and_stage(&s, progress) {
            Ok(()) => update(&report, |s| s.state = "restarting".into()),
            Err(e) => {
                log::error!("update failed: {e}");
                update(&report, |s| {
                    // Back to "available" so the user can retry; the error is shown alongside.
                    s.state = "available".into();
                    s.error = e;
                });
            }
        }
    });
}

fn download_and_stage(s: &UpdateState, progress: impl Fn(f32)) -> Result<(), String> {
    let dest = install_dir().ok_or("install folder is not writable")?;
    let work = std::env::temp_dir().join("Seamframe-update");
    let _ = std::fs::remove_dir_all(&work);
    std::fs::create_dir_all(&work).map_err(|e| format!("temp folder: {e}"))?;
    let zip_path = work.join("package.zip");
    let staged = work.join("staged");

    let agent = agent();

    // Expected checksum: "<hex>  <file name>".
    let sha_text = agent
        .get(&s.sha_url)
        .call()
        .map_err(|e| format!("checksum download: {e}"))?
        .body_mut()
        .read_to_string()
        .map_err(|e| format!("checksum download: {e}"))?;
    let expected = sha_text
        .split_whitespace()
        .next()
        .filter(|h| h.len() == 64)
        .ok_or("checksum file is malformed")?
        .to_ascii_lowercase();

    // Package, streamed to disk while hashing.
    let mut res = agent.get(&s.asset_url).call().map_err(|e| format!("download: {e}"))?;
    let total = res.body().content_length().unwrap_or(0);
    let mut reader = res.body_mut().as_reader();
    let mut file = std::fs::File::create(&zip_path).map_err(|e| format!("write: {e}"))?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 256 * 1024];
    let mut done = 0u64;
    let mut last = Instant::now();
    loop {
        let n = reader.read(&mut buf).map_err(|e| format!("download: {e}"))?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        file.write_all(&buf[..n]).map_err(|e| format!("write: {e}"))?;
        done += n as u64;
        if total > 0 && last.elapsed() > Duration::from_millis(150) {
            last = Instant::now();
            progress(done as f32 / total as f32);
        }
    }
    file.flush().map_err(|e| format!("write: {e}"))?;
    drop(file);
    progress(1.0);

    let got: String = hasher.finalize().iter().map(|b| format!("{b:02x}")).collect();
    if got != expected {
        return Err("checksum mismatch, download discarded".into());
    }

    extract(&zip_path, &staged)?;
    if !staged.join("seamframe.exe").is_file() {
        return Err("package does not contain seamframe.exe".into());
    }

    launch_replacer(&work, &staged, &dest)
}

/// Extracts the zip, dropping a single top-level folder if every entry is inside one.
fn extract(zip_path: &Path, out: &Path) -> Result<(), String> {
    let f = std::fs::File::open(zip_path).map_err(|e| e.to_string())?;
    let mut zip = zip::ZipArchive::new(f).map_err(|e| format!("bad package: {e}"))?;

    let mut names = Vec::with_capacity(zip.len());
    for i in 0..zip.len() {
        let e = zip.by_index(i).map_err(|e| format!("bad package: {e}"))?;
        // enclosed_name rejects absolute paths and "..".
        names.push(e.enclosed_name().ok_or("package has an unsafe path")?);
    }
    let first = |p: &PathBuf| p.components().next().map(|c| c.as_os_str().to_owned());
    let prefix = names.first().and_then(first).filter(|root| {
        names.iter().all(|p| first(p).as_ref() == Some(root) && p.components().count() >= 1)
            && names.iter().any(|p| p.components().count() > 1)
    });

    std::fs::create_dir_all(out).map_err(|e| e.to_string())?;
    for (i, name) in names.iter().enumerate() {
        let rel = match &prefix {
            Some(root) => name.strip_prefix(root).unwrap_or(name).to_path_buf(),
            None => name.clone(),
        };
        if rel.as_os_str().is_empty() {
            continue;
        }
        let target = out.join(&rel);
        let mut e = zip.by_index(i).map_err(|e| e.to_string())?;
        if e.is_dir() {
            std::fs::create_dir_all(&target).map_err(|e| e.to_string())?;
            continue;
        }
        if let Some(parent) = target.parent() {
            std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        let mut w = std::fs::File::create(&target).map_err(|e| e.to_string())?;
        std::io::copy(&mut e, &mut w).map_err(|e| e.to_string())?;
    }
    Ok(())
}

const REPLACER: &str = r#"
param([int]$AppPid, [string]$Source, [string]$Dest, [string]$Log)
$ErrorActionPreference = 'Continue'
"Seamframe update $(Get-Date -Format o)" | Out-File -FilePath $Log -Encoding utf8
try { Wait-Process -Id $AppPid -Timeout 60 -ErrorAction Stop } catch { }
Start-Sleep -Milliseconds 500
$ok = $false
for ($i = 0; $i -lt 10 -and -not $ok; $i++) {
    & robocopy.exe $Source $Dest /E /R:2 /W:1 /NFL /NDL /NJH /NJS /NP | Out-File -FilePath $Log -Append -Encoding utf8
    $ok = $LASTEXITCODE -lt 8
    "robocopy exit $LASTEXITCODE" | Out-File -FilePath $Log -Append -Encoding utf8
    if (-not $ok) { Start-Sleep -Seconds 1 }
}
Start-Process -FilePath (Join-Path $Dest 'seamframe.exe') -WorkingDirectory $Dest
"#;

fn launch_replacer(work: &Path, staged: &Path, dest: &Path) -> Result<(), String> {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    const CREATE_NEW_PROCESS_GROUP: u32 = 0x0000_0200;
    const DETACHED_PROCESS: u32 = 0x0000_0008;

    let script = work.join("apply-update.ps1");
    std::fs::write(&script, REPLACER).map_err(|e| format!("script: {e}"))?;
    let log = work.join("apply-update.log");
    let ps = std::env::var_os("SystemRoot")
        .map(|r| PathBuf::from(r).join(r"System32\WindowsPowerShell\v1.0\powershell.exe"))
        .filter(|p| p.is_file())
        .unwrap_or_else(|| PathBuf::from("powershell.exe"));

    std::process::Command::new(ps)
        .args(["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File"])
        .arg(&script)
        .arg("-AppPid")
        .arg(std::process::id().to_string())
        .arg("-Source")
        .arg(staged)
        .arg("-Dest")
        .arg(dest)
        .arg("-Log")
        .arg(&log)
        .creation_flags(CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP | DETACHED_PROCESS)
        .spawn()
        .map_err(|e| format!("could not start the updater: {e}"))?;
    log::info!("update staged in {}, replacing {}", staged.display(), dest.display());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn versions() {
        assert!(is_newer("v0.2.0", "0.1.0"));
        assert!(is_newer("0.1.1", "0.1.0"));
        assert!(is_newer("1.0", "0.9.9"));
        assert!(!is_newer("v0.1.0", "0.1.0"));
        assert!(!is_newer("0.0.9", "0.1.0"));
        assert!(!is_newer("garbage", "0.1.0"));
        assert_eq!(parse_version("v1.2.3-beta.1"), Some((1, 2, 3)));
    }
}
