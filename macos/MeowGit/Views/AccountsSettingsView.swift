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

/// One personal access token per git host, stored in the Keychain and used for HTTPS fetch/pull/push/clone.
struct AccountsSettingsView: View {
    @AppStorage("tokenHosts") private var hostsData = "github.com,gitlab.com"
    @State private var host = "github.com"
    @State private var username = ""
    @State private var token = ""
    @State private var message: String?

    private var hosts: [String] { hostsData.split(separator: ",").map(String.init) }

    var body: some View {
        Form {
            Picker("Saved hosts", selection: $host) {
                ForEach(hosts, id: \.self) { Text($0).tag($0) }
            }
            .onChange(of: host) { _, new in load(new) }
            TextField("Host", text: $host)
            TextField("Username", text: $username)
            SecureField("Personal access token", text: $token)
            HStack {
                Button("Save to Keychain") { save() }.disabled(host.isEmpty || username.isEmpty || token.isEmpty)
                Button("Remove", role: .destructive) { remove() }.disabled(TokenStore.load(host: host) == nil)
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .formStyle(.grouped).padding()
        .onAppear { load(host) }
    }

    private func load(_ host: String) {
        let c = TokenStore.load(host: host)
        username = c?.username ?? ""; token = c?.token ?? ""; message = nil
    }

    private func save() {
        let h = host.trimmingCharacters(in: .whitespaces).lowercased()
        do {
            try TokenStore.save(host: h, HostCredential(username: username, token: token))
            if !hosts.contains(h) { hostsData = (hosts + [h]).joined(separator: ",") }
            message = "Saved token for \(h)."
        } catch { message = error.localizedDescription }
    }

    private func remove() {
        TokenStore.delete(host: host)
        hostsData = hosts.filter { $0 != host }.joined(separator: ",")
        token = ""; username = ""; message = "Removed."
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
