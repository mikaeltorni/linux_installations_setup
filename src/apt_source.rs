//! Add third-party APT repositories whose signing keys match a pinned fingerprint.

use crate::system::{capture, log, run, write_file, TempDir};
use std::fs::{self, File};
use std::path::Path;
use std::process::Command;

/// A signing key that is trusted only when its primary fingerprint matches.
/// The fingerprints are constants, never settings, so nobody can blank a pin.
pub struct PinnedKey<'a> {
    /// Name used in messages.
    pub label: &'a str,
    /// Download address.
    pub url: &'a str,
    /// Expected primary fingerprint in upper case.
    pub fingerprint: &'a str,
    /// Extra curl options.
    pub curl_options: &'a [&'a str],
}

/// Read a key file's primary fingerprint.
///
/// Parameters: file - armored or binary key.
/// Returns: the fingerprint in upper case, or none when it is unreadable.
fn key_fingerprint(file: &str) -> Option<String> {
    capture("gpg", &["--show-keys", "--with-colons", file])?
        .lines()
        .find(|line| line.starts_with("fpr:"))
        .and_then(|line| line.split(':').nth(9))
        .filter(|fingerprint| !fingerprint.is_empty())
        .map(str::to_ascii_uppercase)
}

/// Download a key and keep it only when it matches its pin.
///
/// Parameters: key - pinned key; file - download destination.
/// Returns: true for a verified key; otherwise the file is removed.
pub fn fetch_key(key: &PinnedKey, file: &str) -> bool {
    let mut arguments = vec!["-fsSL"];
    arguments.extend(key.curl_options);
    arguments.extend([key.url, "-o", file]);
    if !run("curl", &arguments) {
        log(
            "error",
            &format!("Failed to download the {} from {}", key.label, key.url),
        );
        remove(&[file]);
        return false;
    }
    let found = key_fingerprint(file);
    if found.as_deref() != Some(key.fingerprint) {
        log(
            "error",
            &format!(
                "{} fingerprint mismatch: expected {}, got '{}'; refusing to trust the key",
                key.label,
                key.fingerprint,
                found.as_deref().unwrap_or("<unreadable>")
            ),
        );
        remove(&[file]);
        return false;
    }
    log(
        "info",
        &format!("{} fingerprint verified ({})", key.label, key.fingerprint),
    );
    true
}

/// Create the keyring and source directories of an APT root.
///
/// Parameters: apt_dir - APT configuration root.
/// Returns: true when both directories exist.
pub fn create_directories(apt_dir: &str) -> bool {
    let created = run(
        "install",
        &[
            "-m",
            "0755",
            "-d",
            &format!("{apt_dir}/keyrings"),
            &format!("{apt_dir}/sources.list.d"),
        ],
    );
    if !created {
        log(
            "error",
            &format!("Could not create APT keyring/source directories under {apt_dir}"),
        );
    }
    created
}

/// Convert an armored key to the binary keyring format.
///
/// Parameters: armored - verified key file; binary - destination.
/// Returns: true when gpg succeeds.
fn dearmor(armored: &Path, binary: &Path) -> bool {
    let (Ok(input), Ok(output)) = (File::open(armored), File::create(binary)) else {
        return false;
    };
    Command::new("gpg")
        .arg("--dearmor")
        .stdin(input)
        .stdout(output)
        .status()
        .is_ok_and(|status| status.success())
}

/// Move a finished keyring into place, readable for APT's own user.
///
/// Parameters: file - finished keyring; keyring - final path.
/// Returns: true when it is in place.
pub fn place_keyring(file: &str, keyring: &str) -> bool {
    run("chmod", &["0644", file]) && run("mv", &["-f", file, keyring])
}

/// Install a pinned key as a keyring. The APT root changes only after the key
/// is verified.
///
/// Parameters: key - pinned key; apt_dir - APT root; keyring - final path.
/// Returns: true when the keyring is installed.
pub fn install_key(key: &PinnedKey, apt_dir: &str, keyring: &str) -> bool {
    let Some(work) = TempDir::create() else {
        return false;
    };
    let armored = work.path().join("key");
    let binary = work.path().join("keyring");
    if !fetch_key(key, &armored.to_string_lossy()) || !create_directories(apt_dir) {
        return false;
    }
    if !dearmor(&armored, &binary) {
        log(
            "error",
            &format!("Failed to dearmor the verified {}", key.label),
        );
        return false;
    }
    if !place_keyring(&binary.to_string_lossy(), keyring) {
        log(
            "error",
            &format!("Could not install the {} at {keyring}", key.label),
        );
        return false;
    }
    true
}

/// Write a one-line source list and refresh the APT cache.
///
/// Parameters: file - source list; line - complete source line; failure -
/// message logged when the refresh fails.
/// Returns: true when APT accepts the new source.
pub fn enable(file: &str, line: &str, failure: &str) -> bool {
    if !write_file(Path::new(file), &format!("{line}\n")) {
        return false;
    }
    let refreshed = run("apt", &["update", "-y"]);
    if !refreshed {
        log("error", failure);
    }
    refreshed
}

/// Delete files that may not exist.
///
/// Parameters: files - paths.
/// Returns: None.
pub fn remove(files: &[&str]) {
    for file in files {
        // A missing file is the wanted result; other errors surface in APT.
        let _ = fs::remove_file(file);
    }
}

/// Read the machine's Debian architecture.
///
/// Parameters: none.
/// Returns: the architecture name, or an empty string when dpkg fails.
pub fn architecture() -> String {
    capture("dpkg", &["--print-architecture"]).unwrap_or_default()
}
