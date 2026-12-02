import SwiftUI
import MeowGitCore

/// One personal access token per git host, stored in the Keychain and used for HTTPS fetch/pull/push/clone.
struct AccountsSettingsView: View {
    @AppStorage("tokenHosts") private var hostsData = "github.com"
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
            TextField("Host", text: $host).textContentType(.URL)
            TextField("Username", text: $username)
            SecureField("Personal access token", text: $token)
            HStack {
                Button("Save to Keychain") { save() }
                    .disabled(host.isEmpty || username.isEmpty || token.isEmpty)
                Button("Remove", role: .destructive) { remove() }
                    .disabled(TokenStore.load(host: host) == nil)
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding()
        .onAppear { load(host) }
    }

    private func load(_ host: String) {
        let c = TokenStore.load(host: host)
        username = c?.username ?? ""
        token = c?.token ?? ""
        message = nil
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
        token = ""; username = ""
        message = "Removed."
    }
}
