import Foundation

/// One run of the user's own command line agent. Vedivox sees neither its login
/// nor its tokens.
enum AgentProcess {
    /// One answer: no shell, the text through stdin, an empty folder to work in
    /// and only the variables the command needs to find its login.
    static func run(
        _ executable: URL, arguments: [String], inherited: [String], extra: [String: String] = [:], timeout: Duration,
        converse: @escaping @Sendable (_ folder: URL, _ chunks: AsyncStream<Data>, _ stdin: FileHandle) async throws -> String
    ) async throws -> String {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("vedivox-notes-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        let own = ProcessInfo.processInfo.environment
        // An npm install is a `node` script with node in the same folder.
        let path = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        process.environment = (["HOME", "USER", "TMPDIR"] + inherited).reduce(into: extra) { $0[$1] = own[$1] }
            .merging(["PATH": path.joined(separator: ":")]) { $1 }
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // The agent gone mid-write is an error to handle, not a signal that ends Vedivox.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        let (chunks, continuation) = AsyncStream.makeStream(of: Data.self)
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                continuation.finish()
            } else {
                continuation.yield(data)
            }
        }
        do { try process.run() } catch {
            output.fileHandleForReading.readabilityHandler = nil
            throw NotesFailure.notInstalled
        }

        let stdin = input.fileHandleForWriting
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: String.self) { group in
                // Before the group waits for its children: both end once the process does.
                defer {
                    group.cancelAll()
                    stop(process)
                }
                group.addTask { try await converse(folder, chunks, stdin) }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw NotesFailure.timedOut
                }
                guard let answer = try await group.next() else { throw NotesFailure.badAnswer }
                return answer
            }
        } onCancel: {
            stop(process)
        }
    }

    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let id = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            if process.isRunning { kill(id, SIGKILL) }
        }
    }
}
