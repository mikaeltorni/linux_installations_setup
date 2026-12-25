//! Messages, privilege checks and external commands shared by every step.

use std::env;
use std::ffi::OsStr;
use std::fs::OpenOptions;
use std::io::Write;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::Once;

/// Print a user-facing status line.
///
/// Parameters: text - message.
/// Returns: None.
pub fn msg(text: &str) {
    println!("\n==> {text}");
}

/// Rank a log level.
///
/// Parameters: level - level name in any case.
/// Returns: a larger number for a more severe level; unknown names rank as info.
fn severity(level: &str) -> u8 {
    match level.to_ascii_lowercase().as_str() {
        "debug" => 10,
        "warn" | "warning" => 30,
        "error" => 40,
        _ => 20,
    }
}

/// Write a level-filtered record to stderr in the installer's log format.
///
/// Parameters: level - debug, info, warn or error; message - record text.
/// Returns: None.
pub fn log(level: &str, message: &str) {
    let threshold = env::var("LIS_INSTALLER_LOG_LEVEL").unwrap_or_default();
    if severity(level) < severity(&threshold) {
        return;
    }
    let time = capture("date", &["+%Y-%m-%d %H:%M:%S"])
        .filter(|text| !text.is_empty())
        .unwrap_or_else(|| "unknown-time".into());
    let level = level.to_ascii_uppercase();
    if env::var("LIS_INSTALLER_PRODUCTION").as_deref() == Ok("1") {
        let message = message.replace('\\', "\\\\").replace('"', "\\\"");
        eprintln!(r#"{{"timestamp":"{time}","level":"{level}","message":"{message}"}}"#);
    } else {
        eprintln!("[{time}] [{level}] {message}");
    }
}

/// Test whether a command is on PATH.
///
/// Parameters: name - command name.
/// Returns: true when an executable file with that name exists.
pub fn need_cmd(name: &str) -> bool {
    env::split_paths(&env::var_os("PATH").unwrap_or_default()).any(|directory| {
        directory
            .join(name)
            .metadata()
            .is_ok_and(|file| file.is_file() && file.permissions().mode() & 0o111 != 0)
    })
}

/// Run a command that shares this process's output.
///
/// Parameters: program - command name; arguments - its arguments.
/// Returns: true when it ran and exited with zero.
pub fn run<S: AsRef<OsStr>>(program: &str, arguments: &[S]) -> bool {
    Command::new(program)
        .args(arguments)
        .status()
        .is_ok_and(|status| status.success())
}

/// Run a command and discard its standard output.
///
/// Parameters: program - command name; arguments - its arguments.
/// Returns: true when it ran and exited with zero.
pub fn run_silent<S: AsRef<OsStr>>(program: &str, arguments: &[S]) -> bool {
    Command::new(program)
        .args(arguments)
        .stdout(Stdio::null())
        .status()
        .is_ok_and(|status| status.success())
}

/// Run a command and discard all of its output.
///
/// Parameters: program - command name; arguments - its arguments.
/// Returns: true when it ran and exited with zero.
pub fn run_quiet<S: AsRef<OsStr>>(program: &str, arguments: &[S]) -> bool {
    Command::new(program)
        .args(arguments)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|status| status.success())
}

/// Read a command's standard output and hide its errors.
///
/// Parameters: program - command name; arguments - its arguments.
/// Returns: output without trailing newlines, or none when the command fails.
pub fn capture<S: AsRef<OsStr>>(program: &str, arguments: &[S]) -> Option<String> {
    let output = Command::new(program)
        .args(arguments)
        .stderr(Stdio::null())
        .output()
        .ok()?;
    output.status.success().then(|| {
        String::from_utf8_lossy(&output.stdout)
            .trim_end_matches('\n')
            .to_owned()
    })
}

/// Test whether the step runs with root privileges.
///
/// Parameters: none.
/// Returns: true for effective user zero.
pub fn is_root() -> bool {
    capture("id", &["-u"]).as_deref() == Some("0")
}

/// Send one record to the calling installer.
///
/// Parameters: kind - record name; value - single-line content.
/// Returns: None; a missing or unwritable report file is logged.
fn report(kind: &str, value: &str) {
    let written = env::var_os("LIS_NATIVE_REPORT").is_some_and(|path| {
        OpenOptions::new()
            .append(true)
            .open(path)
            .and_then(|mut file| writeln!(file, "{kind}\t{value}"))
            .is_ok()
    });
    if !written {
        log(
            "warn",
            &format!("Not reported to the installer: {kind} {value}"),
        );
    }
}

/// Defer a root-only step to the installer's final list.
///
/// Parameters: step - description or command for the user.
/// Returns: None.
pub fn note_sudo_required(step: &str) {
    report("sudo", step);
}

/// Read a setting from the environment.
///
/// Parameters: name - variable name.
/// Returns: its value, or none when it is unset or empty.
pub fn env_value(name: &str) -> Option<String> {
    env::var(name).ok().filter(|value| !value.is_empty())
}

/// Quote a word for a command the user can paste into a shell.
///
/// Parameters: word - raw argument.
/// Returns: the word, single-quoted only when it needs it.
pub fn shell_quote(word: &str) -> String {
    let plain = |c: char| c.is_ascii_alphanumeric() || "/._-+:,@%=".contains(c);
    if !word.is_empty() && word.chars().all(plain) {
        word.to_owned()
    } else {
        format!("'{}'", word.replace('\'', r"'\''"))
    }
}

/// Refresh the APT cache unless this installer run already did.
///
/// Parameters: none.
/// Returns: None; a failed refresh is logged and does not stop the install.
fn apt_update_once() {
    static UPDATED: Once = Once::new();
    UPDATED.call_once(|| {
        if env_value("APT_UPDATED").is_some_and(|value| value != "0") {
            return;
        }
        msg("Updating apt cache (ignoring transient repo errors)");
        if !run("apt", &["update", "-y"]) {
            log(
                "warn",
                "apt update returned non-zero, but continuing anyway.",
            );
            println!("WARNING: apt update returned non-zero, but continuing anyway.");
        }
        report("apt-updated", "");
    });
}

/// Install APT packages without prompts.
///
/// Parameters: packages - package names.
/// Returns: true when APT succeeds.
pub fn apt_install(packages: &[&str]) -> bool {
    apt_update_once();
    log("debug", &format!("apt install: {}", packages.join(" ")));
    Command::new("apt")
        .args(["install", "-y"])
        .args(packages)
        .env("DEBIAN_FRONTEND", "noninteractive")
        .status()
        .is_ok_and(|status| status.success())
}

/// Write a file and log a failure.
///
/// Parameters: path - destination; content - complete file text.
/// Returns: true when the file was written.
pub fn write_file(path: &Path, content: &str) -> bool {
    match std::fs::write(path, content) {
        Ok(()) => true,
        Err(error) => {
            log(
                "error",
                &format!("Could not write {}: {error}", path.display()),
            );
            false
        }
    }
}

/// A private directory that is deleted when it goes out of scope.
pub struct TempDir(PathBuf);

impl TempDir {
    /// Create an unpredictable directory only this user can open.
    ///
    /// Parameters: none.
    /// Returns: the directory, or none after logging the failure.
    pub fn create() -> Option<Self> {
        let path = capture("mktemp", &["-d"]).filter(|path| !path.is_empty());
        if path.is_none() {
            log("error", "Could not create a temporary directory.");
        }
        path.map(|path| Self(path.into()))
    }

    /// Give access to the directory's path.
    ///
    /// Parameters: self - directory.
    /// Returns: its path.
    pub fn path(&self) -> &Path {
        &self.0
    }
}

impl Drop for TempDir {
    /// Delete the directory and its content.
    ///
    /// Parameters: self - directory.
    /// Returns: None.
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}
