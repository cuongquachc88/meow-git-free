import SwiftUI
import MeowGitCore

struct HistoryView: View {
    @Environment(RepoStore.self) private var store
    @State private var tagTarget: CommitInfo?
    @State private var tagName = ""
    @State private var branchTarget: CommitInfo?
    @State private var branchName = ""
    @State private var hardReset: CommitInfo?
    @State private var diffExpanded = false
    @State private var rewordTarget: CommitInfo?
    @State private var rewordText = ""

    var body: some View {
        @Bindable var store = store
        let laneCount = GraphLayout.laneCount(store.graph)
        HSplitView {
            if !diffExpanded {
            VStack(spacing: 0) {
                TextField("Search commits (message, author, sha)", text: $store.historyFilter)
                    .textFieldStyle(.roundedBorder).padding(8)
                List(store.filteredGraph, selection: Binding(
                    get: { store.selectedCommitId },
                    set: { id in Task { await store.select(commit: id) } })
                ) { row in
                    CommitRow(row: row, laneCount: laneCount, refs: store.refsByCommit[row.commit.id] ?? [])
                        .tag(row.id)
                        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                        .listRowSeparator(.hidden)
                        .contextMenu { menu(for: row.commit, tags: (store.refsByCommit[row.commit.id] ?? []).filter { $0.kind == .tag }) }
                }
                .listStyle(.plain)
            }
            .frame(minWidth: 320, idealWidth: 560, maxHeight: .infinity)
            }

            if store.showDetailPane {
            VStack(alignment: .leading, spacing: 0) {
                if let c = store.selectedCommit {
                    CommitHeader(commit: c, expanded: $diffExpanded)
                    Divider()
                    DiffListView(diffs: store.diffs)
                } else {
                    ContentUnavailableView("Select a commit", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
            }
            .frame(minWidth: 280, idealWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(item: $rewordTarget) { c in
            VStack(alignment: .leading, spacing: 10) {
                Text("Edit message of \(c.shortId)").font(.headline)
                TextEditor(text: $rewordText).font(.body.monospaced()).frame(minHeight: 140)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                Text(store.isPublished(c)
                     ? "This commit is already pushed. The commits above it get new ids; push with lease afterwards."
                     : "The commits above it get new ids.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { rewordTarget = nil }
                    Button("Save") {
                        let text = rewordText; rewordTarget = nil
                        Task { await store.reword(c, message: text) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(rewordText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20).frame(width: 520)
        }
        .alert("Create tag", isPresented: Binding(get: { tagTarget != nil }, set: { if !$0 { tagTarget = nil } })) {
            TextField("Tag name", text: $tagName)
            Button("Create") {
                if let c = tagTarget, !tagName.isEmpty { Task { await store.createTag(tagName, message: nil, at: c) } }
                tagName = ""; tagTarget = nil
            }
            Button("Cancel", role: .cancel) { tagName = ""; tagTarget = nil }
        }
        .alert("Create branch here", isPresented: Binding(get: { branchTarget != nil }, set: { if !$0 { branchTarget = nil } })) {
            TextField("Branch name", text: $branchName)
            Button("Create & checkout") {
                if let c = branchTarget, !branchName.isEmpty { Task { await store.createBranch(branchName, at: c.id) } }
                branchName = ""; branchTarget = nil
            }
            Button("Cancel", role: .cancel) { branchName = ""; branchTarget = nil }
        }
        .confirmationDialog("Hard reset to \(hardReset?.shortId ?? "")?", isPresented: Binding(get: { hardReset != nil }, set: { if !$0 { hardReset = nil } })) {
            Button("Discard all changes and reset", role: .destructive) {
                if let c = hardReset { Task { await store.reset(to: c, mode: "hard") } }
            }
        } message: { Text("Uncommitted changes will be lost.") }
    }

    private func pushTag(named name: String) {
        if let tag = store.tags.first(where: { $0.name == name }) { Task { await store.pushTag(tag) } }
    }

    @ViewBuilder private func menu(for c: CommitInfo, tags: [RefLabel]) -> some View {
        if tags.count == 1, let t = tags.first {
            Button("Copy tag name: \(t.name)") { copyToPasteboard(t.name) }
            Button("Push tag \(t.name) to origin") { pushTag(named: t.name) }
        } else if tags.count > 1 {
            Menu("Copy tag name") {
                ForEach(tags, id: \.self) { t in Button(t.name) { copyToPasteboard(t.name) } }
            }
            Menu("Push tag to origin") {
                ForEach(tags, id: \.self) { t in Button(t.name) { pushTag(named: t.name) } }
                Divider()
                Button("All \(tags.count) tags") { tags.forEach { pushTag(named: $0.name) } }
            }
        }
        Button("Copy SHA") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(c.id, forType: .string)
        }
        Divider()
        Button("Checkout (detached)") { Task { await store.checkoutDetached(c) } }
        Button("Create branch here…") { branchTarget = c }
        Button("Create tag…") { tagTarget = c }
        Divider()
        if store.info?.headBranch != nil {
            if c.id == store.commits.first?.id {
                Button("Amend this commit…") { store.startAmend() }
            } else {
                Button("Edit message…") { rewordText = c.message; rewordTarget = c }
                Button("Fixup staged changes into this commit") { Task { await store.fixup(into: c) } }
                    .disabled(store.stagedFiles.isEmpty || c.parentIds.count > 1)
            }
        }
        Button("Cherry-pick") { Task { await store.cherryPick(c) } }
        Button("Revert") { Task { await store.revert(c) } }
        Menu("Reset current branch to here") {
            Button("Soft") { Task { await store.reset(to: c, mode: "soft") } }
            Button("Mixed") { Task { await store.reset(to: c, mode: "mixed") } }
            Button("Hard…", role: .destructive) { hardReset = c }
        }
    }
}

private struct CommitHeader: View {
    let commit: CommitInfo
    @Binding var expanded: Bool
    var body: some View {
        HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
            Text(commit.summary).font(.headline).textSelection(.enabled)
            let body = commit.message.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            if !body.isEmpty { Text(body).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
            Text("\(commit.authorName) <\(commit.authorEmail)> · \(commit.authorTime.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundStyle(.secondary)
            Text(commit.id).font(.caption.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                expanded.toggle()
            } label: {
                Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.borderless)
            .help(expanded ? "Show commit list" : "Expand diff")
            .keyboardShortcut("e", modifiers: [.command, .shift])
        }
        .padding(10)
    }
}

private enum GraphStyle {
    static let rowHeight: CGFloat = 26
    static let laneWidth: CGFloat = 14
    static let maxWidth: CGFloat = 130
    static let colors: [Color] = [.indigo, .green, .orange, .purple, .cyan, .pink, .mint, .yellow]
    static func color(_ lane: Int) -> Color { colors[lane % colors.count] }
}

private struct CommitRow: View {
    @Environment(RepoStore.self) private var store
    let row: GraphRow
    let laneCount: Int
    let refs: [RefLabel]

    var body: some View {
        HStack(spacing: 8) {
            GraphCell(row: row, laneCount: laneCount)
            ForEach(refs.prefix(3), id: \.self) { ref in
                RefChip(label: ref).contextMenu {
                    Button("Copy \(ref.kind == .tag ? "tag" : "ref") name") { copyToPasteboard(ref.name) }
                    if ref.kind == .tag, let tag = store.tags.first(where: { $0.name == ref.name }) {
                        Button("Push tag to origin") { Task { await store.pushTag(tag) } }
                    }
                }
            }
            if refs.count > 3 { Text("+\(refs.count - 3)").font(.caption2).foregroundStyle(.secondary) }
            Text(row.commit.summary).lineLimit(1)
            Spacer(minLength: 8)
            Text(row.commit.authorName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(row.commit.authorTime, format: .dateTime.month(.abbreviated).day().year())
                .font(.caption).foregroundStyle(.secondary)
            Text(row.commit.shortId).font(.caption.monospaced()).foregroundStyle(.tertiary)
        }
        .frame(height: GraphStyle.rowHeight)
    }
}

private struct GraphCell: View {
    let row: GraphRow
    let laneCount: Int

    var body: some View {
        let w = min(CGFloat(laneCount) * GraphStyle.laneWidth, GraphStyle.maxWidth)
        let step = laneCount > 0 ? min(GraphStyle.laneWidth, w / CGFloat(laneCount)) : GraphStyle.laneWidth
        Canvas { ctx, size in
            let mid = size.height / 2
            func x(_ lane: Int) -> CGFloat { CGFloat(lane) * step + step / 2 }
            func line(_ a: CGPoint, _ b: CGPoint, _ lane: Int) {
                var p = Path(); p.move(to: a)
                if a.x == b.x { p.addLine(to: b) }
                else { p.addCurve(to: b, control1: CGPoint(x: a.x, y: (a.y + b.y) / 2), control2: CGPoint(x: b.x, y: (a.y + b.y) / 2)) }
                ctx.stroke(p, with: .color(GraphStyle.color(lane)), lineWidth: 1.6)
            }
            for l in row.passLanes { line(CGPoint(x: x(l), y: 0), CGPoint(x: x(l), y: size.height), l) }
            if row.hasIncoming { line(CGPoint(x: x(row.lane), y: 0), CGPoint(x: x(row.lane), y: mid), row.lane) }
            for l in row.mergingLanes { line(CGPoint(x: x(l), y: 0), CGPoint(x: x(row.lane), y: mid), l) }
            for p in row.parentLanes { line(CGPoint(x: x(row.lane), y: mid), CGPoint(x: x(p.lane), y: size.height), p.lane) }
            let dot = CGRect(x: x(row.lane) - 4.5, y: mid - 4.5, width: 9, height: 9)
            ctx.fill(Path(ellipseIn: dot), with: .color(GraphStyle.color(row.lane)))
            ctx.stroke(Path(ellipseIn: dot), with: .color(.white.opacity(0.7)), lineWidth: 1)
        }
        .frame(width: w, height: GraphStyle.rowHeight)
    }
}

struct RefChip: View {
    let label: RefLabel
    var body: some View {
        Text(label.name.count > 26 ? String(label.name.prefix(25)) + "…" : label.name)
            .font(.caption2.weight(.medium)).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: Capsule())
            .fixedSize()
    }
    private var color: Color {
        switch label.kind {
        case .head: .accentColor
        case .local: .green
        case .remote: .gray
        case .tag: .orange
        }
    }
}

func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
