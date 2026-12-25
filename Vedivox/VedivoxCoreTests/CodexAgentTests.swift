import XCTest

/// The conversation with Codex and the process around it, against a stand-in
/// script: no Codex, no network.
final class CodexAgentTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("codex-agent-\(UUID().uuidString)")
    private let prompt = NotesPrompt(meeting: makeMeeting(), segments: [])

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: - Conversation

    private static let signedIn = #"{"id":2,"result":{"account":{"type":"chatgpt"},"requiresOpenaiAuth":true}}"#
    private static let isolated = #"{"id":3,"result":{"isolatedDynamicTools":true,"thread":{"id":"t1"}}}"#
    private static let answered = #"{"method":"item/completed","params":{"item":{"type":"agentMessage","text":"ok"}}}"#
    private static let completed = #"{"method":"turn/completed","params":{"turn":{"status":"completed"}}}"#

    private func session() -> CodexSession { CodexSession(prompt: prompt, directory: "/tmp", version: "1") }

    private func assertFails(_ lines: [String], _ expected: NotesFailure, line: UInt = #line) {
        var session = session()
        do {
            for text in lines { _ = try session.receive(Data(text.utf8)) }
            XCTFail("no failure", line: line)
        } catch { XCTAssertEqual(error as? NotesFailure, expected, line: line) }
    }

    func testTranscriptGoesOutOnlyAfterIsolationIsConfirmed() throws {
        var session = session()
        XCTAssertFalse(String(decoding: session.opening(), as: UTF8.self).contains("transcript"))
        guard case .send(let start) = try session.receive(Data(Self.signedIn.utf8)) else { return XCTFail("no thread") }
        let params = try XCTUnwrap((JSONSerialization.jsonObject(with: start) as? [String: Any])?["params"] as? [String: Any])
        XCTAssertEqual(params["isolatedDynamicTools"] as? Bool, true)
        XCTAssertEqual(params["ephemeral"] as? Bool, true)
        XCTAssertEqual((params["dynamicTools"] as? [Any])?.count, 0)
        XCTAssertEqual((params["environments"] as? [Any])?.count, 0)
        XCTAssertFalse(String(decoding: start, as: UTF8.self).contains("Meeting on"))

        guard case .send(let turn) = try session.receive(Data(Self.isolated.utf8)) else { return XCTFail("no turn") }
        XCTAssertTrue(String(decoding: turn, as: UTF8.self).contains("Meeting on"))
        XCTAssertEqual(try session.receive(Data(Self.answered.utf8)), .wait)
        XCTAssertEqual(try session.receive(Data(Self.completed.utf8)), .finished("ok"))
    }

    func testAnythingButAnIsolatedThreadIsRefused() {
        assertFails([#"{"id":3,"result":{"thread":{"id":"t1"}}}"#], .needsUpdate)
        assertFails([#"{"id":3,"result":{"isolatedDynamicTools":false,"thread":{"id":"t1"}}}"#], .needsUpdate)
        assertFails([#"{"id":3,"error":{"code":-32600}}"#], .needsUpdate)
        assertFails([#"{"method":"item/started","params":{"item":{"type":"commandExecution"}}}"#], .needsUpdate)
        assertFails([#"{"id":0,"method":"item/commandExecution/requestApproval","params":{}}"#], .needsUpdate)
    }

    func testFailuresAreNamed() {
        assertFails([#"{"id":2,"result":{"account":null,"requiresOpenaiAuth":true}}"#], .notSignedIn)
        func turn(_ info: String) -> String {
            #"{"method":"turn/completed","params":{"turn":{"status":"failed","error":{"message":"x","codexErrorInfo":\#(info)}}}}"#
        }
        assertFails([turn(#""unauthorized""#)], .notSignedIn)
        assertFails([turn(#""usageLimitExceeded""#)], .usageLimit)
        assertFails([turn(#"{"httpConnectionFailed":{"httpStatusCode":null}}"#)], .unavailable)
        assertFails([turn(#""badRequest""#)], .badAnswer)
        assertFails([turn("null")], .badAnswer)
        assertFails([Self.completed], .badAnswer)
        assertFails(Array(repeating: #"{"method":"error","params":{"willRetry":true}}"#, count: 13), .unavailable)
    }

    // MARK: - Process

    private func codex(_ script: String) throws -> URL {
        let url = folder.appendingPathComponent("codex")
        try ("#!/bin/sh\n" + script).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func failure(_ script: String, timeout: Duration = .seconds(20)) async throws -> NotesFailure? {
        do {
            _ = try await CodexAgent.ask(prompt, executable: codex(script), timeout: timeout)
            return nil
        } catch { return error as? NotesFailure }
    }

    func testAsksTheProcess() async throws {
        let script = """
            read a; read b; read c
            echo '{"id":1,"result":{}}'
            echo '\(Self.signedIn)'
            read thread
            echo '\(Self.isolated)'
            read turn
            [ "$(ls -A)" = "" ] || exit 1
            env > "\(folder.path)/env"
            echo '{"method":"item/completed","params":{"item":{"type":"agentMessage","text":"a\u{2028}b"}}}'
            echo '\(Self.completed)'
            exec sleep 60
            """
        let answer = try await CodexAgent.ask(prompt, executable: codex(script))
        XCTAssertEqual(answer, "a\u{2028}b")
        let names = try String(contentsOf: folder.appendingPathComponent("env"), encoding: .utf8)
            .split(separator: "\n").compactMap { $0.split(separator: "=").first.map(String.init) }
        XCTAssertTrue(Set(names).isSubset(of: ["PATH", "HOME", "USER", "TMPDIR", "CODEX_HOME", "PWD", "SHLVL", "_", "OLDPWD", "__CF_USER_TEXT_ENCODING"]), "\(names)")
    }

    func testProcessThatQuitsOrIsNotCodex() async throws {
        let old = try await failure("exit 2")
        XCTAssertEqual(old, .needsUpdate)
        let died = try await failure(#"read a; echo '{"id":1,"result":{}}'; exit 1"#)
        XCTAssertEqual(died, .unavailable)
        do {
            _ = try await CodexAgent.ask(prompt, executable: folder.appendingPathComponent("missing"))
            XCTFail("no failure")
        } catch { XCTAssertEqual(error as? NotesFailure, .notInstalled) }
    }

    func testTimeoutAndCancelStopTheProcess() async throws {
        let pid = folder.appendingPathComponent("pid")
        let script = "echo $$ > '\(pid.path)'; exec sleep 60"
        func processIsGone() async throws -> Bool {
            let id = try XCTUnwrap(Int32(String(contentsOf: pid, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
            for _ in 0 ..< 50 where kill(id, 0) == 0 { try await Task.sleep(for: .milliseconds(100)) }
            return kill(id, 0) != 0
        }
        let late = try await failure(script, timeout: .seconds(5))
        XCTAssertEqual(late, .timedOut)
        var gone = try await processIsGone()
        XCTAssertTrue(gone)

        try FileManager.default.removeItem(at: pid)
        let executable = try codex(script)
        let task = Task { [prompt] in try await CodexAgent.ask(prompt, executable: executable) }
        // On a busy Mac the script may start late.
        for _ in 0 ..< 200 where !FileManager.default.fileExists(atPath: pid.path) { try await Task.sleep(for: .milliseconds(100)) }
        task.cancel()
        _ = await task.result
        gone = try await processIsGone()
        XCTAssertTrue(gone)
    }

    func testLocatesTheChosenPathThenTheUsualPlaces() throws {
        let executable = try codex("")
        XCTAssertEqual(NotesAgent.codex.locate(chosen: executable.path, home: folder), executable)
        XCTAssertNil(NotesAgent.codex.locate(chosen: "/missing/codex", home: folder), "a wrong choice is reported, not replaced")

        let bin = folder.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: executable, to: bin.appendingPathComponent("codex"))
        XCTAssertEqual(NotesAgent.codex.locate(chosen: nil, home: folder)?.path, bin.appendingPathComponent("codex").path)
    }
}
