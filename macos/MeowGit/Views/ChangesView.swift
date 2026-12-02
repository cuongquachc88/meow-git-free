import SwiftUI
import MeowGitCore

struct ChangesView: View {
    @Environment(RepoStore.self) private var store

    var body: some View {
        @Bindable var store = store
        HSplitView {
            VStack(spacing: 0) {
                List(selection: Binding(
                    get: { store.selectedFile?.path },
                    set: { path in Task { await store.select(file: store.status.first { $0.path == path }) } })
                ) {
                    Section("Staged (\(store.stagedFiles.count))") {
                        ForEach(store.stagedFiles) { f in
                            FileRow(file: f, kind: f.staged, actionIcon: "minus.circle") { await store.unstage(f) }
                                .tag(f.path)
                        }
                    }
                    Section("Unstaged (\(store.unstagedFiles.count))") {
                        ForEach(store.unstagedFiles) { f in
                            FileRow(file: f, kind: f.unstaged, actionIcon: "plus.circle") { await store.stage(f) }
                                .tag(f.path)
                                .contextMenu {
                                    Button("Discard changes", role: .destructive) { Task { await store.discard(f) } }
                                        .disabled(f.unstaged == .untracked)
                                }
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    TextEditor(text: $store.commitMessage)
                        .font(.body.monospaced())
                        .frame(height: 80)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
                    HStack {
                        Button("Stage All") { Task { await store.stageAll() } }
                            .disabled(store.unstagedFiles.isEmpty)
                        Spacer()
                        Button("Commit") { Task { await store.commit() } }
                            .keyboardShortcut(.return, modifiers: .command)
                            .buttonStyle(.borderedProminent)
                            .disabled(store.stagedFiles.isEmpty || store.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }.padding(10)
            }
            .frame(minWidth: 300, idealWidth: 340)

            Group {
                if store.selectedFile != nil { DiffListView(diffs: store.diffs) }
                else { ContentUnavailableView("Select a file", systemImage: "doc.text.magnifyingglass") }
            }
            .frame(minWidth: 400)
        }
    }
}

private struct FileRow: View {
    let file: FileStatus
    let kind: ChangeKind?
    let actionIcon: String
    let action: () async -> Void

    var body: some View {
        HStack {
            Text(badge).font(.caption.monospaced().bold()).foregroundStyle(color).frame(width: 14)
            Text(file.path).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button { Task { await action() } } label: { Image(systemName: actionIcon) }
                .buttonStyle(.borderless)
        }
    }

    private var badge: String {
        switch kind {
        case .added: "A"; case .modified: "M"; case .deleted: "D"; case .renamed: "R"
        case .copied: "C"; case .untracked: "U"; case .conflicted: "!"; case .typeChanged: "T"; case nil: ""
        }
    }
    private var color: Color {
        switch kind {
        case .added, .untracked: .green; case .deleted, .conflicted: .red
        case .modified, .typeChanged: .orange; default: .blue
        }
    }
}
