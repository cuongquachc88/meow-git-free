import SwiftUI
import MeowGitCore

struct DiffListView: View {
    let diffs: [FileDiff]

    /// Width of the widest line, so every row's background spans the full scrollable area.
    private var contentWidth: CGFloat {
        let longest = diffs.flatMap(\.hunks).flatMap(\.lines).map { $0.content.count }.max() ?? 0
        return CGFloat(longest) * 7.4 + 130
    }

    var body: some View {
        if diffs.isEmpty {
            ContentUnavailableView("No changes", systemImage: "checkmark.circle")
        } else {
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(diffs) { file in
                        Section {
                            if file.isBinary { Text("Binary file").foregroundStyle(.secondary).padding(8) }
                            ForEach(Array(file.hunks.enumerated()), id: \.offset) { _, hunk in
                                Text(hunk.header)
                                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .frame(minWidth: contentWidth, maxWidth: .infinity, alignment: .leading)
                                    .background(Color.accentColor.opacity(0.08))
                                ForEach(Array(hunk.lines.enumerated()), id: \.offset) { _, line in
                                    DiffLineView(line: line, minWidth: contentWidth)
                                }
                            }
                        } header: {
                            Text(file.newPath ?? file.oldPath ?? "")
                                .font(.callout.bold()).lineLimit(1)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.bar)
                        }
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct DiffLineView: View {
    let line: DiffLine
    let minWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Text(line.oldLineno.map(String.init) ?? "").frame(width: 40, alignment: .trailing).foregroundStyle(.tertiary)
            Text(line.newLineno.map(String.init) ?? "").frame(width: 40, alignment: .trailing).foregroundStyle(.tertiary)
            Text(line.origin.rawValue).frame(width: 18).foregroundStyle(.secondary)
            Text(line.content.isEmpty ? " " : line.content)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)   // no wrapping; the diff scrolls horizontally
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .font(.system(size: 12, design: .monospaced))
        .frame(minWidth: minWidth, maxWidth: .infinity, alignment: .leading)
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
