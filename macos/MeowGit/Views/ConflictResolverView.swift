import SwiftUI
import MeowGitCore

struct ConflictResolverView: View {
    @Environment(RepoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?
    @State private var result = ""

    private var current: ConflictFile? { store.conflicts.first { $0.path == selected } ?? store.conflicts.first }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Resolve conflicts").font(.headline)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(12)
            Divider()
            if store.conflicts.isEmpty {
                ContentUnavailableView {
                    Label("All conflicts resolved", systemImage: "checkmark.seal")
                } description: {
                    Text(store.state == "rebase" ? "Continue the rebase from the banner." : "Commit the merge from the Changes tab.")
                }.frame(maxHeight: .infinity)
            } else {
                HSplitView {
                    List(store.conflicts, selection: Binding(get: { current?.path }, set: { selected = $0; result = "" })) { f in
                        Label(f.path, systemImage: "exclamationmark.triangle").lineLimit(1).tag(f.path)
                    }
                    .frame(minWidth: 200, idealWidth: 240)

                    if let c = current {
                        VStack(spacing: 8) {
                            HStack(alignment: .top, spacing: 8) {
                                pane("Ours (current)", c.ours)
                                pane("Theirs (incoming)", c.theirs)
                            }.frame(minHeight: 160)
                            Text("Result").font(.caption.bold()).frame(maxWidth: .infinity, alignment: .leading)
                            TextEditor(text: Binding(get: { result.isEmpty ? (c.ours ?? "") : result }, set: { result = $0 }))
                                .font(.system(size: 12, design: .monospaced))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
                            HStack {
                                Button("Use Ours") { Task { await store.resolve(c, with: .ours); result = "" } }
                                Button("Use Theirs") { Task { await store.resolve(c, with: .theirs); result = "" } }
                                Button("Use Both") { Task { await store.resolve(c, with: .both); result = "" } }
                                Spacer()
                                Button("Save Result & Stage") {
                                    let text = result.isEmpty ? (c.ours ?? "") : result
                                    Task { await store.resolve(c, with: .custom(text)); result = "" }
                                }.buttonStyle(.borderedProminent)
                            }
                        }
                        .padding(12).frame(minWidth: 520)
                    }
                }
            }
        }
        .frame(width: 960, height: 620)
    }

    private func pane(_ title: String, _ text: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold())
            ScrollView([.vertical, .horizontal]) {
                Text(text ?? "(file does not exist on this side)")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(text == nil ? .secondary : .primary)
                    .fixedSize(horizontal: true, vertical: false)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(6).background(Color(nsColor: .textBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.separator))
        }
    }
}
