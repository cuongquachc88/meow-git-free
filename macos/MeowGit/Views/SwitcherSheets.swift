import SwiftUI
import MeowGitCore

/// ⌘P: filter the recent repositories and jump to one (↩ opens the first match).
struct RepoSwitcherSheet: View {
    @Environment(RepoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var matches: [String] {
        query.isEmpty ? store.recents : store.recents.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Switch to repository…", text: $query)
                .textFieldStyle(.roundedBorder).font(.title3).controlSize(.large).padding(14)
                .onSubmit { if let p = matches.first { go(p) } }
            Divider()
            if matches.isEmpty {
                ContentUnavailableView("No matching repositories", systemImage: "folder")
            } else {
                List(Array(matches.enumerated()), id: \.element) { i, path in
                    Button { go(path) } label: {
                        HStack {
                            Image(systemName: "folder").font(.title2)
                            VStack(alignment: .leading) {
                                Text(URL(fileURLWithPath: path).lastPathComponent).font(.title3)
                                Text(path).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if i < 9 { Text("⌘\(i + 1)").font(.caption).foregroundStyle(.tertiary) }
                        }
                    }
                    .buttonStyle(.plain).padding(.vertical, 6)
                    .keyboardShortcut(i < 9 ? KeyEquivalent(Character("\(i + 1)")) : "0", modifiers: i < 9 ? .command : [.command, .option, .control])
                }
            }
        }
        .frame(width: 720, height: 540)
        .onExitCommand { dismiss() }
    }

    private func go(_ path: String) {
        dismiss()
        Task { await store.open(path: path) }
    }
}

struct ShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let groups: [(String, [(String, String)])] = [
        ("Repository", [("Open repository", "⌘O"), ("Clone repository", "⇧⌘O"), ("Quick switch repository", "⌘P"),
                        ("Refresh", "⌘R"), ("Fetch", "⇧⌘F")]),
        ("History", [("Expand / collapse diff", "⇧⌘E")]),
        ("Help", [("Keyboard shortcuts", "⌘/"), ("Settings", "⌘,")]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Keyboard shortcuts").font(.title2.bold())
            ForEach(groups, id: \.0) { title, items in
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    ForEach(items, id: \.0) { name, keys in
                        HStack { Text(name); Spacer(); Text(keys).font(.body.monospaced()).foregroundStyle(.secondary) }
                    }
                }
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(20).frame(width: 420)
    }
}
