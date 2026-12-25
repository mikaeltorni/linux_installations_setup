//! Select the kernel with working MT7922 Bluetooth for the next boot.

use crate::system::{capture, is_root, log, msg, need_cmd, note_sudo_required, run};
use std::fs;
use std::path::{Path, PathBuf};

const INSTALLED_MENU: &str = "/boot/grub/grub.cfg";

/// Log a Bluetooth kernel error.
///
/// Parameters: message - failure detail.
/// Returns: None.
fn error(message: &str) {
    log("error", &format!("Bluetooth kernel fix: {message}"));
}

/// Extract the GRUB ID of a kernel's menu entry.
///
/// Parameters: menu - grub.cfg text; kernel - kernel release.
/// Returns: the ID, or an explanation of what is missing. The ID is used
/// because menu titles are localized.
fn menu_id<'a>(menu: &'a str, kernel: &str) -> Result<&'a str, &'static str> {
    let title = format!("menuentry 'Ubuntu, with Linux {kernel}'");
    let entry = menu
        .lines()
        .find(|line| line.contains(&title))
        .ok_or("kernel menu entry not found")?;
    entry
        .rsplit_once("menuentry_id_option")
        .and_then(|(_, rest)| rest.trim_start().strip_prefix('\''))
        .and_then(|rest| rest.split_once('\''))
        .map(|(id, _)| id)
        .filter(|id| !id.is_empty())
        .ok_or("menu entry has no GRUB ID")
}

/// Find an existing GRUB defaults backup.
///
/// Parameters: directory - backup directory; content - current defaults.
/// Returns: a backup with identical content, or none.
fn matching_backup(directory: &Path, content: &[u8]) -> Option<PathBuf> {
    fs::read_dir(directory)
        .ok()?
        .flatten()
        .filter(|entry| {
            entry
                .file_name()
                .to_string_lossy()
                .starts_with("grub.backup.")
        })
        .map(|entry| entry.path())
        .find(|path| path.is_file() && fs::read(path).is_ok_and(|old| old == content))
}

/// Back up the GRUB defaults once per distinct content.
///
/// Parameters: config - GRUB defaults file; directory - backup directory.
/// Returns: true when an identical backup exists or was created.
fn back_up_defaults(config: &str, directory: &str) -> bool {
    let Ok(content) = fs::read(config) else {
        error(&format!("GRUB defaults file is missing: {config}"));
        return false;
    };
    let directory = Path::new(directory);
    if !directory.is_dir() {
        error(&format!(
            "GRUB backup directory is missing: {}",
            directory.display()
        ));
        return false;
    }
    if let Some(existing) = matching_backup(directory, &content) {
        log(
            "info",
            &format!(
                "Bluetooth kernel fix: reusing existing GRUB backup {}",
                existing.display()
            ),
        );
        return true;
    }
    let stamp = capture("date", &["+%Y%m%d-%H%M%S"]).unwrap_or_else(|| "unknown-time".into());
    let first = directory.join(format!("grub.backup.{stamp}"));
    let backup = std::iter::once(first)
        .chain((1..).map(|suffix| directory.join(format!("grub.backup.{stamp}.{suffix}"))))
        .find(|path| !path.exists())
        .expect("the suffix sequence is unbounded");
    let backup = backup.to_string_lossy();
    if !run("install", &["-m", "0644", config, &backup]) {
        error(&format!("could not back up {config} to {backup}"));
        return false;
    }
    log(
        "info",
        &format!("Bluetooth kernel fix: backed up {config} to {backup}"),
    );
    true
}

/// Detect an Ubuntu live session, which boots from the ISO and has no GRUB menu.
///
/// Parameters: menu - configured grub.cfg path.
/// Returns: true only for the standard path on live media.
fn on_live_media(menu: &str) -> bool {
    let filesystem = |mount| capture("findmnt", &["-no", "FSTYPE", mount]);
    menu == INSTALLED_MENU
        && !Path::new(menu).exists()
        && Path::new("/cdrom/casper/filesystem.size").is_file()
        && filesystem("/").as_deref() == Some("overlay")
        && filesystem("/rofs").as_deref() == Some("squashfs")
}

/// Back up the GRUB defaults and select the kernel for the next boot only.
/// The machine is never rebooted here.
///
/// Parameters: operands - kernel release, GRUB defaults file, backup directory,
/// grub.cfg and grubenv.
/// Returns: true on success, on live media or when deferred without root.
pub fn configure([kernel, config, backups, menu, environment]: [&str; 5]) -> bool {
    if !is_root() {
        note_sudo_required(&format!(
            "configure Bluetooth kernel boot fix (back up {config}, grub-reboot)"
        ));
        return true;
    }
    if on_live_media(menu) {
        msg("Skipping Bluetooth kernel selection on Ubuntu live media (no installed GRUB menu)");
        return true;
    }
    for command in ["grub-reboot", "grub-editenv"] {
        if !need_cmd(command) {
            error(&format!("{command} is unavailable"));
            return false;
        }
    }
    let Ok(text) = fs::read(menu) else {
        error(&format!("GRUB configuration is not readable: {menu}"));
        return false;
    };
    let text = String::from_utf8_lossy(&text);
    let id = match menu_id(&text, kernel) {
        Ok(id) => id,
        Err(problem) => {
            error(&format!("{problem} for {kernel} in {menu}"));
            return false;
        }
    };
    if !back_up_defaults(config, backups) {
        return false;
    }
    log(
        "info",
        &format!("Bluetooth kernel fix: selecting {id} for the next boot"),
    );
    if !run("grub-reboot", &[id]) {
        error("failed to set the next GRUB entry");
        return false;
    }
    let expected = format!("next_entry={id}");
    let confirmed = capture("grub-editenv", &[environment, "list"])
        .is_some_and(|list| list.lines().any(|line| line == expected));
    if !confirmed {
        error(&format!("GRUB did not confirm {expected}"));
        return false;
    }
    msg(&format!(
        "Bluetooth kernel fix configured for next boot ({id}); reboot was not requested"
    ));
    true
}
