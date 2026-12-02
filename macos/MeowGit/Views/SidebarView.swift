import SwiftUI
import MeowGitCore

struct SidebarView: View {
    @Environment(RepoStore.self) private var store
    @State private var newBranchName = ""
    @State private var showNewBranch = false

    var body: some View {
        List {
            Section("Branches") {
                ForEach(store.branches.filter { $0.kind == .local }) { branch in
                    BranchRow(branch: branch)
                }
            }
            Section("Remotes") {
                ForEach(store.branches.filter { $0.kind == .remote }) { branch in
                    Label(branch.name, systemImage: "cloud").lineLimit(1)
                }
            }
            if !store.tags.isEmpty {
                Section("Tags") {
                    ForEach(store.tags) { Label($0.name, systemImage: "tag") }
                }
            }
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
        .navigationTitle(store.info?.name ?? "Meow Git")
        .toolbar {
            ToolbarItem { Button { showNewBranch = true } label: { Label("New Branch", systemImage: "plus") } }
        }
        .alert("New branch", isPresented: $showNewBranch) {
            TextField("Name", text: $newBranchName)
            Button("Create") {
                let name = newBranchName.trimmingCharacters(in: .whitespaces)
                newBranchName = ""
                if !name.isEmpty { Task { await store.createBranch(name) } }
            }
            Button("Cancel", role: .cancel) { newBranchName = "" }
        }
    }
}

private struct BranchRow: View {
    @Environment(RepoStore.self) private var store
    let branch: BranchInfo

    var body: some View {
        HStack {
            Label(branch.name, systemImage: branch.isHead ? "checkmark.circle.fill" : "arrow.triangle.branch")
                .fontWeight(branch.isHead ? .semibold : .regular)
            Spacer()
            if let a = branch.ahead, a > 0 { Text("↑\(a)").font(.caption).foregroundStyle(.secondary) }
            if let b = branch.behind, b > 0 { Text("↓\(b)").font(.caption).foregroundStyle(.secondary) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { Task { await store.checkout(branch) } }
        .contextMenu {
            Button("Checkout") { Task { await store.checkout(branch) } }.disabled(branch.isHead)
            Button("Merge into current") { Task { await store.merge(branch) } }.disabled(branch.isHead)
            Divider()
            Button("Delete", role: .destructive) { Task { await store.deleteBranch(branch) } }.disabled(branch.isHead)
        }
    }
}
