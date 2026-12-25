"""Shared Bash runner for the Python installer tests."""

import subprocess
from pathlib import Path


ROOT_DIR = Path(__file__).resolve().parent.parent


def run_bash(script: str) -> subprocess.CompletedProcess[str]:
    """Run a sandboxed Bash snippet from the project root.

    Parameters: script - Bash source to execute.
    Returns: The completed process with captured text output.
    """
    return subprocess.run(
        ["bash", "-c", f"source tests/sandbox.sh\n{script}"],
        cwd=ROOT_DIR,
        text=True,
        capture_output=True,
        check=False,
    )
