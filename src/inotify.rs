//! Raise the inotify limits for desktop agent and tmux workloads.

use crate::system::{is_root, log, need_cmd, note_sudo_required, run_silent, write_file};
use std::path::Path;

/// Write the sysctl drop-in and apply it live, or defer both without root.
///
/// Parameters: operands - drop-in file, then maximum user instances, user
/// watches and queued events.
/// Returns: true on success or deferral; a failed live apply is only logged.
pub fn configure([file, instances, watches, events]: [&str; 4]) -> bool {
    if !is_root() {
        note_sudo_required(&format!(
            "write {file} and apply it with sysctl (inotify limits)"
        ));
        return true;
    }
    log("info", &format!("configure_inotify_limits: writing {file}"));
    let path = Path::new(file);
    if let Some(Err(error)) = path.parent().map(std::fs::create_dir_all) {
        log(
            "error",
            &format!("Could not create the directory of {file}: {error}"),
        );
        return false;
    }
    let content = format!(
        "# Desktop agents/tmux spawn many inotify instances. Default 128 is exhausted\n\
         # (journal: \"Failed to add control inotify watch ... No space left on device\")\n\
         # which stalls systemd user units and feels like input lag.\n\
         fs.inotify.max_user_instances = {instances}\n\
         fs.inotify.max_user_watches = {watches}\n\
         fs.inotify.max_queued_events = {events}\n"
    );
    if !write_file(path, &content) {
        return false;
    }
    if need_cmd("sysctl") && !run_silent("sysctl", &["-p", file]) {
        log(
            "warn",
            &format!("configure_inotify_limits: sysctl -p failed for {file}"),
        );
    }
    true
}
