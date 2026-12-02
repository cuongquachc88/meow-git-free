import Foundation
@testable import MeowGitCore

/// Test helper: shells out to system git to arrange fixtures independently of libgit2.
enum GitProcess {
    static let executable = "/usr/bin/git"

    static func run(_ args: [String], in directory: String?, stdin: String? = nil) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-c", "core.quotepath=false", "-c", "color.ui=false"] + args
        if let directory { process.currentDirectoryURL = URL(fileURLWithPath: directory) }

        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["LC_ALL"] = "en_US.UTF-8"
        process.environment = env

        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        let inPipe = Pipe()
        process.standardInput = inPipe

        try process.run()

        // Drain stderr concurrently so a chatty command can't fill the pipe and deadlock.
        var errData = Data()
        let errDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            errData = err.fileHandleForReading.readDataToEndOfFile()
            errDone.signal()
        }
        if let stdin { inPipe.fileHandleForWriting.write(Data(stdin.utf8)) }
        try? inPipe.fileHandleForWriting.close()

        let outData = out.fileHandleForReading.readDataToEndOfFile()
        errDone.wait()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw GitError(args: args, exitCode: process.terminationStatus,
                           stderr: String(decoding: errData, as: UTF8.self))
        }
        return String(decoding: outData, as: UTF8.self)
    }
}
