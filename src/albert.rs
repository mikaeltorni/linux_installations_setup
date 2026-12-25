//! Install the Albert launcher and enable its Applications provider.

use crate::apt_source::{enable, install_key, remove, PinnedKey};
use crate::system::{capture, env_value, log, msg, run, TempDir};
use std::fs;
use std::path::Path;

// One key signs every Ubuntu series of the repository.
const KEY_FINGERPRINT: &str = "A4B83CD05FDF5C5178482D4A1488EB46E192A257";
const REPOSITORY: &str = "https://download.opensuse.org/repositories/home:/manuelschneid3r";

/// Read one value of an os-release file.
///
/// Parameters: text - file content; key - variable name.
/// Returns: the unquoted value, or none when it is absent or empty.
fn os_release_value(text: &str, key: &str) -> Option<String> {
    text.lines()
        .find_map(|line| line.strip_prefix(key)?.strip_prefix('='))
        .map(|value| value.replace('"', ""))
        .filter(|value| !value.is_empty())
}

/// Map an Ubuntu release to its repository series.
///
/// Parameters: codename - release codename; version - release number.
/// Returns: the series directory, or none for unsupported releases.
fn series_for(codename: &str, version: &str) -> Option<&'static str> {
    [
        ("noble", "24.04", "xUbuntu_24.04"),
        ("jammy", "22.04", "xUbuntu_22.04"),
        ("focal", "20.04", "xUbuntu_20.04"),
    ]
    .into_iter()
    .find(|(name, number, _)| codename == *name || version.starts_with(number))
    .map(|(_, _, series)| series)
}

/// Detect the repository series of this machine.
///
/// Parameters: none; LIS_ALBERT_OBS_SERIES overrides the detection.
/// Returns: the series, or none for unsupported releases.
fn detect_series() -> Option<String> {
    if let Some(series) = env_value("LIS_ALBERT_OBS_SERIES") {
        return Some(series);
    }
    let text = fs::read_to_string("/etc/os-release").unwrap_or_default();
    let release = |option| capture("lsb_release", &[option]).filter(|value| !value.is_empty());
    let codename = release("-cs")
        .or_else(|| os_release_value(&text, "VERSION_CODENAME"))
        .or_else(|| os_release_value(&text, "UBUNTU_CODENAME"));
    let version = release("-rs").or_else(|| os_release_value(&text, "VERSION_ID"));
    series_for(&codename.unwrap_or_default(), &version.unwrap_or_default()).map(str::to_owned)
}

/// Test whether a file exists with content.
///
/// Parameters: file - path.
/// Returns: true for a non-empty file.
fn has_content(file: &str) -> bool {
    fs::metadata(file).is_ok_and(|data| data.len() > 0)
}

/// Install Albert from its openSUSE Build Service repository. The key is
/// scoped to that repository instead of the legacy trusted.gpg.d, which APT
/// trusts for every source.
///
/// Parameters: operands - APT configuration root.
/// Returns: true when Albert is installed, false when it was skipped or failed.
pub fn install([apt_dir]: [&str; 1]) -> bool {
    let Some(series) = detect_series() else {
        log(
            "warn",
            "Could not detect Ubuntu codename for Albert OBS repo; skipping Albert install.",
        );
        return false;
    };
    msg(&format!("Installing Albert launcher from OBS ({series})"));
    let source = format!("{apt_dir}/sources.list.d/home:manuelschneid3r.list");
    let keyring = format!("{apt_dir}/keyrings/home_manuelschneid3r.gpg");
    if !Path::new(&source).is_file() || !has_content(&keyring) {
        let key = PinnedKey {
            label: "Albert OBS Release.key",
            url: &format!("{REPOSITORY}/{series}/Release.key"),
            fingerprint: KEY_FINGERPRINT,
            curl_options: &[],
        };
        if !install_key(&key, apt_dir, &keyring) {
            log("error", "Skipping Albert install.");
            return false;
        }
        remove(&[&format!("{apt_dir}/trusted.gpg.d/home_manuelschneid3r.gpg")]);
        let line = format!("deb [signed-by={keyring}] {REPOSITORY}/{series}/ /");
        let failure = "apt update failed while adding Albert OBS repo; skipping Albert install.";
        if !enable(&source, &line, failure) {
            return false;
        }
    }
    if !run("apt", &["install", "-y", "albert"]) {
        log(
            "error",
            &format!("Failed to install albert from OBS ({series})."),
        );
        remove(&[&source, &keyring]);
        return false;
    }
    true
}

/// Set `enabled=true` in the `[applications]` section and keep everything else.
///
/// Parameters: config - Albert configuration text.
/// Returns: the updated text; a missing section is appended.
fn with_applications_enabled(config: &str) -> String {
    let mut lines: Vec<&str> = Vec::new();
    let mut in_section = false;
    let mut section_seen = false;
    let mut pending = false;
    for line in config.lines() {
        if line.starts_with('[') {
            if pending {
                lines.push("enabled=true");
            }
            in_section = line == "[applications]";
            pending = in_section && !section_seen;
            section_seen |= in_section;
        } else if in_section
            && line
                .split_once('=')
                .is_some_and(|(key, _)| key.trim() == "enabled")
        {
            if pending {
                lines.push("enabled=true");
                pending = false;
            }
            continue;
        }
        lines.push(line);
    }
    if pending {
        lines.push("enabled=true");
    }
    if !section_seen {
        lines.extend(["", "[applications]", "enabled=true"]);
    }
    lines.join("\n") + "\n"
}

/// Enable the Applications provider in the desktop user's configuration. Run
/// this as that user so the files keep their owner.
///
/// Parameters: operands - Albert configuration file.
/// Returns: true when the configuration was written.
pub fn enable_applications([config]: [&str; 1]) -> bool {
    let write = || -> Option<()> {
        let directory = Path::new(config).parent()?.to_str()?;
        run("install", &["-m", "0755", "-d", directory]).then_some(())?;
        let current = if Path::new(config).exists() {
            fs::read_to_string(config).ok()?
        } else {
            String::new()
        };
        let work = TempDir::create()?;
        let updated = work.path().join("config");
        fs::write(&updated, with_applications_enabled(&current)).ok()?;
        run("install", &["-m", "0644", updated.to_str()?, config]).then_some(())
    };
    let written = write().is_some();
    if !written {
        log(
            "warn",
            &format!("Could not enable Albert Applications provider in {config}."),
        );
    }
    written
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Map releases by codename or number.
    ///
    /// Parameters: none.
    /// Returns: None.
    #[test]
    fn maps_supported_releases() {
        assert_eq!(series_for("noble", ""), Some("xUbuntu_24.04"));
        assert_eq!(series_for("mint", "22.04.5"), Some("xUbuntu_22.04"));
        assert_eq!(series_for("plucky", "25.04"), None);
        assert_eq!(series_for("", ""), None);
        assert_eq!(
            os_release_value("VERSION_ID=\"24.04\"\n", "VERSION_ID").as_deref(),
            Some("24.04")
        );
    }

    /// Enable the provider once wherever the section stands.
    ///
    /// Parameters: none.
    /// Returns: None.
    #[test]
    fn enables_applications_and_keeps_other_settings() {
        let cases = [
            ("", "\n[applications]\nenabled=true\n"),
            (
                "[a]\nenabled=false\n[applications]\n enabled = false\nenabled=x\nk=v\n[c]\nv=1\n",
                "[a]\nenabled=false\n[applications]\nenabled=true\nk=v\n[c]\nv=1\n",
            ),
            (
                "[applications]\nk=v\n[c]\n",
                "[applications]\nk=v\nenabled=true\n[c]\n",
            ),
            ("[applications]\n", "[applications]\nenabled=true\n"),
        ];
        for (before, after) in cases {
            assert_eq!(with_applications_enabled(before), after, "input {before:?}");
            assert_eq!(
                with_applications_enabled(after),
                after,
                "rerun of {after:?}"
            );
        }
    }
}
