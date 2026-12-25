//! Install NVIDIA drivers and the CUDA toolkit behind an update-safety policy.

use crate::system::{
    apt_install, capture, env_value, is_root, log, msg, need_cmd, note_sudo_required, run,
    run_quiet, shell_quote,
};
use std::process::Command;

/// Drivers tried in order when Ubuntu recommends none.
const FALLBACK_DRIVERS: [&str; 5] = [
    "nvidia-driver-595-open",
    "nvidia-driver-595",
    "nvidia-driver-590",
    "nvidia-driver-580",
    "nvidia-driver-570",
];

/// Extract the recommended driver from `ubuntu-drivers devices`.
///
/// Parameters: devices - command output.
/// Returns: the package of the first recommended driver line, or none.
fn recommended_driver(devices: &str) -> Option<String> {
    devices
        .lines()
        .filter(|line| line.contains("recommended"))
        .find_map(|line| {
            let (key, value) = line.split_once(':')?;
            (key.trim_end() == "driver")
                .then(|| value.split_whitespace().next())
                .flatten()
                .map(str::to_owned)
        })
}

/// Choose the driver package: the user's override, Ubuntu's recommendation,
/// then the first known driver in the APT cache.
///
/// Parameters: none.
/// Returns: a package name, or none when nothing suitable exists.
fn choose_driver() -> Option<String> {
    env_value("LIS_NVIDIA_DRIVER_PACKAGE")
        .or_else(|| recommended_driver(&capture("ubuntu-drivers", &["devices"])?))
        .or_else(|| {
            FALLBACK_DRIVERS
                .into_iter()
                .find(|package| run_quiet("apt-cache", &["show", package]))
                .map(str::to_owned)
        })
}

/// Install the unattended-update exclusion, or defer it without root.
///
/// Parameters: source - packaged policy file; destination - APT configuration file.
/// Returns: true when it is installed or deferred.
fn install_update_policy(source: &str, destination: &str) -> bool {
    if is_root() {
        return run("install", &["-D", "-m", "0644", source, destination]);
    }
    note_sudo_required(&format!(
        "sudo install -D -m 0644 {} {}",
        shell_quote(source),
        shell_quote(destination)
    ));
    true
}

/// Report whether NVML answers, without disrupting the running desktop.
///
/// Parameters: none.
/// Returns: None; new drivers may need a reboot the user chooses.
fn check_health() {
    if !need_cmd("nvidia-smi") {
        return;
    }
    let Ok(output) = Command::new("nvidia-smi").arg("-L").output() else {
        return;
    };
    let text = [output.stdout, output.stderr].concat();
    let text = String::from_utf8_lossy(&text);
    let text = text.trim_end();
    if output.status.success() {
        msg(&format!("NVIDIA GPU query succeeded: {text}"));
        return;
    }
    msg(&format!("NVIDIA GPU query failed: {text}"));
    msg(if text.contains("Driver/library version mismatch") {
        "The loaded NVIDIA kernel driver differs from its updated libraries. Save your work and reboot when ready to restore nvidia-smi and taskbar GPU readings."
    } else {
        "Check NVIDIA driver installation and kernel logs before relying on GPU readings."
    });
}

/// Keep the driver state warm between applications. Some driver packages have
/// no persistence unit, so a failed enable is only logged.
///
/// Parameters: none.
/// Returns: the systemd reload status.
fn enable_persistence() -> bool {
    msg("Enabling NVIDIA persistence daemon service");
    if run_quiet("systemctl", &["enable", "nvidia-persistenced.service"]) {
        msg("Enabled nvidia-persistenced.service");
    } else {
        log(
            "warn",
            "nvidia-persistenced.service not available; skipping enable",
        );
    }
    run("systemctl", &["daemon-reload"])
}

/// Protect running sessions from driver updates, then install the packages.
///
/// Parameters: operands - packaged policy file and its APT destination.
/// Returns: false when the policy or the service setup fails; package failures
/// are left to APT's own output.
pub fn install([policy, destination]: [&str; 2]) -> bool {
    if !install_update_policy(policy, destination) {
        return false;
    }
    msg("Installing NVIDIA drivers and CUDA toolkit");
    let driver = choose_driver();
    log(
        "debug",
        &format!(
            "Selected NVIDIA driver package: {}",
            driver.as_deref().unwrap_or("<none>")
        ),
    );
    match driver {
        Some(package) => {
            msg(&format!("Installing NVIDIA driver package: {package}"));
            apt_install(&[&package]);
        }
        None => log("warn", "No suitable NVIDIA driver package found."),
    }
    apt_install(&["cuda-toolkit"]);
    apt_install(&["nvidia-cuda-dev", "nvidia-cuda-toolkit"]);
    check_health();
    enable_persistence()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Read the recommended driver and ignore other lines.
    ///
    /// Parameters: none.
    /// Returns: None.
    #[test]
    fn reads_the_recommended_driver() {
        let devices = "vendor   : NVIDIA Corporation\n\
                       driver   : nvidia-driver-580 - distro non-free\n\
                       driver   : nvidia-driver-595-open - distro non-free recommended\n";
        assert_eq!(
            recommended_driver(devices).as_deref(),
            Some("nvidia-driver-595-open")
        );
        assert_eq!(recommended_driver("model : recommended"), None);
    }
}
