//! Install balenaEtcher from a checksum-verified GitHub release.

use crate::system::{apt_install, capture, log, msg, run, TempDir};
use std::fs;
use std::path::Path;

const RELEASES: &str = "https://api.github.com/repos/balena-io/etcher/releases";
const CHECKSUMS: &str = "SHA256SUMS.Linux.x64.txt";
const FIRST_DEB: &str = r#"first(.assets[]? | select(.name | test("_amd64[.]deb$")))"#;

/// The parts of a release that the installation needs.
struct Release {
    tag: String,
    deb_name: String,
    deb_url: String,
}

/// Build the release API address.
///
/// Parameters: version - "latest" or a version with or without a leading v.
/// Returns: the address.
fn release_url(version: &str) -> String {
    if version == "latest" {
        format!("{RELEASES}/latest")
    } else {
        let number = version.strip_prefix('v').unwrap_or(version);
        format!("{RELEASES}/tags/v{number}")
    }
}

/// Read one value from the release document with jq.
///
/// Parameters: document - JSON file; filter - jq filter.
/// Returns: the text, empty when it is absent or unreadable.
fn query(document: &str, filter: &str) -> String {
    capture("jq", &["-r", &format!("{filter} // empty"), document]).unwrap_or_default()
}

/// Download one release file.
///
/// Parameters: url - address; file - destination; label - name for the log.
/// Returns: true on success.
fn download(url: &str, file: &str, label: &str) -> bool {
    let downloaded = run("curl", &["-fL", url, "-o", file]);
    if !downloaded {
        log("error", &format!("Failed to download {label} from {url}"));
    }
    downloaded
}

/// Find a file's checksum in a SHA256SUMS list.
///
/// Parameters: sums - list text; name - exact file name.
/// Returns: the checksum, or none without an entry.
fn listed_checksum<'a>(sums: &'a str, name: &str) -> Option<&'a str> {
    sums.lines().find_map(|line| {
        let mut fields = line.split_whitespace();
        let checksum = fields.next()?;
        (fields.next() == Some(name)).then_some(checksum)
    })
}

/// Check the package against the release's own checksum list.
///
/// Parameters: package - downloaded file; sums - downloaded list; release -
/// release details.
/// Returns: true only for a listed and matching package.
fn verify(package: &str, sums: &str, release: &Release) -> bool {
    let Release { tag, deb_name, .. } = release;
    let sums = fs::read_to_string(sums).unwrap_or_default();
    let Some(expected) = listed_checksum(&sums, deb_name) else {
        log(
            "error",
            &format!("No SHA256SUMS entry for {deb_name} in release {tag}; refusing to install."),
        );
        return false;
    };
    let output = capture("sha256sum", &[package]).unwrap_or_default();
    let actual = output.split_whitespace().next().unwrap_or_default();
    if actual != expected {
        log(
            "error",
            &format!("Etcher .deb sha256 mismatch: expected {expected}, got {actual}; refusing to install."),
        );
        return false;
    }
    log(
        "info",
        &format!("Etcher {deb_name} sha256 verified ({actual})"),
    );
    true
}

/// Resolve a release and download its package and checksum list.
///
/// Parameters: version - requested version; work - private directory;
/// package - package destination; sums - checksum list destination.
/// Returns: the release, or none after logging the failure.
fn fetch(version: &str, work: &Path, package: &str, sums: &str) -> Option<Release> {
    let document = work.join("release.json");
    let document = document.to_str()?;
    if !run("curl", &["-fsSL", &release_url(version), "-o", document]) {
        log("error", "Failed to query Etcher release API");
        return None;
    }
    let mut release = Release {
        tag: query(document, ".tag_name"),
        deb_name: query(document, &format!("{FIRST_DEB}.name")),
        deb_url: query(document, &format!("{FIRST_DEB}.browser_download_url")),
    };
    if release.tag.is_empty() {
        release.tag = "unknown".into();
    }
    // The resolved tag makes the installed build traceable.
    log(
        "info",
        &format!(
            "Balena Etcher release resolved to tag {} (LIS_ETCHER_VERSION={version})",
            release.tag
        ),
    );
    if release.deb_name.is_empty() || release.deb_url.is_empty() {
        log(
            "error",
            &format!("No amd64 Debian package found for Balena Etcher {version}."),
        );
        return None;
    }
    let sums_url = query(
        document,
        &format!(r#"first(.assets[]? | select(.name == "{CHECKSUMS}")).browser_download_url"#),
    );
    if sums_url.is_empty() {
        log(
            "error",
            &format!(
                "Release {} has no {CHECKSUMS} asset; refusing to install an unverified package.",
                release.tag
            ),
        );
        return None;
    }
    (download(&release.deb_url, package, "Etcher package")
        && download(&sums_url, sums, "Etcher checksums"))
    .then_some(release)
}

/// Install a balenaEtcher release after verifying its checksum.
///
/// Parameters: operands - "latest" or a version.
/// Returns: true; failures are reported in the log and leave Etcher out.
pub fn install([version]: [&str; 1]) -> bool {
    msg(&format!("Installing Balena Etcher ({version})"));
    apt_install(&["curl", "jq"]);
    let Some(work) = TempDir::create() else {
        return true;
    };
    let package = work.path().join("balena-etcher.deb");
    let sums = work.path().join(CHECKSUMS);
    let (package, sums) = (package.to_string_lossy(), sums.to_string_lossy());
    let Some(release) = fetch(version, work.path(), &package, &sums) else {
        return true;
    };
    if !verify(&package, &sums, &release) {
        return true;
    }
    if run("apt", &["install", "-y", &package]) {
        msg("Balena Etcher installed successfully");
    } else {
        log("error", "Failed to install balena-etcher .deb package.");
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Accept every documented version form.
    ///
    /// Parameters: none.
    /// Returns: None.
    #[test]
    fn builds_release_addresses() {
        assert!(release_url("latest").ends_with("/releases/latest"));
        assert!(release_url("2.1.9").ends_with("/releases/tags/v2.1.9"));
        assert!(release_url("v2.1.9").ends_with("/releases/tags/v2.1.9"));
    }

    /// Match checksum entries by exact name.
    ///
    /// Parameters: none.
    /// Returns: None.
    #[test]
    fn finds_exact_checksum_entries() {
        let sums = "aa  other_a.deb\nbb  a.deb\n";
        assert_eq!(listed_checksum(sums, "a.deb"), Some("bb"));
        assert_eq!(listed_checksum(sums, "b.deb"), None);
    }
}
