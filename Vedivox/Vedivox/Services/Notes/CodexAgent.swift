import Foundation

/// Runs the Codex command line the user has installed and signed in. Vedivox
/// sees neither the login nor its tokens.
enum CodexAgent {
    static let pathKey = "codexPath"

    /// The path chosen in Settings, else the usual places. An app opened from
    /// Finder does not get the terminal's PATH, and a login shell would run the
    /// user's profile to find it.
    static func locate(
        chosen: String? = UserDefaults.standard.string(forKey: pathKey),
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let fm = FileManager.default
        if let chosen, !chosen.isEmpty {
            return fm.isExecutableFile(atPath: chosen) ? URL(fileURLWithPath: chosen) : nil
        }
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let nodes = ((try? fm.contentsOfDirectory(atPath: nvm.path)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        let folders = [".local/bin", ".volta/bin", ".bun/bin"].map { home.appendingPathComponent($0) }
            + ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(fileURLWithPath: $0) }
            + nodes.map { nvm.appendingPathComponent("\($0)/bin") }
        return folders.map { $0.appendingPathComponent("codex") }.first { fm.isExecutableFile(atPath: $0.path) }
    }

    /// One answer: no shell, the text through stdin, an empty folder to work in
    /// and only the variables the command needs to find its login.
    static func ask(_ prompt: NotesPrompt, executable: URL, timeout: Duration = .seconds(300)) async throws -> String {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("vedivox-notes-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }

        let process = Process()
        process.executableURL = executable
        process.arguments = ["app-server"]
        process.currentDirectoryURL = folder
        let own = ProcessInfo.processInfo.environment
        // An npm install is a `node` script with node in the same folder.
        let path = [executable.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        process.environment = ["HOME", "USER", "TMPDIR", "CODEX_HOME"].reduce(into: ["PATH": path.joined(separator: ":")]) {
            $0[$1] = own[$1]
        }
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Codex gone mid-write is an error to handle, not a signal that ends Vedivox.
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

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let session = CodexSession(prompt: prompt, directory: folder.path, version: version)
        let stdin = input.fileHandleForWriting
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: String.self) { group in
                // Before the group waits for its children: both end once the process does.
                defer {
                    group.cancelAll()
                    stop(process)
                }
                group.addTask { try await converse(session, chunks: chunks, stdin: stdin) }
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

    private static func converse(
        _ session: CodexSession, chunks: AsyncStream<Data>, stdin: FileHandle
    ) async throws -> String {
        var session = session
        do {
            try stdin.write(contentsOf: session.opening())
            var buffer = Data()
            for await chunk in chunks {
                buffer.append(chunk)
                // By the byte: text may hold characters Swift also counts as line ends.
                while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                    let line = Data(buffer[buffer.startIndex ..< end])
                    buffer.removeSubrange(buffer.startIndex ... end)
                    switch try session.receive(line) {
                    case .wait: break
                    case .send(let data): try stdin.write(contentsOf: data)
                    case .finished(let answer): return answer
                    }
                }
            }
        } catch let failure as NotesFailure {
            throw failure
        } catch {} // a broken pipe: Codex has quit
        try Task.checkCancellation()
        // Not a word from it: no app server in this version, or not Codex at all.
        throw session.hasStarted ? NotesFailure.unavailable : .needsUpdate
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
