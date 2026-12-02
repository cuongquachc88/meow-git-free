# Changelog

All notable changes to this project are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/), and this project uses tags in the form `release-vMAJOR.MINOR.PATCH` (see [docs/BUILD.md](docs/BUILD.md#ci-release-pipeline)).

## [Unreleased]

### Changed
- The app is now native macOS only (Swift/SwiftUI on libgit2). The Tauri/React/Rust app was removed.
- Release pipeline builds a universal DMG from `macos/` on `release-v*.*.*` tags

### Added
- Native macOS app: multi-account auth, create-and-push to GitHub/GitLab, quick repo switcher, redesigned welcome screen, conflict resolver, rebase, blame
- Force push button in the toolbar (confirmation required)
- Copy tag name from the sidebar and commit context menu
- Release pipeline is macOS-only: tests gate Apple Silicon + Intel DMG builds
- Open-source project documentation (README, CONTRIBUTING, docs/ architecture & build guides, MIT license)

## [0.1.0] - 2026-09-27

### Added
- Initial Tauri v2 + React scaffold
- Core Git workflows: repo open/init/clone, commit graph, branches, staging, diff, remotes, merge/rebase/reset, tags, submodules, blame
- Account management with OS-native credential storage and SSH key support
- macOS DMG + Windows NSIS release pipeline via GitHub Actions
