# Development

## Run

```bash
cd macos && xcodegen generate && open MeowGit.xcodeproj
```

## Tests

| Command | What |
| --- | --- |
| `swift test --package-path macos/Packages/MeowGitCore` | Core library tests |
| `macos/scripts/e2e.sh "<Meow Git.app>"` | Smoke e2e on a built app |
| `macos/scripts/make-dmg.sh <version>` | Universal Release build + DMG |

Run the core tests before opening a PR and before tagging a release.

## Conventions

- **Git logic** lives in `Git2.swift` (synchronous libgit2 calls) and is exposed through `GitClient` (async). Views never call libgit2 directly.
- **State** lives in `RepoStore`; views read it from the environment and call its actions.
- New Git behaviour gets a test in `MeowGitCoreTests` using a temporary repo (and a local bare repo for push/fetch). Host API calls are tested with a mocked `URLProtocol`.
- Keep models `Sendable` and `Codable` with explicit public inits.

## Adding a Git feature

1. Add the libgit2 call to `Git2.swift`.
2. Expose it on `GitClient`.
3. Add a test.
4. Add the action to `RepoStore` and wire the UI.

## Debugging

`xcodebuild … build` output and Xcode's console show app logs. libgit2 errors surface as `GitError` with the libgit2 message.
