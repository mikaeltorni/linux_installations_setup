//! Install SmartGit from the official, checksum-pinned Linux archive.

use crate::system::{
    apt_install, capture, env_value, log, msg, need_cmd, run, run_quiet, write_file, TempDir,
};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;

// The address and checksum belong together: update both for a new release.
const DEFAULT_URL: &str =
    "https://download.smartgit.dev/smartgit/smartgit-26_1_059-linux-amd64.tar.gz";
const DEFAULT_SHA256: &str = "ea7c7b7854c2e71385a8fb23814b4ec38fd8f6e63311d76a4d048754c124d50d";

/// Choose the archive address and its checksum. A changed address needs its own
/// checksum, so a redirect can never pass as the default release.
///
/// Parameters: url - optional address override; sha256 - optional checksum override.
/// Returns: the pair, or none after logging the refusal.
fn archive_pin(url: Option<String>, sha256: Option<String>) -> Option<(String, String)> {
    let url = url.unwrap_or_else(|| DEFAULT_URL.into());
    let sha256 = sha256.unwrap_or_else(|| DEFAULT_SHA256.into());
    if url != DEFAULT_URL && sha256 == DEFAULT_SHA256 {
        log("error", &format!("LIS_SMARTGIT_ARCHIVE_URL is overridden to {url} but LIS_SMARTGIT_ARCHIVE_SHA256 is not set to a matching override; a URL override requires LIS_SMARTGIT_ARCHIVE_SHA256 set too. Refusing to install."));
        return None;
    }
    Some((url, sha256))
}

/// Install the GTK 3 runtime under the name this Ubuntu release uses.
///
/// Parameters: none.
/// Returns: None; SmartGit is installed even when no package is known.
fn install_gtk() {
    let package = ["libgtk-3-0t64", "libgtk-3-0"]
        .into_iter()
        .find(|package| run_quiet("apt-cache", &["show", package]));
    match package {
        Some(package) => {
            apt_install(&[package]);
        }
        None => log("warn", "No GTK 3 runtime package is available in the current APT cache; continuing with SmartGit archive installation."),
    }
}

/// Test whether the extracted tree has the launcher and both icons.
///
/// Parameters: tree - extracted SmartGit directory.
/// Returns: true for a complete tree.
fn is_complete(tree: &Path) -> bool {
    let launcher = tree.join("bin/smartgit.sh");
    launcher
        .metadata()
        .is_ok_and(|file| file.permissions().mode() & 0o111 != 0)
        && tree.join("bin/smartgit.svg").is_file()
        && tree.join("bin/smartgit-256.png").is_file()
}

/// Download, verify and extract the archive.
///
/// Parameters: url - archive address; sha256 - expected checksum; work -
/// private directory that receives a smartgit folder.
/// Returns: true when a verified, complete tree was extracted.
fn fetch(url: &str, sha256: &str, work: &Path) -> bool {
    let archive = work.join("smartgit.tar.gz");
    let (archive, work_text) = (archive.to_string_lossy(), work.to_string_lossy());
    if !run("curl", &["-fsSL", "-o", &archive, "--", url]) {
        log(
            "error",
            &format!("Failed to download SmartGit archive from {url}"),
        );
        return false;
    }
    let output = capture("sha256sum", &[&*archive]).unwrap_or_default();
    let actual = output.split_whitespace().next().unwrap_or_default();
    if !actual.eq_ignore_ascii_case(sha256) {
        log(
            "error",
            "SmartGit archive checksum verification failed; refusing installation.",
        );
        return false;
    }
    if !run("tar", &["-xzf", &*archive, "-C", &*work_text]) {
        log("error", "Failed to extract the SmartGit archive.");
        return false;
    }
    if !is_complete(&work.join("smartgit")) {
        log(
            "error",
            "SmartGit archive did not contain the expected launcher and PNG icon.",
        );
        return false;
    }
    true
}

/// Write and validate the desktop entry.
///
/// Parameters: file - destination; current - stable installation path.
/// Returns: true for a valid entry.
fn write_desktop_entry(file: &Path, current: &str) -> bool {
    let entry = format!(
        "[Desktop Entry]\nVersion=1.0\nType=Application\nName=SmartGit\nComment=Git client\n\
         Exec={current}/bin/smartgit.sh %U\nIcon={current}/bin/smartgit-256.png\n\
         Terminal=false\nCategories=Development;RevisionControl;\nStartupNotify=true\n\
         StartupWMClass=SmartGit\n"
    );
    if !write_file(file, &entry) {
        return false;
    }
    let valid = !need_cmd("desktop-file-validate") || run("desktop-file-validate", &[file]);
    if !valid {
        log(
            "error",
            "Generated SmartGit desktop entry failed validation.",
        );
    }
    valid
}

/// Read a path's directory.
///
/// Parameters: path - file path.
/// Returns: its directory, or the current one.
fn directory(path: &str) -> &str {
    Path::new(path)
        .parent()
        .and_then(Path::to_str)
        .filter(|parent| !parent.is_empty())
        .unwrap_or(".")
}

/// Move the tree into place and point the stable links at it.
///
/// Parameters: work - directory with the extracted tree and desktop entry;
/// target - versioned directory; current - stable link; desktop - desktop
/// entry path; launcher - command link.
/// Returns: true when every step succeeded.
fn deploy(work: &Path, target: &str, current: &str, desktop: &str, launcher: &str) -> bool {
    let directories = [directory(target), directory(desktop), directory(launcher)];
    if !run(
        "install",
        &[&["-m", "0755", "-d"], &directories[..]].concat(),
    ) {
        log(
            "error",
            "Could not create SmartGit installation directories.",
        );
        return false;
    }
    // Replace an incomplete earlier copy of the same version.
    let cleared = match fs::symlink_metadata(target) {
        Ok(data) if data.is_dir() => fs::remove_dir_all(target).is_ok(),
        Ok(_) => fs::remove_file(target).is_ok(),
        Err(_) => true,
    };
    let extracted = work.join("smartgit");
    if !cleared || !run("mv", &[&*extracted.to_string_lossy(), target]) {
        log("error", &format!("Could not move SmartGit into {target}"));
        return false;
    }
    let entry = work.join("smartgit.desktop");
    if !run("ln", &["-sfn", target, current])
        || !run(
            "ln",
            &["-sfn", &format!("{current}/bin/smartgit.sh"), launcher],
        )
        || !run(
            "install",
            &["-m", "0644", &*entry.to_string_lossy(), desktop],
        )
    {
        log(
            "error",
            "Could not finish SmartGit launcher or desktop-entry installation.",
        );
        return false;
    }
    if need_cmd("update-desktop-database")
        && !run_quiet("update-desktop-database", &[directory(desktop)])
    {
        log(
            "warn",
            "Could not refresh the desktop application database after SmartGit installation.",
        );
    }
    true
}

/// Install the pinned SmartGit release.
///
/// Parameters: operands - version, versioned directory, stable link, desktop
/// entry and command link.
/// Returns: true when SmartGit is installed.
pub fn install([version, target, current, desktop, launcher]: [&str; 5]) -> bool {
    let Some((url, sha256)) = archive_pin(
        env_value("LIS_SMARTGIT_ARCHIVE_URL"),
        env_value("LIS_SMARTGIT_ARCHIVE_SHA256"),
    ) else {
        return false;
    };
    msg(&format!(
        "Installing SmartGit {version} from the official archive"
    ));
    install_gtk();
    let Some(work) = TempDir::create() else {
        return false;
    };
    let installed = fetch(&url, &sha256, work.path())
        && write_desktop_entry(&work.path().join("smartgit.desktop"), current)
        && deploy(work.path(), target, current, desktop, launcher);
    if installed {
        log(
            "info",
            &format!("SmartGit {version} installed at {current}"),
        );
    }
    installed
}
