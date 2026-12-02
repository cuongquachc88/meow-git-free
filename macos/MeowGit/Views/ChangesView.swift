import SwiftUI
import MeowGitCore

struct ChangesView: View {
    @Environment(RepoStore.self) private var store
    @State private var discarding: FileStatus?

    var body: some View {
        @Bindable var store = store
        HSplitView {
            VStack(spacing: 0) {
                if store.status.isEmpty {
                    ContentUnavailableView("Working tree clean", systemImage: "checkmark.circle")
                } else {
                    List(selection: Binding(
                        get: { store.selectedFile?.path },
                        set: { path in Task { await store.select(file: store.status.first { $0.path == path }) } })
                    ) {
                        if !store.conflicts.isEmpty {
                            Section("Conflicts (\(store.conflicts.count))") {
                                Button { store.sheet = .conflicts } label: { Label("Resolve conflicts…", systemImage: "exclamationmark.triangle") }
                            }
                        }
                        Section("Staged (\(store.stagedFiles.count))") {
                            ForEach(store.stagedFiles) { f in
                                FileRow(file: f, kind: f.staged, actionIcon: "minus.circle", help: "Unstage") { await store.unstage(f) }
                                    .tag(f.path)
                            }
                        }
                        Section("Unstaged (\(store.unstagedFiles.count))") {
                            ForEach(store.unstagedFiles) { f in
                                FileRow(file: f, kind: f.unstaged, actionIcon: "plus.circle", help: "Stage") { await store.stage(f) }
                                    .tag(f.path)
                                    .contextMenu {
                                        Button("Discard changes…", role: .destructive) { discarding = f }
                                            .disabled(f.unstaged == .untracked || f.unstaged == .conflicted)
                                    }
                            }
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    TextEditor(text: $store.commitMessage)
                        .font(.body.monospaced())
                        .frame(height: 84)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
                    HStack {
                        Button("Stage All") { Task { await store.stageAll() } }.disabled(store.unstagedFiles.isEmpty)
                        Toggle("Amend", isOn: $store.amend).toggleStyle(.checkbox).disabled(store.state != "clean")
                        Spacer()
                        Button(store.amend ? "Amend Commit" : "Commit") { Task { await store.commit() } }
                            .keyboardShortcut(.return, modifiers: .command)
                            .buttonStyle(.borderedProminent)
                            .disabled(!canCommit)
                    }
                }.padding(10)
            }
            .frame(minWidth: 320, idealWidth: 360, maxHeight: .infinity)

            Group {
                if store.selectedFile != nil { DiffListView(diffs: store.diffs) }
                else { ContentUnavailableView("Select a file", systemImage: "doc.text.magnifyingglass") }
            }
            .frame(minWidth: 400, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog("Discard changes to \(discarding?.path ?? "")?", isPresented: Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } })) {
            Button("Discard", role: .destructive) { if let f = discarding { Task { await store.discard(f) } } }
        } message: { Text("This cannot be undone.") }
    }

    private var canCommit: Bool {
        let hasMessage = !store.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let noConflicts = store.conflicts.isEmpty
        return hasMessage && noConflicts && (store.amend || !store.stagedFiles.isEmpty || store.state == "merge")
            && store.state != "rebase"
    }
}

private struct FileRow: View {
    let file: FileStatus
    let kind: ChangeKind?
    let actionIcon: String
    let help: String
    let action: () async -> Void

    var body: some View {
        HStack {
            Text(badge).font(.caption.monospaced().bold()).foregroundStyle(color).frame(width: 14)
            Text(file.path).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button { Task { await action() } } label: { Image(systemName: actionIcon) }
                .buttonStyle(.borderless).help(help)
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
