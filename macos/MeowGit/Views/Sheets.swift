import SwiftUI
import MeowGitCore

struct CloneSheet: View {
    @Environment(RepoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var parent = NSHomeDirectory() + "/Projects"
    @State private var pickFolder = false

    var body: some View {
        Form {
            TextField("Repository URL", text: $url, prompt: Text("https://github.com/owner/repo.git"))
            HStack {
                TextField("Clone into", text: $parent)
                Button("Choose…") { pickFolder = true }
            }
            Text("HTTPS tokens come from Settings → Accounts; SSH uses your ssh-agent.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Clone") { let u = url, p = parent; dismiss(); Task { await store.clone(url: u, into: p) } }
                    .buttonStyle(.borderedProminent).disabled(url.isEmpty)
            }
        }
        .formStyle(.grouped).frame(width: 520).padding()
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { r in
            if case .success(let u) = r { parent = u.path }
        }
    }
}

struct RemotesSheet: View {
    @Environment(RepoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""
    @State private var editing: String?
    @State private var editURL = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remotes").font(.headline)
            List(store.remotes) { r in
                HStack {
                    VStack(alignment: .leading) {
                        Text(r.name).bold()
                        if editing == r.name {
                            TextField("URL", text: $editURL).textFieldStyle(.roundedBorder)
                        } else {
                            Text(r.url).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                    Spacer()
                    if editing == r.name {
                        Button("Save") { Task { await store.setRemoteURL(r, url: editURL); editing = nil } }
                    } else {
                        Button("Edit") { editing = r.name; editURL = r.url }
                    }
                    Button("Remove", role: .destructive) { Task { await store.removeRemote(r) } }
                }
            }.frame(minHeight: 160)
            HStack {
                TextField("name", text: $name).frame(width: 110)
                TextField("url", text: $url)
                Button("Add") { let n = name, u = url; name = ""; url = ""; Task { await store.addRemote(n, url: u) } }
                    .disabled(name.isEmpty || url.isEmpty)
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding().frame(width: 620, height: 380)
    }
}

struct SubmodulesSheet: View {
    @Environment(RepoStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Submodules").font(.headline)
            if store.submodules.isEmpty {
                ContentUnavailableView("No submodules", systemImage: "square.stack.3d.up.slash").frame(minHeight: 160)
            } else {
                List(store.submodules) { s in
                    VStack(alignment: .leading) {
                        Text(s.path).bold()
                        Text(s.url ?? "").font(.caption).foregroundStyle(.secondary)
                        Text(s.headId.map { String($0.prefix(8)) } ?? "not checked out").font(.caption.monospaced()).foregroundStyle(.tertiary)
                    }
                }.frame(minHeight: 200)
            }
            HStack {
                Button("Update All") { Task { await store.updateSubmodules() } }.disabled(store.submodules.isEmpty)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding().frame(width: 520, height: 340)
    }
}

struct ConfigSheet: View {
    @Environment(RepoStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var scope: ConfigScope = .global
    @State private var entries: [ConfigEntry] = []
    @State private var key = ""
    @State private var value = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Git config").font(.headline)
                Spacer()
                Picker("", selection: $scope) {
                    Text("Global").tag(ConfigScope.global)
                    if store.client != nil { Text("This repository").tag(ConfigScope.local) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 240)
            }
            List(entries) { e in
                HStack {
                    Text(e.key).font(.system(.body, design: .monospaced)).frame(width: 220, alignment: .leading)
                    Text(e.value).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                    Spacer()
                    Button { Task { await store.unsetConfig(scope, key: e.key); await load() } } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                }
            }.frame(minHeight: 220)
            HStack {
                TextField("key (e.g. user.name)", text: $key).frame(width: 220)
                TextField("value", text: $value)
                Button("Set") { let k = key, v = value; key = ""; value = ""; Task { await store.setConfig(scope, key: k, value: v); await load() } }
                    .disabled(key.isEmpty)
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding().frame(width: 640, height: 440)
        .task { await load() }
        .onChange(of: scope) { _, _ in Task { await load() } }
    }

    private func load() async { entries = await store.config(scope) }
}
