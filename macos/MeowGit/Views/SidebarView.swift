import SwiftUI
import MeowGitCore

struct SidebarView: View {
    @Environment(RepoStore.self) private var store
    @AppStorage("sidebar.remotes") private var showRemotes = false
    @AppStorage("sidebar.tags") private var showTags = false
    @State private var filter = ""
    @State private var newBranchName = ""
    @State private var showNewBranch = false
    @State private var renaming: BranchInfo?
    @State private var renameTo = ""
    @State private var confirmDelete: BranchInfo?
    @State private var confirmDeleteRemote: BranchInfo?

    private func matches(_ s: String) -> Bool { filter.isEmpty || s.localizedCaseInsensitiveContains(filter) }

    var body: some View {
        List {
            Section("Branches") {
                ForEach(store.localBranches.filter { matches($0.name) }) { branch in
                    BranchRow(branch: branch, rename: { renaming = $0; renameTo = $0.name },
                              delete: { confirmDelete = $0 })
                }
            }

            DisclosureGroup(isExpanded: $showRemotes) {
                ForEach(remoteGroups, id: \.remote) { group in
                    DisclosureGroup {
                        ForEach(group.branches) { b in
                            Label(b.name.split(separator: "/", maxSplits: 1).last.map(String.init) ?? b.name,
                                  systemImage: "cloud")
                                .lineLimit(1).truncationMode(.middle)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { Task { await store.checkout(b) } }
                                .contextMenu {
                                    Button("Checkout (track)") { Task { await store.checkout(b) } }
                                    Button("Merge into current") { Task { await store.merge(b) } }
                                    Button("Rebase current onto this") { Task { await store.rebase(onto: b) } }
                                    Divider()
                                    Button("Delete on remote…", role: .destructive) { confirmDeleteRemote = b }
                                }
                        }
                    } label: {
                        Label("\(group.remote) (\(group.branches.count))", systemImage: "externaldrive.connected.to.line.below")
                    }
                }
            } label: { Text("Remotes").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }

            DisclosureGroup(isExpanded: $showTags) {
                ForEach(store.tags.filter { matches($0.name) }) { tag in
                    HStack {
                        Label(tag.name, systemImage: "tag").lineLimit(1)
                        Spacer()
                        Button { copyToPasteboard(tag.name) } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless).help("Copy tag name")
                    }
                        .contextMenu {
                            Button("Copy tag name") { copyToPasteboard(tag.name) }
                            Divider()
                            Button("Push to remote") { Task { await store.pushTag(tag) } }
                            Button("Delete locally") { Task { await store.deleteTag(tag) } }
                            Button("Delete on remote", role: .destructive) { Task { await store.deleteRemoteTag(tag) } }
                        }
                }
            } label: { Text("Tags (\(store.tags.count))").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }

            if !store.stashes.isEmpty {
                Section("Stashes") {
                    ForEach(store.stashes) { stash in
                        Label(stash.message, systemImage: "tray.full").lineLimit(1)
                            .contextMenu {
                                Button("Pop") { Task { await store.stashPop(stash) } }
                                Button("Drop", role: .destructive) { Task { await store.stashDrop(stash) } }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $filter, placement: .sidebar, prompt: "Filter")
        .navigationTitle(store.info?.name ?? "Meow Git")
        .toolbar {
            ToolbarItem { Button { showNewBranch = true } label: { Label("New Branch", systemImage: "plus") } }
        }
        .alert("New branch", isPresented: $showNewBranch) {
            TextField("Name", text: $newBranchName)
            Button("Create") {
                let name = newBranchName.trimmingCharacters(in: .whitespaces); newBranchName = ""
                if !name.isEmpty { Task { await store.createBranch(name) } }
            }
            Button("Cancel", role: .cancel) { newBranchName = "" }
        }
        .alert("Rename branch", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameTo)
            Button("Rename") { if let b = renaming { Task { await store.renameBranch(b, to: renameTo) } }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete branch \(confirmDelete?.name ?? "")?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) { if let b = confirmDelete { Task { await store.deleteBranch(b) } } }
            Button("Force delete (unmerged)", role: .destructive) { if let b = confirmDelete { Task { await store.deleteBranch(b, force: true) } } }
        }
        .confirmationDialog("Delete \(confirmDeleteRemote?.name ?? "") on the remote?", isPresented: Binding(get: { confirmDeleteRemote != nil }, set: { if !$0 { confirmDeleteRemote = nil } })) {
            Button("Delete on remote", role: .destructive) { if let b = confirmDeleteRemote { Task { await store.deleteRemoteBranch(b) } } }
        } message: { Text("This pushes a deletion and cannot be undone from here.") }
    }

    private var remoteGroups: [(remote: String, branches: [BranchInfo])] {
        Dictionary(grouping: store.remoteBranches.filter { matches($0.name) }) {
            String($0.name.split(separator: "/", maxSplits: 1).first ?? "")
        }.map { (remote: $0.key, branches: $0.value.sorted { $0.name < $1.name }) }.sorted { $0.remote < $1.remote }
    }
}

private struct BranchRow: View {
    @Environment(RepoStore.self) private var store
    let branch: BranchInfo
    let rename: (BranchInfo) -> Void
    let delete: (BranchInfo) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: branch.isHead ? "checkmark.circle.fill" : "arrow.triangle.branch")
                .foregroundStyle(branch.isHead ? Color.accentColor : .secondary)
            Text(branch.name).lineLimit(1).truncationMode(.middle)
                .fontWeight(branch.isHead ? .semibold : .regular)
            Spacer(minLength: 4)
            if let a = branch.ahead, a > 0 { Text("↑\(a)").font(.caption2).foregroundStyle(.secondary) }
            if let b = branch.behind, b > 0 { Text("↓\(b)").font(.caption2).foregroundStyle(.secondary) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { Task { await store.checkout(branch) } }
        .contextMenu {
            Button("Checkout") { Task { await store.checkout(branch) } }.disabled(branch.isHead)
            Button("Merge into current") { Task { await store.merge(branch) } }.disabled(branch.isHead)
            Button("Rebase current onto this") { Task { await store.rebase(onto: branch) } }.disabled(branch.isHead)
            Divider()
            Button("Rename…") { rename(branch) }
            Button("Delete…", role: .destructive) { delete(branch) }.disabled(branch.isHead)
        }
    }
}