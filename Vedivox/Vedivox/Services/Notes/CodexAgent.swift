import Foundation

/// Runs the Codex command line the user has installed and signed in. Vedivox
/// sees neither the login nor its tokens.
enum CodexAgent {
    static func ask(_ prompt: NotesPrompt, executable: URL, timeout: Duration = .seconds(300)) async throws -> String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        return try await AgentProcess.run(
            executable, arguments: ["app-server"], inherited: ["CODEX_HOME"], timeout: timeout
        ) { folder, chunks, stdin in
            let session = CodexSession(prompt: prompt, directory: folder.path, version: version)
            return try await converse(session, chunks: chunks, stdin: stdin)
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
}
