import Foundation

public struct GitError: Error, LocalizedError, Sendable {
    public let args: [String]
    public let exitCode: Int32
    public let stderr: String

    public var errorDescription: String? {
        let msg = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        return msg.isEmpty ? "git \(args.first ?? "") failed (exit \(exitCode))" : msg
    }
}
