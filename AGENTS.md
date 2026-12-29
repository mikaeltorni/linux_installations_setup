# Linux Installations Setup

## Installer performance

- Keep base packages, drivers and applications here. Leave repository
  orchestration to the hub. Preserve the root requirement for system setup.
- For targeted installs, use each component’s detection command before reusing
  prerequisites. Set up and verify missing, stale or uncertain prerequisites.
  Honor explicit updates and reinstalls. Skip unrelated package installers.
- Build compatible Rust targets such as `lis-tools` together with one locked
  Cargo invocation per workspace and profile. Let Cargo schedule jobs and
  reuse its cache. Send progress and lock waits to stderr so machine-readable
  stdout stays clean. Measure link-time optimization costs before changing
  release settings.
- Verify clean and repeat installs in isolation. Check shared build directories
  and final artifacts during concurrent runs. Exercise detection and build
  failures to ensure stale artifacts cannot indicate success.
