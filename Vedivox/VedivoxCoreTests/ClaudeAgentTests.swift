import XCTest

/// What Claude Code is started with and how its answer is read, against a
/// stand-in script: no Claude Code, no network.
final class ClaudeAgentTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("claude-agent-\(UUID().uuidString)")

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private static let started = #"{"type":"system","subtype":"init","tools":["StructuredOutput"],"mcp_servers":[]}"#
    private static let startedWithKey = started.dropLast() + #","apiKeySource":"ANTHROPIC_API_KEY"}"#
    private static let answered = #"{"type":"result","is_error":false,"structured_output":{"title":"T"}}"#
    private static func failed(_ error: String) -> [String] {
        [started, #"{"type":"assistant","error":"\#(error)","message":{"content":[{"type":"text","text":"x"}]}}"#,
         #"{"type":"result","subtype":"success","is_error":true,"result":"x"}"#]
    }

    private func assertFails(_ lines: [String], _ expected: NotesFailure, line: UInt = #line) {
        XCTAssertThrowsError(try ClaudeAgent.answer(in: Data(lines.joined(separator: "\n").utf8), withKey: false), line: line) {
            XCTAssertEqual($0 as? NotesFailure, expected, line: line)
        }
    }

    func testRunWithAnythingButTheAnswerToolIsRefused() throws {
        XCTAssertEqual(try ClaudeAgent.answer(in: Data("\(Self.started)\n\(Self.answered)\n".utf8), withKey: false), #"{"title":"T"}"#)
        assertFails([], .needsUpdate)
        assertFails([Self.answered], .needsUpdate)
        assertFails([#"{"type":"system","subtype":"init","tools":["Bash"],"mcp_servers":[]}"#, Self.answered], .needsUpdate)
        assertFails([#"{"type":"system","subtype":"init","tools":[],"mcp_servers":[{"name":"x"}]}"#, Self.answered], .needsUpdate)
        assertFails([#"{"type":"system","subtype":"init"}"#, Self.answered], .needsUpdate)
        let call = #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash"}]}}"#
        assertFails([Self.started, call, Self.answered], .badAnswer)
    }

    func testKeyIsNotSilentlyReplacedByTheSubscription() throws {
        let other = Data("\(Self.started)\n\(Self.answered)".utf8)
        XCTAssertThrowsError(try ClaudeAgent.answer(in: other, withKey: true))
        let own = Data("\(Self.startedWithKey)\n\(Self.answered)".utf8)
        XCTAssertEqual(try ClaudeAgent.answer(in: own, withKey: true), #"{"title":"T"}"#)
    }

    func testFailuresAreNamed() {
        assertFails(Self.failed("authentication_failed"), .notSignedIn)
        assertFails(Self.failed("rate_limit"), .usageLimit)
        assertFails(Self.failed("server_error"), .unavailable)
        assertFails(Self.failed("invalid_request"), .badAnswer)
        assertFails([Self.started], .unavailable)
        assertFails([Self.started, #"{"type":"result","is_error":false,"result":"plain text"}"#], .badAnswer)
    }

    func testTranscriptGoesThroughStdinWithoutFileMentions() async throws {
        let executable = folder.appendingPathComponent("claude")
        try """
            #!/bin/sh
            [ "$(ls -A)" = "" ] || exit 1
            printf '%s\\n' "$@" > "\(folder.path)/args"
            env > "\(folder.path)/env"
            cat > "\(folder.path)/stdin"
            echo '\(Self.startedWithKey)'
            echo '\(Self.answered)'
            """.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        // Longer than a pipe holds.
        let line = "Look at @~/notes.txt " + String(repeating: "word ", count: 30_000)
        let prompt = NotesPrompt(meeting: makeMeeting(), segments: [
            TranscriptSegment(id: 1, meetingId: "m", speakerLabel: "A", source: .mic, startTime: 0, endTime: 5, text: line),
        ])
        let answer = try await ClaudeAgent.ask(prompt, executable: executable, key: "test-key")
        XCTAssertEqual(answer, #"{"title":"T"}"#)

        func written(_ name: String) throws -> String {
            try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
        }
        let sent = try written("stdin")
        XCTAssertGreaterThan(sent.count, 150_000)
        XCTAssertTrue(sent.contains("@ ~/notes.txt"))
        XCTAssertFalse(sent.contains("@~"))
        let arguments = try written("args")
        XCTAssertFalse(arguments.contains("notes.txt"))
        XCTAssertTrue(arguments.contains("--safe-mode\n--tools\n\n--strict-mcp-config\n--setting-sources\n\n"))
        XCTAssertFalse(arguments.contains("test-key"))
        XCTAssertTrue(try written("env").contains("CLAUDE_CODE_DISABLE_ATTACHMENTS=1"))
        XCTAssertTrue(try written("env").contains("ANTHROPIC_API_KEY=test-key"))
    }

    func testVersionThatDoesNotKnowAFlag() async throws {
        let executable = folder.appendingPathComponent("claude")
        try "#!/bin/sh\necho \"error: unknown option\" >&2; exit 1\n".write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        do {
            _ = try await ClaudeAgent.ask(NotesPrompt(meeting: makeMeeting(), segments: []), executable: executable, key: nil)
            XCTFail("no failure")
        } catch { XCTAssertEqual(error as? NotesFailure, .needsUpdate) }
    }
}
