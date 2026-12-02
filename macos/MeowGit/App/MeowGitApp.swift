import SwiftUI

@main
struct MeowGitApp: App {
    @State private var store = RepoStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Repository…") { store.showOpenPanel = true }
                    .keyboardShortcut("o")
                Button("Clone Repository…") { store.sheet = .clone }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Quick Switch Repository…") { store.sheet = .switcher }
                    .keyboardShortcut("p")
                Menu("Open Recent") {
                    ForEach(store.recents, id: \.self) { path in
                        Button(path) { Task { await store.open(path: path) } }
                    }
                }
            }
            CommandMenu("Repository") {
                Button("Refresh") { Task { await store.refresh() } }
                    .keyboardShortcut("r")
                    .disabled(store.client == nil)
                Button("Force Push with Lease…") { store.pendingForcePush = .withLease }
                    .disabled(store.client == nil)
                Button("Fetch") { Task { await store.fetch() } }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                    .disabled(store.client == nil)
            }
            CommandGroup(replacing: .help) {
                Button("Keyboard Shortcuts") { store.sheet = .shortcuts }
                    .keyboardShortcut("/")
            }
        }

        Settings { SettingsView().environment(store) }
    }
}
