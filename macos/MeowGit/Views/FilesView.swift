import SwiftUI
import MeowGitCore

/// Browse the tree at HEAD; show a file's content or its blame.
struct FilesView: View {
    @Environment(RepoStore.self) private var store
    @State private var expanded: Set<String> = []
    @State private var filter = ""

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                TextField("Filter files", text: $filter).textFieldStyle(.roundedBorder).padding(8)
                List(selection: Binding(get: { store.selectedTreePath }, set: { p in Task { await store.select(treePath: p) } })) {
                    ForEach(visibleEntries) { e in
                        HStack(spacing: 4) {
                            Image(systemName: e.isDirectory ? (expanded.contains(e.path) ? "chevron.down" : "chevron.right") : "doc")
                                .font(.caption).frame(width: 12).foregroundStyle(.secondary)
                            Text(e.path.split(separator: "/").last.map(String.init) ?? e.path).lineLimit(1)
                        }
                        .padding(.leading, CGFloat(e.path.filter { $0 == "/" }.count) * 14)
                        .tag(e.path)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if e.isDirectory { if expanded.contains(e.path) { expanded.remove(e.path) } else { expanded.insert(e.path) } }
                            else { Task { await store.select(treePath: e.path) } }
                        }
                    }
                }
            }
            .frame(minWidth: 260, idealWidth: 300, maxHeight: .infinity)

            VStack(spacing: 0) {
                if let path = store.selectedTreePath, store.blob != nil {
                    HStack {
                        Text(path).font(.callout.bold()).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Toggle("Blame", isOn: Binding(get: { store.showBlame }, set: { v in Task { await store.toggleBlame(v) } }))
                            .toggleStyle(.switch).controlSize(.small)
                    }.padding(8)
                    Divider()
                    content
                } else {
                    ContentUnavailableView("Select a file", systemImage: "doc.text")
                }
            }
            .frame(minWidth: 400, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        switch store.blob {
        case .binary(let size): Text("Binary file (\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)))").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .text(let text):
            ScrollView([.vertical, .horizontal]) {
                if store.showBlame && !store.blame.isEmpty {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(store.blame) { l in
                            HStack(spacing: 8) {
                                Text(l.shortId).foregroundStyle(.secondary).frame(width: 68, alignment: .leading)
                                Text(l.author).lineLimit(1).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
                                Text("\(l.lineNo)").foregroundStyle(.tertiary).frame(width: 36, alignment: .trailing)
                                Text(l.content.isEmpty ? " " : l.content).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 12, design: .monospaced))
                            .help("\(l.summary) — \(l.time.formatted())")
                        }
                    }.padding(.horizontal, 8)
                } else {
                    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                            HStack(spacing: 8) {
                                Text("\(i + 1)").foregroundStyle(.tertiary).frame(width: 40, alignment: .trailing)
                                Text(line.isEmpty ? " " : String(line)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                    .textSelection(.enabled)
                                Spacer(minLength: 0)
                            }.font(.system(size: 12, design: .monospaced))
                        }
                    }.padding(.horizontal, 8)
                }
            }
        case nil: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var visibleEntries: [TreeEntry] {
        if !filter.isEmpty { return store.tree.filter { !$0.isDirectory && $0.path.localizedCaseInsensitiveContains(filter) } }
        return store.tree.filter { e in
            let parts = e.path.split(separator: "/")
            guard parts.count > 1 else { return true }
            var prefix = ""
            for part in parts.dropLast() {
                prefix += (prefix.isEmpty ? "" : "/") + part
                if !expanded.contains(prefix) { return false }
            }
            return true
        }
    }
}
