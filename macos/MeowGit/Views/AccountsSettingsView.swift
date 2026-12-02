import SwiftUI
import MeowGitCore

struct SettingsView: View {
    var body: some View {
        TabView {
            AccountsSettingsView().tabItem { Label("Accounts", systemImage: "key") }
            SSHKeysView().tabItem { Label("SSH Keys", systemImage: "lock.shield") }
        }
        .frame(width: 520)
    }
}

/// Accounts (provider + host + username) whose personal access tokens live in the Keychain.
struct AccountsSettingsView: View {
    @Environment(RepoStore.self) private var store
    @State private var provider: Provider = .github
    @State private var host = "github.com"
    @State private var username = ""
    @State private var token = ""
    @State private var message: String?
    @State private var working = false

    var body: some View {
        Form {
            Section("Accounts") {
                if store.accounts.isEmpty { Text("No accounts yet.").foregroundStyle(.secondary) }
                ForEach(store.accounts) { a in
                    HStack {
                        Image(systemName: AccountStore.shared.hasToken(a) ? "checkmark.seal" : "exclamationmark.triangle")
                            .foregroundStyle(AccountStore.shared.hasToken(a) ? .green : .orange)
                        VStack(alignment: .leading) {
                            Text(a.label)
                            Text(a.provider.title).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Remove", role: .destructive) { AccountStore.shared.remove(a); store.accountsRevision += 1 }
                    }
                }
            }
            Section("Add account") {
                Picker("Provider", selection: $provider) {
                    ForEach(Provider.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: provider) { _, p in host = p.defaultHost }
                TextField("Host", text: $host, prompt: Text("git.example.com"))
                TextField("Username", text: $username, prompt: Text(provider.hasAPI ? "Filled in from the token" : "required"))
                SecureField("Personal access token", text: $token)
                Text(hint).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(working ? "Checking…" : "Add account") { Task { await add() } }
                        .disabled(working || host.isEmpty || token.isEmpty || (!provider.hasAPI && username.isEmpty))
                    if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .formStyle(.grouped).padding()
    }

    private var hint: String {
        switch provider {
        case .github: "Needs the repo scope (to push and to create repositories)."
        case .gitlab: "Needs the api scope (to push and to create projects). Works with self-hosted hosts."
        default: "Used for HTTPS fetch, pull and push. The token is checked when you push."
        }
    }

    private func add() async {
        working = true; defer { working = false }
        var account = Account(provider: provider, host: host.trimmingCharacters(in: .whitespaces), username: username)
        do {
            if provider.hasAPI {
                account.username = try await HostAPI(account: account, token: token).verify()
            }
            try AccountStore.shared.add(account, token: token)
            store.accountsRevision += 1
            message = "Added \(account.label)."; token = ""; username = ""
        } catch { message = error.localizedDescription }
    }
}

struct SSHKeysView: View {
    @State private var keys: [String] = SSHKeys.existingKeys()
    @State private var selected: String?
    @State private var publicKey = ""
    @State private var newName = "id_ed25519_meow"
    @State private var comment = ""
    @State private var message: String?

    var body: some View {
        Form {
            Picker("Existing keys", selection: $selected) {
                Text("—").tag(String?.none)
                ForEach(keys, id: \.self) { Text(($0 as NSString).lastPathComponent).tag(String?.some($0)) }
            }
            .onChange(of: selected) { _, new in publicKey = new.flatMap { try? SSHKeys.readPublicKey(path: $0) } ?? "" }
            if !publicKey.isEmpty {
                Text(publicKey).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).lineLimit(4)
                HStack {
                    Button("Copy public key") {
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(publicKey, forType: .string)
                    }
                    Button("Add to ssh-agent") {
                        if let s = selected { do { try SSHKeys.addToAgent(path: s); message = "Added to agent." } catch { message = error.localizedDescription } }
                    }
                }
            }
            Section("Generate a new ed25519 key") {
                TextField("File name (in ~/.ssh)", text: $newName)
                TextField("Comment", text: $comment, prompt: Text("you@example.com"))
                Button("Generate") {
                    let path = SSHKeys.defaultDirectory + "/" + newName
                    do {
                        publicKey = try SSHKeys.generate(path: path, comment: comment)
                        keys = SSHKeys.existingKeys(); selected = path
                        message = "Created \(newName). Add the public key to your Git host."
                    } catch { message = error.localizedDescription }
                }.disabled(newName.isEmpty)
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .formStyle(.grouped).padding()
    }
}
