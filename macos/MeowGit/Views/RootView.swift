import SwiftUI
import MeowGitCore

struct RootView: View {
    @Environment(RepoStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Group {
            if store.client == nil {
                WelcomeView()
            } else {
                NavigationSplitView {
                    SidebarView()
                        .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 380)
                } detail: {
                    DetailView()
                }
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Menu {
                            ForEach(Array(store.recents.enumerated()), id: \.element) { i, path in
                                Button((path == store.info?.path ? "✓ " : "") + URL(fileURLWithPath: path).lastPathComponent) {
                                    Task { await store.open(path: path) }
                                }
                            }
                            Divider()
                            Button("Quick Switch…") { store.sheet = .switcher }
                            Button("Open Repository…") { store.showOpenPanel = true }
                            Divider()
                            SettingsLink { Text("GitHub / GitLab Tokens & SSH Keys…") }
                        } label: { Label(store.info?.name ?? "Repositories", systemImage: "folder") }
                        .help("Switch repository (⌘P)")
                    }
                    ToolbarItem {
                        Button { store.sheet = .shortcuts } label: { Label("Shortcuts", systemImage: "keyboard") }
                            .help("Keyboard shortcuts (⌘/)")
                    }
                }
            }
        }
        .task {
            // `Meow Git --open /path/to/repo` (also used for screenshots/tests)
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--open"), args.indices.contains(i + 1), store.client == nil {
                await store.open(path: args[i + 1])
                if let t = args.firstIndex(of: "--tab"), args.indices.contains(t + 1) {
                    store.tab = ["changes": .changes, "files": .files][args[t + 1]] ?? .history
                }
                if args.contains("--select-file"), let f = store.status.first { await store.select(file: f) }
                if args.contains("--select-first"), let first = store.commits.first {
                    await store.select(commit: first.id)
                    if store.tab == .files { await store.select(treePath: "README.md") }
                }
            }
        }
        .fileImporter(isPresented: $store.showOpenPanel, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { Task { await store.open(path: url.path) } }
        }
        .sheet(item: $store.sheet) { sheet in
            switch sheet {
            case .clone: CloneSheet()
            case .config: ConfigSheet()
            case .remotes: RemotesSheet()
            case .submodules: SubmodulesSheet()
            case .conflicts: ConflictResolverView()
            case .switcher: RepoSwitcherSheet()
            case .shortcuts: ShortcutsSheet()
            case .publish: PublishSheet()
            }
        }
        .alert("Git error", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .overlay(alignment: .top) {
            if let toast = store.toast {
                Label(toast.message, systemImage: "checkmark.circle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(.green.opacity(0.5)))
                    .shadow(radius: 8, y: 2)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { store.toast = nil }
            }
        }
        .animation(.spring(duration: 0.3), value: store.toast)
        .overlay(alignment: .bottom) {
            if store.isBusy {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Working…").font(.caption) }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(12)
            }
        }
    }
}
