import SwiftUI
import MeowGitCore

struct WelcomeView: View {
    @Environment(RepoStore.self) private var store
    @State private var initPicker = false

    var body: some View {
        HStack(spacing: 0) {
            hero
                .frame(width: 340)
                .frame(maxHeight: .infinity)
                .background(.background.secondary)
            Divider()
            recents
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fileImporter(isPresented: $initPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { Task { await store.initRepo(at: url.path) } }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                Text("Meow Git").font(.system(size: 34, weight: .bold, design: .rounded))
                Text("A native Git client for macOS").foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                ActionRow(title: "Open Repository", subtitle: "Pick a folder on disk", icon: "folder", shortcut: "⌘O") {
                    store.showOpenPanel = true
                }
                ActionRow(title: "Clone Repository", subtitle: "From a URL", icon: "arrow.down.circle", shortcut: "⇧⌘O") {
                    store.sheet = .clone
                }
                ActionRow(title: "Initialize Repository", subtitle: "Start in a new folder", icon: "plus.square", shortcut: nil) {
                    initPicker = true
                }
            }
            Spacer()
            Text("⌘P switches between recent repositories · ⌘/ lists all shortcuts")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(32)
    }

    private var recents: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recent").font(.title2.bold())
                Spacer()
                if !store.recents.isEmpty {
                    Button("Clear") { store.clearRecents() }.buttonStyle(.link).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 28).padding(.top, 32).padding(.bottom, 12)

            if store.recents.isEmpty {
                ContentUnavailableView("No recent repositories", systemImage: "clock",
                                       description: Text("Repositories you open will show up here."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(store.recents, id: \.self) { path in RecentRow(path: path) }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 16)
                }
            }
        }
    }
}

private struct ActionRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let shortcut: String?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title3).frame(width: 28).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.medium)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let shortcut { Text(shortcut).font(.caption.monospaced()).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(hover ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct RecentRow: View {
    @Environment(RepoStore.self) private var store
    let path: String
    @State private var hover = false

    private var name: String { URL(fileURLWithPath: path).lastPathComponent }
    private var parent: String {
        (URL(fileURLWithPath: path).deletingLastPathComponent().path as String)
            .replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
    private var exists: Bool { FileManager.default.fileExists(atPath: path) }

    var body: some View {
        HStack(spacing: 12) {
            Text(String(name.prefix(1)).uppercased())
                .font(.system(.headline, design: .rounded)).foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(tint, in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.medium)).lineLimit(1)
                Text(exists ? parent : "\(parent) — folder not found")
                    .font(.caption).foregroundStyle(exists ? Color.secondary : Color.orange).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            if hover {
                Button { store.removeRecent(path) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).help("Remove from recent")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(hover ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .opacity(exists ? 1 : 0.6)
        .onHover { hover = $0 }
        .onTapGesture { if exists { Task { await store.open(path: path) } } }
        .contextMenu {
            Button("Open") { Task { await store.open(path: path) } }.disabled(!exists)
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }.disabled(!exists)
            Button("Copy Path") { copyToPasteboard(path) }
            Divider()
            Button("Remove from Recent") { store.removeRecent(path) }
        }
    }

    /// Stable colour per repo name so the list is easy to scan.
    private var tint: Color {
        let colors: [Color] = [.indigo, .teal, .orange, .pink, .green, .purple, .blue]
        return colors[abs(name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % colors.count]
    }
}
