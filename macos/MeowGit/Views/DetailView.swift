import SwiftUI
import MeowGitCore

struct DetailView: View {
    @Environment(RepoStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            Picker("", selection: $store.tab) {
                Text("History").tag(RepoStore.Tab.history)
                Text("Changes (\(store.status.count))").tag(RepoStore.Tab.changes)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 260).padding(8)
            Divider()
            switch store.tab {
            case .history: HistoryView()
            case .changes: ChangesView()
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button { Task { await store.fetch() } } label: { Label("Fetch", systemImage: "arrow.triangle.2.circlepath") }
                Button { Task { await store.pull() } } label: { Label("Pull", systemImage: "arrow.down.circle") }
                Button { Task { await store.push() } } label: { Label("Push", systemImage: "arrow.up.circle") }
                Button { Task { await store.stashSave() } } label: { Label("Stash", systemImage: "tray.and.arrow.down") }
            }
        }
    }
}

struct HistoryView: View {
    @Environment(RepoStore.self) private var store
    @State private var newTag = ""
    @State private var tagTarget: CommitInfo?

    var body: some View {
        HSplitView {
            List(store.graph, selection: Binding(
                get: { store.selectedCommitId },
                set: { id in Task { await store.select(commit: id) } })
            ) { row in
                CommitRow(row: row, laneCount: GraphLayout.laneCount(store.graph))
                    .tag(row.id)
                    .contextMenu {
                        Button("Copy SHA") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(row.commit.id, forType: .string)
                        }
                        Button("Cherry-pick") { Task { await store.cherryPick(row.commit) } }
                        Button("Revert") { Task { await store.revert(row.commit) } }
                        Button("Create tag…") { tagTarget = row.commit }
                    }
            }
            .listStyle(.plain)
            .frame(minWidth: 380)

            VStack(alignment: .leading, spacing: 0) {
                if let c = store.selectedCommit {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.summary).font(.headline)
                        Text("\(c.authorName) <\(c.authorEmail)> · \(c.authorTime.formatted())")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(c.shortId).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }.padding(10)
                    Divider()
                    DiffListView(diffs: store.diffs)
                } else {
                    ContentUnavailableView("Select a commit", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
            }
            .frame(minWidth: 380)
        }
        .alert("Create tag", isPresented: Binding(get: { tagTarget != nil }, set: { if !$0 { tagTarget = nil } })) {
            TextField("Tag name", text: $newTag)
            Button("Create") {
                if let c = tagTarget, !newTag.isEmpty { Task { await store.createTag(newTag, at: c) } }
                newTag = ""; tagTarget = nil
            }
            Button("Cancel", role: .cancel) { newTag = ""; tagTarget = nil }
        }
    }
}

private struct CommitRow: View {
    let row: GraphRow
    let laneCount: Int
    static let laneW: CGFloat = 14
    static let colors: [Color] = [.indigo, .green, .orange, .purple, .cyan, .pink, .mint, .yellow]

    var body: some View {
        HStack(spacing: 8) {
            Canvas { ctx, size in
                let midY = size.height / 2
                func x(_ lane: Int) -> CGFloat { CGFloat(lane) * Self.laneW + Self.laneW / 2 }
                func color(_ lane: Int) -> Color { Self.colors[lane % Self.colors.count] }
                for p in row.parentLanes {
                    var path = Path()
                    path.move(to: CGPoint(x: x(row.lane), y: midY))
                    path.addLine(to: CGPoint(x: x(p.lane), y: size.height))
                    ctx.stroke(path, with: .color(color(p.lane)), lineWidth: 1.5)
                }
                let dot = CGRect(x: x(row.lane) - 4, y: midY - 4, width: 8, height: 8)
                ctx.fill(Path(ellipseIn: dot), with: .color(color(row.lane)))
            }
            .frame(width: min(CGFloat(laneCount) * Self.laneW, 112), height: 26)

            Text(row.commit.summary).lineLimit(1)
            Spacer(minLength: 8)
            Text(row.commit.authorName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(row.commit.authorTime, style: .relative).font(.caption).foregroundStyle(.secondary)
            Text(row.commit.shortId).font(.caption.monospaced()).foregroundStyle(.secondary)
        }
    }
}
