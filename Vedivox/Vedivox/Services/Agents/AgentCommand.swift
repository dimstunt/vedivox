import Foundation

/// Finds and runs the command lines of other programs the user has installed: no shell, arguments as they are.
enum AgentCommand {
    enum Failure: Error, Equatable {
        case notStarted
        case timedOut
        /// Ended with an error: what it printed.
        case failed(String)
    }

    /// The usual places. An app opened from Finder does not get the terminal's PATH, and a login shell
    /// would run the user's profile to find it.
    static func folders(home: URL) -> [URL] {
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let nodes = ((try? FileManager.default.contentsOfDirectory(atPath: nvm.path)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return [".local/bin", ".volta/bin", ".bun/bin"].map { home.appendingPathComponent($0) }
            + ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(fileURLWithPath: $0) }
            + nodes.map { nvm.appendingPathComponent("\($0)/bin") }
    }

    static func find(_ name: String, in folders: [URL]) -> URL? {
        folders.map { $0.appendingPathComponent(name) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Only the variables the command needs to find its login and settings.
    static func environment(
        for executable: URL, keeping names: [String], of own: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        // An npm install is a `node` script with node in the same folder.
        let path = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        return names.reduce(into: ["PATH": path.joined(separator: ":")]) { $0[$1] = own[$1] }
    }

    /// Runs to the end in an empty folder and returns what it printed. Through files, not pipes: a child it
    /// leaves behind cannot keep the call waiting.
    static func run(
        _ executable: URL, _ arguments: [String], environment: [String: String], timeout: Duration
    ) async throws -> String {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("vedivox-agent-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        let files = ["out", "err"].map { folder.appendingPathComponent($0) }
        for file in files { try Data().write(to: file) }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = folder
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: files[0])
        process.standardError = try FileHandle(forWritingTo: files[1])

        let start = ContinuousClock.now
        let timer = Task {
            try await Task.sleep(for: timeout)
            stop(process)
        }
        defer { timer.cancel() }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            process.terminationHandler = { _ in done.resume() }
            do { try process.run() } catch {
                process.terminationHandler = nil
                done.resume(throwing: Failure.notStarted)
            }
        }
        let printed = files.map { String(decoding: (try? Data(contentsOf: $0)) ?? Data(), as: UTF8.self) }
        guard process.terminationStatus != 0 || process.terminationReason == .uncaughtSignal else { return printed[0] }
        throw start.duration(to: .now) >= timeout ? Failure.timedOut : .failed(printed.joined(separator: "\n"))
    }

    static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let id = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            if process.isRunning { kill(id, SIGKILL) }
        }
    }
}
