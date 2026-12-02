import Foundation

/// SSH key helpers backed by the system `ssh-keygen` / `ssh-add`.
public enum SSHKeys {
    public static var defaultDirectory: String { NSHomeDirectory() + "/.ssh" }

    @discardableResult
    private static func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe(), err = Pipe()
        p.standardOutput = out; p.standardError = err
        try p.run()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            throw GitError(args: [tool], exitCode: p.terminationStatus, stderr: String(decoding: errData, as: UTF8.self))
        }
        return String(decoding: outData, as: UTF8.self)
    }

    /// Creates an ed25519 key pair at `path` (refuses to overwrite) and returns the public key.
    public static func generate(path: String, comment: String, passphrase: String = "") throws -> String {
        guard !FileManager.default.fileExists(atPath: path) else {
            throw GitError(args: ["ssh-keygen"], exitCode: 1, stderr: "\(path) already exists.")
        }
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try run("/usr/bin/ssh-keygen", ["-t", "ed25519", "-N", passphrase, "-C", comment, "-f", path, "-q"])
        return try readPublicKey(path: path)
    }

    public static func readPublicKey(path: String) throws -> String {
        let pub = path.hasSuffix(".pub") ? path : path + ".pub"
        return try String(contentsOfFile: pub, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func addToAgent(path: String) throws {
        try run("/usr/bin/ssh-add", ["--apple-use-keychain", path])
    }

    /// Private key files in `~/.ssh` that have a matching `.pub`.
    public static func existingKeys(in dir: String = defaultDirectory) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        return files.filter { $0.hasSuffix(".pub") }.map { String($0.dropLast(4)) }
            .filter { files.contains($0) }.sorted().map { dir + "/" + $0 }
    }
}
