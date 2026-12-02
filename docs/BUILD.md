# Build & Release

## Prerequisites

- macOS 14+, Xcode 16+ (Swift 6 toolchain, Swift 5 language mode)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

## Develop

```bash
cd macos
xcodegen generate
open MeowGit.xcodeproj      # ⌘R
```

Run from the command line against a repo: `"Meow Git" --open /path/to/repo [--tab changes|files] [--select-first]`.

## Test

```bash
swift test --package-path macos/Packages/MeowGitCore
# smoke e2e against a built app:
macos/scripts/e2e.sh "/Applications/Meow Git.app"
```

## Build a DMG locally

```bash
macos/scripts/make-dmg.sh 0.2.0            # → macos/dist/Meow-Git-0.2.0.dmg (universal arm64 + x86_64)
```

The script generates the project, builds Release with `ARCHS="arm64 x86_64"`, signs (ad-hoc unless `APPLE_SIGNING_IDENTITY` is set), creates the DMG with an Applications shortcut, optionally notarizes, and writes a `.sha256`.

## CI release pipeline

Trigger: push a tag named `release-vMAJOR.MINOR.PATCH`.

```bash
git tag release-v0.2.0
git push origin release-v0.2.0
```

1. **Test** — `swift test` for `MeowGitCore` on `macos-15`.
2. **DMG** — takes the version from the tag, optionally imports the signing certificate, runs `make-dmg.sh`.
3. **Release** — publishes `Meow-Git-<version>.dmg` and its `.sha256` to a GitHub Release.

Signing is optional; without secrets the DMG is ad-hoc signed and users must right-click → Open the first time. To sign and notarize, add repository secrets: `APPLE_CERTIFICATE` (base64 `.p12`), `APPLE_CERTIFICATE_PASSWORD`, `APPLE_SIGNING_IDENTITY`, `APPLE_ID`, `APPLE_PASSWORD` (app-specific), `APPLE_TEAM_ID`.

## Troubleshooting

| Problem | Fix |
| --- | --- |
| `MeowGit.xcodeproj` missing | Run `xcodegen generate` in `macos/` |
| Package resolution fails | Check network access to `github.com/ibrahimcetin/libgit2` (pinned 1.9.2) |
| "App is damaged" / blocked on launch | `xattr -dr com.apple.quarantine "/Applications/Meow Git.app"` |
