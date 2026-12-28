//! Installation steps for linux_installations_setup, called by install.sh.

mod albert;
mod apt_source;
mod bluetooth;
mod etcher;
mod inotify;
mod nvidia;
mod packages;
mod smartgit;
mod system;

use std::process::ExitCode;

/// Accept an exact number of operands.
///
/// Parameters: operands - values after the command name.
/// Returns: the operands as borrowed strings, or none when the count differs.
fn exactly<const N: usize>(operands: &[String]) -> Option<[&str; N]> {
    let values: Vec<&str> = operands.iter().map(String::as_str).collect();
    values.try_into().ok()
}

/// Route one command to its installation step.
///
/// Parameters: command - command name; operands - values after it.
/// Returns: the step's success, or none for a malformed command line.
fn dispatch(command: &str, operands: &[String]) -> Option<bool> {
    eprintln!("command={command} operands={operands:?}");
    let result = match command {
        "configure-inotify" => exactly(operands).map(inotify::configure),
        "configure-bluetooth" => exactly(operands).map(bluetooth::configure),
        "install-nvidia" => exactly(operands).map(nvidia::install),
        "install-chrome" => exactly(operands).map(packages::install_chrome),
        "install-gh" => exactly(operands).map(packages::install_gh),
        "install-nodejs" => exactly(operands).map(packages::install_nodejs),
        "install-albert" => exactly(operands).map(albert::install),
        "enable-albert-applications" => exactly(operands).map(albert::enable_applications),
        "install-etcher" => exactly(operands).map(etcher::install),
        "install-smartgit" => exactly(operands).map(smartgit::install),
        _ => None,
    };
    eprintln!("{result:?}");
    result
}

/// Run the requested step and report its status.
///
/// Parameters: none; reads the process arguments.
/// Returns: zero on success, one when the step fails, two for a usage error.
fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args().skip(1).collect();
    eprintln!("parameters={}", arguments.join(" "));
    let result = arguments
        .split_first()
        .and_then(|(command, operands)| dispatch(command, operands));
    let status = match result {
        Some(true) => 0,
        Some(false) => 1,
        None => {
            eprintln!("lis-tools: unknown command or wrong number of operands");
            2
        }
    };
    eprintln!("{status}");
    ExitCode::from(status)
}
