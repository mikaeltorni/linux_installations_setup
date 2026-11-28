#!/usr/bin/env python3
"""Characterization tests for the Albert installer shell functions."""

import subprocess
from pathlib import Path


ROOT_DIR = Path(__file__).resolve().parent.parent


def run_bash(script: str) -> subprocess.CompletedProcess[str]:
    """Run a Bash snippet from the project root."""
    return subprocess.run(
        ["bash", "-c", script],
        cwd=ROOT_DIR,
        text=True,
        capture_output=True,
        check=False,
    )


def albert_script(body: str) -> str:
    """Build an isolated shell harness around the current application module."""
    return "\n".join(
        [
            "set -euo pipefail",
            "TARGET_HOME=/home/test-user",
            "INSTALLER_LOG_LEVEL=debug",
            "source lib/logging.sh",
            "msg() { :; }",
            "need_cmd() { return 1; }",
            "apt_install() { :; }",
            "run_as_target() { printf 'user:%s\\n' \"$*\"; }",
            "source lib/app_installer.sh",
            body,
        ]
    )


def test_detects_noble_series():
    """Ubuntu noble should map to the matching OBS repository series."""
    proc = run_bash(
        albert_script(
            "\n".join(
                [
                    "lsb_release() {",
                    "  [ \"$1\" = \"-cs\" ] && printf 'noble\\n' || printf '24.04\\n'",
                    "}",
                    "detect_albert_obs_series",
                ]
            )
        )
    )

    assert proc.returncode == 0, proc.stderr
    assert proc.stdout.strip() == "xUbuntu_24.04"


def test_unsupported_release_skips_install():
    """An unsupported Ubuntu release should be logged and skipped."""
    proc = run_bash(
        albert_script(
            "\n".join(
                [
                    "detect_albert_obs_series() { printf '\\n'; }",
                    "install_albert",
                ]
            )
        )
    )

    assert proc.returncode == 0, proc.stderr
    assert "Could not detect Ubuntu codename" in proc.stderr


def test_failed_install_removes_repository_files(tmp_path, monkeypatch):
    """A failed package install should remove the newly configured repository.

    Parameters: tmp_path - isolated APT directory; monkeypatch - environment fixture.
    Returns: None.
    """
    print(f"tmp_path={tmp_path}, monkeypatch={monkeypatch!r}")
    (tmp_path / "sources.list.d").mkdir()
    (tmp_path / "trusted.gpg.d").mkdir()
    monkeypatch.setenv("LIS_ALBERT_APT_DIR", str(tmp_path))
    proc = run_bash(
        albert_script(
            "\n".join(
                [
                    "detect_albert_obs_series() { printf 'xUbuntu_24.04\\n'; }",
                    "curl() { printf 'key'; }",
                    "gpg() { cat >/dev/null; }",
                    "apt() { [ \"$1\" = update ]; }",
                    "install_albert",
                ]
            )
        )
    )

    assert proc.returncode == 0, proc.stderr
    assert "Failed to install albert" in proc.stderr
    assert not list((tmp_path / "sources.list.d").iterdir())
    assert not list((tmp_path / "trusted.gpg.d").iterdir())
    print(None)


def test_successful_install_leaves_autostart_to_master_selection(tmp_path, monkeypatch):
    """Verify repository setup while leaving login startup to the master menu.

    Parameters: tmp_path - isolated APT directory; monkeypatch - environment fixture.
    Returns: None.
    """
    print(f"tmp_path={tmp_path}, monkeypatch={monkeypatch!r}")
    sources = tmp_path / "sources.list.d"
    keys = tmp_path / "trusted.gpg.d"
    sources.mkdir()
    keys.mkdir()
    monkeypatch.setenv("LIS_ALBERT_APT_DIR", str(tmp_path))
    proc = run_bash(
        albert_script(
            "\n".join(
                [
                    "detect_albert_obs_series() { printf 'xUbuntu_24.04\\n'; }",
                    "curl() { printf 'mock repository key'; }",
                    "gpg() { cat; }",
                    "apt() { return 0; }",
                    "install_albert",
                ]
            )
        )
    )

    assert proc.returncode == 0, proc.stderr
    assert ".config/autostart" not in proc.stdout
    assert "albert.desktop" not in proc.stdout
    assert "xUbuntu_24.04" in (sources / "home:manuelschneid3r.list").read_text()
    assert (keys / "home_manuelschneid3r.gpg").read_text() == "mock repository key"
    print(None)


def test_enables_applications_provider_without_clobbering_albert_config():
    """Albert's Applications provider should be enabled idempotently."""
    proc = run_bash(
        albert_script(
            "\n".join(
                [
                    "tmpdir=\"$(mktemp -d)\"",
                    "trap 'rm -rf \"$tmpdir\"' EXIT",
                    "TARGET_HOME=\"$tmpdir/home\"",
                    "config=\"$TARGET_HOME/.config/albert/config\"",
                    "mkdir -p \"$(dirname \"$config\")\"",
                    "printf '%s\\n' '[General]' 'telemetry=false' '[applications]' 'enabled=false' '[custom]' 'value=kept' >\"$config\"",
                    "run_as_target() { \"$@\"; }",
                    "configure_albert_applications_plugin",
                    "grep -Fxq '[General]' \"$config\"",
                    "grep -Fxq '[applications]' \"$config\"",
                    "grep -Fxq 'enabled=true' \"$config\"",
                    "grep -Fxq '[custom]' \"$config\"",
                    "grep -Fxq 'value=kept' \"$config\"",
                    "[ \"$(grep -c '^\\[applications\\]$' \"$config\")\" -eq 1 ]",
                    "[ \"$(grep -c '^enabled=' \"$config\")\" -eq 1 ]",
                ]
            )
        )
    )

    assert proc.returncode == 0, proc.stderr
