# Build & Release

> Commands for the Tauri app run from `cross-platform/`. The native Swift app is built from `macos/` (see [macos/README.md](../macos/README.md)).

This document covers building Meow Git locally on macOS and Windows, and how the CI release pipeline (macOS DMG) works.

## Prerequisites (all platforms)

- [Bun](https://bun.sh) ≥ 1.0 — JS/TS package manager and script runner
- [Rust](https://www.rust-lang.org/tools/install) stable toolchain (`rustup`)
- Node-compatible frontend tooling is bundled via Bun; no separate Node install required

Install JS dependencies once:

```bash
bun install
```

## macOS

### Requirements

- macOS 13+ (Ventura or later recommended)
- Xcode Command Line Tools: `xcode-select --install`
- Rust target for the architecture you're building:
  ```bash
  rustup target add aarch64-apple-darwin   # Apple Silicon
  rustup target add x86_64-apple-darwin    # Intel
  ```

### Dev mode

```bash
bun run tauri dev
```

### Production build (DMG)

```bash
bun run tauri build -- --target aarch64-apple-darwin --bundles dmg
```

Output: `cross-platform/src-tauri/target/aarch64-apple-darwin/release/bundle/dmg/*.dmg`

### Code signing & notarization (optional)

Unsigned builds work for local testing but macOS Gatekeer will warn on distribution. To sign/notarize, set these environment variables before building (same ones used in CI):

| Variable | Purpose |
| --- | --- |
| `APPLE_CERTIFICATE` | Base64-encoded `.p12` signing certificate |
| `APPLE_CERTIFICATE_PASSWORD` | Password for the `.p12` |
| `APPLE_SIGNING_IDENTITY` | Signing identity string (e.g. `Developer ID Application: ...`) |
| `APPLE_ID` | Apple ID used for notarization |
| `APPLE_PASSWORD` | App-specific password for notarization |
| `APPLE_TEAM_ID` | Apple Developer Team ID |

## Windows

### Requirements

- Windows 10/11
- [Microsoft C++ Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/) (Desktop development with C++ workload)
- WebView2 runtime (preinstalled on most up-to-date Windows systems)
- Rust MSVC toolchain: `rustup default stable-msvc`

### Dev mode

```bash
bun run tauri dev
```

### Production build (NSIS installer)

```bash
bun run tauri build -- --bundles nsis
```

Output: `cross-platform/src-tauri/target/release/bundle/nsis/*-setup.exe`

### Code signing (optional)

| Variable | Purpose |
| --- | --- |
| `WINDOWS_CERTIFICATE` | Base64-encoded `.pfx` certificate |
| `WINDOWS_CERTIFICATE_PASSWORD` | Password for the `.pfx` |

## CI release pipeline

Release builds are fully automated by [`.github/workflows/release.yml`](../.github/workflows/release.yml).

**Trigger:** push a tag matching `release-vMAJOR.MINOR.PATCH`:

```bash
git tag release-v0.2.0
git push origin release-v0.2.0
```

The tag must be exactly `release-v<major>.<minor>.<patch>` (e.g. `release-v1.2.3`); anything else fails the version step.

**What it does:**

1. **Test job** — runs the frontend (Vitest) and Rust (`cargo test`) suites on `macos-latest`. The build jobs only start if this passes.
2. **Release job** — runs in parallel for Apple Silicon (`aarch64-apple-darwin`) and Intel (`x86_64-apple-darwin`):
   1. Validates the tag and derives the version number.
   2. Updates `cross-platform/package.json`, `cross-platform/src-tauri/tauri.conf.json`, and `cross-platform/src-tauri/Cargo.toml` to that version (in the CI checkout only; nothing is committed back).
   3. Builds the `.dmg` bundle with `tauri-action`.
   4. Attaches it to a GitHub Release named `Meow Git release-vX.Y.Z` (not a draft, not a prerelease).

**Output assets:** `Meow Git_<version>_aarch64.dmg` and `Meow Git_<version>_x64.dmg`.

**Optional signing secrets** (repo → Settings → Secrets and variables → Actions): `APPLE_CERTIFICATE`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_SIGNING_IDENTITY`, `APPLE_ID`, `APPLE_PASSWORD`, `APPLE_TEAM_ID`. Builds run fine without them, but the DMGs are unsigned: users must right-click the app → **Open** on first launch, or run `xattr -dr com.apple.quarantine "/Applications/Meow Git.app"`.

**Re-running a release:** delete the GitHub Release and the tag (`git push --delete origin release-vX.Y.Z`), then re-tag and push.

> Windows installers are not built in CI. To build one locally, see [Windows](#windows) above.

## Running tests before a release

```bash
bun run test:all   # frontend (Vitest) + Rust (cargo test)
```

## Troubleshooting

| Problem | Fix |
| --- | --- |
| `error: failed to run custom build command for openssl-sys` (Windows) | Ensure MSVC build tools + Rust MSVC toolchain are installed, not the GNU toolchain |
| Blank window in dev mode | Confirm the Vite dev server is running on `http://localhost:1420` (see `tauri.conf.json` `devUrl`) |
| DMG build fails with codesign errors | Either unset the Apple signing env vars for an unsigned local build, or verify certificate/identity values |
| `git2`/libgit2 build errors | Make sure platform C build tools are installed (Xcode CLT on macOS, MSVC Build Tools on Windows) |
