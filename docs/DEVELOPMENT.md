# Development, Packaging & Testing

This document covers building TailRemote from source, signing/notarizing macOS releases, and running end-to-end tests.

---

## Build from Source

### macOS
Requires Xcode Command Line Tools (Swift 5.10+) on macOS 13.0+ for Apple Silicon or macOS 15.0+ for Intel. Building creates an app bundle in `macos/.build/` and two deliverables in `macos/dist/`; it does not install anything.

```sh
ARCH=x86_64 ./macos/build.sh --release
```

For Apple Silicon, omit the `ARCH` setting. The outputs are:

```text
macos/dist/TailRemote-<version>-<arch>.pkg
macos/dist/TailRemote-uninstall.command
```

For Intel, `<arch>` is `x86_64`. The package installs `TailRemote.app` into `/Applications` only when you explicitly open it in Installer.app. This local-test package is unsigned; macOS may warn when opening it. `./macos/install.sh` is a separate, explicit convenience command that builds and directly installs the app to `/Applications`; do not run it when you only want the two build artifacts.

To uninstall, quit TailRemote in every account, then run `bash macos/dist/TailRemote-uninstall.command`. It lists app-owned files and their Trash destinations for every local account, then asks you to type `yes` (case-insensitive) before proceeding. Those files, including installer receipt files, are moved to each account's Trash, which you can empty later. The app bundle is verified in Trash before its `/Applications` copy is removed, and the script fails rather than claiming success if it remains. The uninstaller also unregisters TailRemote services and resets its macOS permission grants. The transient system socket directory is removed because it cannot be placed in Trash. Files copied or downloaded through TailRemote, source files, downloaded installers, and macOS unified logs are intentionally not removed. Official signed and notarized release downloads continue to use the existing release artifacts.

Settings are persisted in `~/Library/Application Support/TailRemote/settings.json`.

### Windows
Requires CMake 3.24+ and Visual Studio 2022 Build Tools. See [windows/README.md](../windows/README.md) for full Windows setup and build instructions:

```powershell
.\windows\build.ps1 -Architecture x64
```

### Omarchy / Arch Linux
Requires CMake, Ninja, GCC, `wayland`, `wayland-protocols`, `libpipewire`, `wl-clipboard`, and `curl`:

```sh
./tailrtc/scripts/build_mbedtls_min.sh
cmake -S linux -B linux/build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build linux/build
ctest --test-dir linux/build --output-on-failure
```

### Slim WebRTC Source Build (macOS Benchmark / Receiver Harness Only)
Production macOS, Windows, and Linux builds use the in-tree C `tailrtc/` engine. If you want to run the macOS head-to-head `MediaTransport` benchmark against libwebrtc M158 as a reference receiver:

```sh
# macOS: build slim WebRTC.xcframework for the reference receiver / benchmark harness
./scripts/webrtc/build-macos.sh
TAILREMOTE_WEBRTC_LOCAL_PATH=/path/to/WebRTC.xcframework swift test --package-path macos
```

---

## Packaging & Notarization (macOS Release)

To build a signed `.dmg` and `.zip` for distribution (requires a `Developer ID Application` certificate):

```sh
# One-time setup for Apple notarization credentials
xcrun notarytool store-credentials tailremote \
  --apple-id <your-apple-id> \
  --team-id <YOUR_TEAM_ID> \
  --password <app-specific-password>

# Build, sign with hardened runtime, notarize, and staple
NOTARY_PROFILE=tailremote ./macos/release.sh
```

Output artifacts are written to `macos/dist/`.

---

## End-to-End Tests

With a virtual display active on macOS, run the visual input fixture on the host:

```sh
swift tests/e2e/input-fixture.swift
```

On the viewer machine (Chrome + Node.js 22+):

```sh
HEADED=1 node tests/e2e/viewer.mjs "$HOST_URL/display/virtual" --fixture
```
