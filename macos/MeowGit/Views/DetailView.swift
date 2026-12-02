import SwiftUI
import MeowGitCore

struct DetailView: View {
    @Environment(RepoStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            StateBanner()
            Picker("", selection: $store.tab) {
                Text("History").tag(RepoStore.Tab.history)
                Text("Changes\(store.status.isEmpty ? "" : " (\(store.status.count))")").tag(RepoStore.Tab.changes)
                Text("Files").tag(RepoStore.Tab.files)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 320).padding(.vertical, 8)
            Divider()
            Group {
                switch store.tab {
                case .history: HistoryView()
                case .changes: ChangesView()
                case .files: FilesView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle(store.info?.name ?? "Meow Git")
        .navigationSubtitle(store.info?.headBranch ?? "detached HEAD")
        .toolbar {
            ToolbarItem {
                Button { store.showDetailPane.toggle() } label: {
                    Label(store.showDetailPane ? "Hide Details" : "Show Details", systemImage: "sidebar.right")
                }
                .help(store.showDetailPane ? "Hide the commit/diff pane (⌥⌘D)" : "Show the commit/diff pane (⌥⌘D)")
                .keyboardShortcut("d", modifiers: [.command, .option])
                .disabled(store.tab != .history)
            }
            ToolbarItemGroup {
                Button { Task { await store.fetch() } } label: { Label("Fetch", systemImage: "arrow.triangle.2.circlepath") }
                    .help("Fetch all remotes")
                Button { Task { await store.pull() } } label: { Label("Pull", systemImage: "arrow.down.circle") }
                    .help("Pull current branch")
                Button { Task { await store.push() } } label: { Label("Push", systemImage: "arrow.up.circle") }
                    .help("Push current branch to origin")
                Menu {
                    ForEach(store.accounts) { a in
                        Button((store.activeAccount?.id == a.id ? "✓ " : "") + a.label + (AccountStore.shared.hasToken(a) ? "" : "  (no token)")) {
                            store.chooseAccount(a)
                        }
                    }
                    if store.activeAccount != nil { Divider(); Button("Use host default") { store.chooseAccount(nil) } }
                    Divider()
                    SettingsLink { Text("Manage Accounts…") }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.missingToken ? "key.slash" : "person.crop.circle")
                            .foregroundStyle(store.missingToken ? .orange : .primary)
                        Text(store.activeAccount?.username ?? "Account")
                    }
                }
                .help(store.missingToken
                      ? "No token for \(store.remoteHost ?? "this host") — HTTPS push/pull will fail. Add one in Accounts."
                      : "Account used for HTTPS operations on this repo")
                Button { Task { await store.stashSave() } } label: { Label("Stash", systemImage: "tray.and.arrow.down") }
                    .help("Stash local changes")
                Menu {
                    Button("Remotes…") { store.sheet = .remotes }
                    Button("Submodules…") { store.sheet = .submodules }
                    Button("Git Config…") { store.sheet = .config }
                    Divider()
                    Button("Force push (overwrite remote)", role: .destructive) { Task { await store.push(force: true) } }
                    Divider()
                    Button("Close Repository") { store.close() }
                } label: { Label("More", systemImage: "ellipsis.circle") }
            }
        }
    }
}

/// Shown while a merge / rebase / cherry-pick / revert is in progress.
private struct StateBanner: View {
    @Environment(RepoStore.self) private var store

    var body: some View {
        if store.state != "clean" {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message).font(.callout)
                Spacer()
                if !store.conflicts.isEmpty { Button("Resolve conflicts…") { store.sheet = .conflicts } }
                if store.state == "rebase" {
                    Button("Continue") { Task { await store.continueRebase() } }.disabled(!store.conflicts.isEmpty)
                } else {
                    Button("Go to commit") { store.tab = .changes }.disabled(!store.conflicts.isEmpty)
                }
                Button("Abort", role: .destructive) { Task { await store.abortOperation() } }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.orange.opacity(0.15))
        }
    }

    private var message: String {
        let n = store.conflicts.count
        let base = "\(store.state.capitalized) in progress"
        return n > 0 ? "\(base) — \(n) conflicted file\(n == 1 ? "" : "s")." : "\(base) — all conflicts resolved."
    }
}
