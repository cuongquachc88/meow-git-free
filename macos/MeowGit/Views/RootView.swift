import SwiftUI
import MeowGitCore

struct RootView: View {
    @Environment(RepoStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Group {
            if store.client == nil {
                WelcomeView()
            } else {
                NavigationSplitView {
                    SidebarView()
                        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 360)
                } detail: {
                    DetailView()
                }
            }
        }
        .fileImporter(isPresented: $store.showOpenPanel, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { Task { await store.open(path: url.path) } }
        }
        .alert("Git error", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .overlay(alignment: .top) { if store.isBusy { ProgressView().controlSize(.small).padding(8) } }
    }
}

struct WelcomeView: View {
    @Environment(RepoStore.self) private var store

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Meow Git").font(.largeTitle.bold())
            Button("Open Repository…") { store.showOpenPanel = true }
                .buttonStyle(.borderedProminent).controlSize(.large)
            if !store.recents.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent").font(.headline)
                    ForEach(store.recents, id: \.self) { path in
                        Button(path) { Task { await store.open(path: path) } }.buttonStyle(.link)
                    }
                }.padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
