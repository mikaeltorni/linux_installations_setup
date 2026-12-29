//! Install Google Chrome, GitHub CLI and Node.js from their own repositories.

use crate::apt_source::{
    architecture, create_directories, enable, fetch_key, install_key, place_keyring, remove,
    PinnedKey,
};
use crate::system::{apt_install, log, msg, need_cmd, run};

// Fingerprints verified against the vendors' published keys on 2026-12-07.
const CHROME_KEY: PinnedKey = PinnedKey {
    label: "Google signing key",
    url: "https://dl.google.com/linux/linux_signing_key.pub",
    fingerprint: "EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796",
    curl_options: &[],
};
const GH_KEY: PinnedKey = PinnedKey {
    label: "GitHub CLI keyring",
    url: "https://cli.github.com/packages/githubcli-archive-keyring.gpg",
    fingerprint: "2C6106201985B60E6C7AC87323F3D4EA75716059",
    curl_options: &[],
};
const NODE_KEY: PinnedKey = PinnedKey {
    label: "NodeSource signing key",
    url: "https://deb.nodesource.com/gpgkey/nodesource.gpg.key",
    fingerprint: "6F71F525282841EEDAF851B42F59B5F99B1BE0B4",
    curl_options: &["--max-time", "300"],
};

/// Install Google Chrome from Google's APT repository.
///
/// Parameters: operands - APT configuration root.
/// Returns: true; failures are reported in the log and leave Chrome out.
pub fn install_chrome([apt_dir]: [&str; 1]) -> bool {
    msg("Installing Google Chrome (stable)");
    let keyring = format!("{apt_dir}/keyrings/google-chrome.gpg");
    let source = format!("{apt_dir}/sources.list.d/google-chrome.list");
    if !install_key(&CHROME_KEY, apt_dir, &keyring) {
        log("error", "Skipping Chrome installation.");
        return true;
    }
    let line = format!(
        "deb [arch={} signed-by={keyring}] https://dl.google.com/linux/chrome/deb/ stable main",
        architecture()
    );
    if !enable(
        &source,
        &line,
        "apt update failed while adding Google Chrome repository.",
    ) {
        return true;
    }
    if !run("apt", &["install", "-y", "google-chrome-stable"]) {
        log("error", "Failed to install google-chrome-stable package.");
        remove(&[&source]);
    }
    true
}

/// Add GitHub's APT repository. The published keyring is already binary, so it
/// is installed as downloaded.
///
/// Parameters: apt_dir - APT root; keyring - keyring path; source - source list.
/// Returns: None; without the repository, APT offers Ubuntu's own package.
fn add_gh_repository(apt_dir: &str, keyring: &str, source: &str) {
    let download = format!("{keyring}.tmp");
    log(
        "info",
        &format!("Downloading GitHub CLI apt keyring to {keyring}"),
    );
    if !create_directories(apt_dir)
        || !fetch_key(&GH_KEY, &download)
        || !place_keyring(&download, keyring)
    {
        log("error", "Falling back to the Ubuntu gh package.");
        return;
    }
    let line = format!(
        "deb [arch={} signed-by={keyring}] https://cli.github.com/packages stable main",
        architecture()
    );
    let failure = "apt update failed after adding GitHub CLI repo; removing that source and falling back to Ubuntu gh package.";
    if !enable(source, &line, failure) {
        remove(&[source, keyring]);
        if !run("apt", &["update", "-y"]) {
            log("warn", "apt update still failed after removing GitHub CLI repo; attempting gh install from existing package indexes.");
        }
    }
}

/// Install GitHub CLI, also repairing a repository whose keyring is missing.
///
/// Parameters: operands - APT root, keyring path and source list.
/// Returns: true when APT installs the package.
pub fn install_gh([apt_dir, keyring, source]: [&str; 3]) -> bool {
    if need_cmd("gh") {
        log("warn", "GitHub CLI binary exists but its apt source keyring is missing or empty; repairing repository configuration.");
    }
    msg("Installing GitHub CLI (gh)");
    apt_install(&["curl", "apt-transport-https", "gnupg"]);
    add_gh_repository(apt_dir, keyring, source);
    run("apt", &["install", "-y", "gh"])
}

/// Install Node.js and npm from NodeSource. Its setup script is never
/// downloaded or executed.
///
/// Parameters: operands - APT root and Node.js major version.
/// Returns: true when setup and package installation succeed. The caller verifies Node and npm.
pub fn install_nodejs([apt_dir, major]: [&str; 2]) -> bool {
    eprintln!("apt_dir={apt_dir} major={major}");
    msg("Installing Node.js 22 and npm from NodeSource");
    if !apt_install(&["ca-certificates", "curl", "gnupg"]) {
        eprintln!("false");
        return false;
    }
    let keyring = format!("{apt_dir}/keyrings/nodesource.gpg");
    let source = format!("{apt_dir}/sources.list.d/nodesource.list");
    if !install_key(&NODE_KEY, apt_dir, &keyring) {
        eprintln!("false");
        return false;
    }
    log(
        "info",
        &format!(
            "Configuring the NodeSource Node.js {major} APT repository (no setup script executed)"
        ),
    );
    let line = format!(
        "deb [arch=amd64 signed-by={keyring}] https://deb.nodesource.com/node_{major}.x nodistro main"
    );
    if !enable(
        &source,
        &line,
        "apt update failed after adding the NodeSource repository",
    ) {
        remove(&[&source, &keyring]);
        eprintln!("false");
        return false;
    }
    // Restore npm even when the current NodeSource package is already installed.
    let installed = apt_install(&["--reinstall", "nodejs"]);
    eprintln!("{installed}");
    installed
}
