import SwiftUI
import MeowGitCore

struct DiffListView: View {
    let diffs: [FileDiff]

    var body: some View {
        if diffs.isEmpty {
            ContentUnavailableView("No changes", systemImage: "checkmark.circle")
        } else {
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(diffs) { file in
                        Text(file.newPath ?? file.oldPath ?? "")
                            .font(.callout.bold())
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary)
                        if file.isBinary {
                            Text("Binary file").foregroundStyle(.secondary).padding(8)
                        }
                        ForEach(Array(file.hunks.enumerated()), id: \.offset) { _, hunk in
                            Text(hunk.header)
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.accentColor.opacity(0.08))
                            ForEach(Array(hunk.lines.enumerated()), id: \.offset) { _, line in
                                DiffLineView(line: line)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct DiffLineView: View {
    let line: DiffLine

    var body: some View {
        HStack(spacing: 0) {
            Text(line.oldLineno.map(String.init) ?? "").frame(width: 40, alignment: .trailing)
            Text(line.newLineno.map(String.init) ?? "").frame(width: 40, alignment: .trailing)
            Text(line.origin.rawValue).frame(width: 18)
            Text(line.content.isEmpty ? " " : line.content).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12, design: .monospaced))
        .foregroundStyle(line.origin == .context ? Color.primary : Color.primary)
        .background(background)
    }

    private var background: Color {
        switch line.origin {
        case .addition: .green.opacity(0.18)
        case .deletion: .red.opacity(0.18)
        case .context: .clear
        }
    }
}
