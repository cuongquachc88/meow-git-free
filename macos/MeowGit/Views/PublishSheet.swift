import SwiftUI
import MeowGitCore

/// Push with no remote: create the repository on GitHub/GitLab, add it as `origin`, then push.
struct PublishSheet: View {
    @Environment(RepoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var accountId: String?
    @State private var name = ""
    @State private var isPrivate = true
    @State private var orgs: [HostOrg] = []
    @State private var orgId = ""
    @State private var error: String?

    private var candidates: [Account] { store.accounts.filter(\.provider.hasAPI) }
    private var account: Account? { candidates.first { $0.id == accountId } ?? candidates.first }

    var body: some View {
        Form {
            Text("This repository has no remote").font(.headline)
            if candidates.isEmpty {
                Text("Add a GitHub or GitLab account in Settings → Accounts first.").foregroundStyle(.secondary)
                SettingsLink { Text("Open Settings…") }
            } else {
                Picker("Account", selection: Binding(get: { account?.id ?? "" }, set: { accountId = $0 })) {
                    ForEach(candidates) { Text("\($0.label) (\($0.provider.title))").tag($0.id) }
                }
                Picker("Owner", selection: $orgId) {
                    Text("Personal").tag("")
                    ForEach(orgs) { Text($0.name).tag($0.id) }
                }
                TextField("Repository name", text: $name)
                Toggle("Private", isOn: $isPrivate)
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Create & push") {
                    guard let a = account else { return }
                    let org = orgs.first { $0.id == orgId }
                    dismiss()
                    Task { await store.publish(provider: a, name: name, isPrivate: isPrivate, org: org) }
                }
                .keyboardShortcut(.defaultAction).disabled(account == nil || name.isEmpty)
            }
        }
        .formStyle(.grouped).padding().frame(width: 460)
        .onAppear { if name.isEmpty { name = store.info?.name ?? "" } }
        .task(id: account?.id) { await loadOrgs() }
    }

    private func loadOrgs() async {
        orgs = []; orgId = ""; error = nil
        guard let a = account, let t = AccountStore.shared.token(for: a)?.token else { return }
        do { orgs = try await HostAPI(account: a, token: t).organizations() }
        catch { self.error = "Couldn't list organizations: \(error.localizedDescription)" }
    }
}
