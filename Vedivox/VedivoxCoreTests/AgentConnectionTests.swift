import XCTest

/// Settings → Agents against a made-up home folder and stand-in commands: no agent of this Mac is asked or changed.
final class AgentConnectionTests: XCTestCase {
    private let fm = FileManager.default
    private var home: URL!
    /// A space and a quote in the path, as in a folder the user has named.
    private var app: URL { home.appendingPathComponent("Bob's Apps/Vedivox.app") }
    private var server: String { app.appendingPathComponent("Contents/Helpers/vedivox-mcp").path }
    private var bin: URL { home.appendingPathComponent(".local/bin") }

    override func setUpWithError() throws {
        home = fm.temporaryDirectory.appendingPathComponent("agents-\(UUID().uuidString)").resolvingSymlinksInPath()
        try script("exit 0", at: app.appendingPathComponent("Contents/Helpers/vedivox-mcp"))
        try script("exit 0", at: app.appendingPathComponent("Contents/Helpers/vedivox"))
    }

    override func tearDownWithError() throws { try fm.removeItem(at: home) }

    private var connection: AgentConnection {
        AgentConnection(
            app: app, home: home, environment: ["SHELL": home.appendingPathComponent("shell").path],
            folders: [bin], codexPath: "", hasClaudeApp: { true }, timeout: .seconds(20)
        )
    }

    private func script(_ text: String, at url: URL) throws {
        try write("#!/bin/sh\n\(text)\n", to: url)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func write(_ text: String, to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func json(_ url: URL) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary)
    }

    private func assertFails(
        _ part: String, line: UInt = #line, _ action: () async throws -> Void
    ) async {
        do {
            try await action()
            XCTFail("no failure", line: line)
        } catch {
            let message = (error as? AgentFailure)?.message ?? "\(error)"
            XCTAssertFalse(message.contains("made-up-key"), "the message goes to the log", line: line)
            XCTAssertTrue(message.contains(part), message, line: line)
        }
    }

    // MARK: - The Claude app

    private let others = #"{"theme":"dark","scale":1.5,"on":true,"mcpServers":{"notes":{"command":"npx","args":["a/b"],"env":{"KEY":"x"}},"vox":{"command":"/opt/player/vox"}}}"# // rename:keep

    func testClaudeKeepsEverythingElseAndRemoveTakesOnlyOurs() async throws {
        let file = connection.claudeFile
        try write(others, to: file)
        try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)
        let before = try json(file)
        let absent = await connection.state(of: .claude)
        XCTAssertEqual(absent, .absent)

        try await connection.add(.claude)
        let added = await connection.state(of: .claude)
        XCTAssertEqual(added, .added)
        let servers = try XCTUnwrap(json(file)["mcpServers"] as? [String: NSDictionary])
        XCTAssertEqual(servers["vedivox"], ["command": server])
        XCTAssertEqual(servers.count, 3)
        XCTAssertEqual(try fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o640)
        let copy = file.appendingPathExtension("vedivox-backup")
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), others)
        XCTAssertEqual(try fm.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int, 0o640)

        let once = try Data(contentsOf: file)
        try await connection.add(.claude)
        XCTAssertEqual(try Data(contentsOf: file), once)

        try await connection.remove(.claude)
        XCTAssertEqual(try json(file), before)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).count, 2, "no leftovers")
    }

    func testClaudeWithoutASettingsFileGetsAPrivateOne() async throws {
        try await connection.add(.claude)
        XCTAssertEqual(try json(connection.claudeFile), ["mcpServers": ["vedivox": ["command": server]]])
        XCTAssertEqual(try fm.attributesOfItem(atPath: connection.claudeFile.path)[.posixPermissions] as? Int, 0o600)
    }

    func testClaudeFileThatIsNotWhatItShouldBeIsNotTouched() async throws {
        let file = connection.claudeFile
        for text in ["{ \"theme\": ", "[]", "", #"{"mcpServers":[]}"#] {
            try write(text, to: file)
            await assertFails("did not change it") { try await connection.add(.claude) }
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), text)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).count, 1)
    }

    func testClaudeFileBehindALinkStaysALink() async throws {
        let file = connection.claudeFile
        let real = home.appendingPathComponent("dotfiles/claude.json")
        try write(others, to: real)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: file, withDestinationURL: real)
        try await connection.add(.claude)
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: file.path), real.path)
        let state = await connection.state(of: .claude)
        XCTAssertEqual(state, .added)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: real.deletingLastPathComponent().path), ["claude.json"])

        try fm.removeItem(at: real)
        await assertFails("did not change it") { try await connection.add(.claude) }
        XCTAssertFalse(fm.fileExists(atPath: real.path))
    }

    func testClaudeOldPathIsUpdatedAndAnotherServerIsLeftAlone() async throws {
        let file = connection.claudeFile
        try write(#"{"mcpServers":{"vedivox":{"command":"/Old/Vedivox.app/Contents/Helpers/vedivox-mcp","env":{"A":"b"}}}}"#, to: file)
        let outdated = await connection.state(of: .claude)
        XCTAssertEqual(outdated, .outdated)
        try await connection.add(.claude)
        XCTAssertEqual(try json(file), ["mcpServers": ["vedivox": ["command": server, "env": ["A": "b"]]]])

        let foreign = #"{"mcpServers":{"vedivox":{"command":"ssh","args":["host"]}}}"#
        try write(foreign, to: file)
        let taken = await connection.state(of: .claude)
        XCTAssertEqual(taken, .taken)
        await assertFails("another server named vedivox") { try await connection.add(.claude) }
        try await connection.remove(.claude)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), foreign)
    }

    // MARK: - Claude Code and Codex

    /// Writes down each argument on its own line, and changes the settings as Claude Code does.
    private func installClaude(plugin: String = "") throws {
        try script("""
        printf '%s\\n' "$@" -- >> "$HOME/calls"
        case "$1 $2" in
          "mcp add") [ -e "$HOME/.claude.json" ] && { echo "already exists" >&2; exit 1; }
            printf '{"mcpServers":{"%s":{"type":"stdio","command":"%s"}}}' "$5" "$7" > "$HOME/.claude.json" ;;
          "mcp remove") rm "$HOME/.claude.json" ;;
          "plugin install") \(plugin.isEmpty ? ":" : plugin)
            mkdir -p "$HOME/.claude"; echo '{"enabledPlugins":{"vedivox@vedivox":true}}' > "$HOME/.claude/settings.json" ;;
          "plugin marketplace") [ "$3" = remove ] && echo '{}' > "$HOME/.claude/settings.json"; : ;;
        esac
        """, at: bin.appendingPathComponent("claude"))
    }

    private var calls: String { (try? String(contentsOf: home.appendingPathComponent("calls"), encoding: .utf8)) ?? "" }

    func testClaudeCodeNeedsTheServerAndTheSkills() async throws {
        try installClaude(plugin: #"[ -e "$HOME/online" ] || { echo "Installing…✘ Failed to install: no network. HTTPS: fatal"; exit 1; }"#)
        await assertFails("skills are not installed. Claude Code reported: Failed to install: no network.") {
            try await connection.add(.claudeCode)
        }
        let half = await connection.state(of: .claudeCode)
        XCTAssertEqual(half, .partial)

        // Remove takes the half that is there.
        try await connection.remove(.claudeCode)
        let none = await connection.state(of: .claudeCode)
        XCTAssertEqual(none, .absent)
        XCTAssertFalse(calls.contains("marketplace\nremove"), calls)
        await assertFails("skills are not installed") { try await connection.add(.claudeCode) }

        try fm.removeItem(at: home.appendingPathComponent("calls"))
        try write("", to: home.appendingPathComponent("online"))
        try await connection.add(.claudeCode)
        let added = await connection.state(of: .claudeCode)
        XCTAssertEqual(added, .added)
        XCTAssertFalse(calls.contains("mcp\n"), "the half that is there is not repeated: \(calls)")

        try await connection.remove(.claudeCode)
        let removed = await connection.state(of: .claudeCode)
        XCTAssertEqual(removed, .absent)
        XCTAssertTrue(calls.hasSuffix("plugin\nmarketplace\nremove\nvedivox\n--\nmcp\nremove\n-s\nuser\nvedivox\n--\n"), calls)
    }

    func testSkillsFromAnotherMarketplaceCountAndStay() async throws {
        try installClaude()
        let settings = home.appendingPathComponent(".claude/settings.json")
        let theirs = #"{"enabledPlugins":{"vedivox@team":true,"vedivox@old":false,"notes@team":true}}"#
        try write(theirs, to: settings)
        try await connection.add(.claudeCode)
        let added = await connection.state(of: .claudeCode)
        XCTAssertEqual(added, .added)
        XCTAssertEqual(calls, "mcp\nadd\n-s\nuser\nvedivox\n--\n\(server)\n--\n")

        let stays = try await connection.remove(.claudeCode)
        XCTAssertEqual(stays, "Its Vedivox skills stay, because they were installed separately: plugin vedivox@team.")
        XCTAssertFalse(calls.contains("plugin"), calls)
        XCTAssertEqual(try String(contentsOf: settings, encoding: .utf8), theirs)

        // Off is not installed.
        try write(#"{"enabledPlugins":{"vedivox@team":false}}"#, to: settings)
        try write("{\"mcpServers\":{\"vedivox\":{\"command\":\"\(server)\"}}}", to: home.appendingPathComponent(".claude.json"))
        let half = await connection.state(of: .claudeCode)
        XCTAssertEqual(half, .partial)
    }

    func testClaudeCodeWithAnOldPathAndCopiedSkills() async throws {
        try installClaude()
        try write(#"{"mcpServers":{"vedivox":{"command":"/Old/Vedivox.app/Contents/Helpers/vedivox-mcp"}}}"#, to: home.appendingPathComponent(".claude.json"))
        try write("", to: home.appendingPathComponent(".claude/skills/vedivox/SKILL.md"))
        let outdated = await connection.state(of: .claudeCode)
        XCTAssertEqual(outdated, .outdated)
        try await connection.add(.claudeCode)
        let added = await connection.state(of: .claudeCode)
        XCTAssertEqual(added, .added)
        XCTAssertFalse(calls.contains("plugin"), "a second set of the same skills")
    }

    /// ~/.local/bin/vedivox-mcp, as an earlier setup may have written it.
    func testALinkToTheServerCountsAsTheServer() async throws {
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        let link = bin.appendingPathComponent("vedivox-mcp").path
        try fm.createSymbolicLink(atPath: link, withDestinationPath: server)
        try write("{\"mcpServers\":{\"vedivox\":{\"command\":\"\(link)\"}}}", to: connection.claudeFile)
        let state = await connection.state(of: .claude)
        XCTAssertEqual(state, .added)
    }

    /// Keeps each server in a file of its name, and answers as Codex does.
    private func installCodex(list: String = "") throws {
        try fm.createDirectory(at: home.appendingPathComponent("servers"), withIntermediateDirectories: true)
        try script("""
        echo "WARNING: {noise}" >&2
        printf '%s ' "$@" >> "$HOME/calls"
        cd "$HOME/servers"
        case "$2" in
          add) printf '%s' "$5" > "$3" ;;
          remove) rm "$3" ;;
          list) \(list.isEmpty ? ":" : list)
            printf '['; comma=
            for name in *; do
              [ -e "$name" ] || continue
              printf '%s{"name":"%s","transport":{"type":"stdio","command":"%s"}}' "$comma" "$name" "$(cat "$name")"; comma=,
            done
            printf ']' ;;
        esac
        """, at: bin.appendingPathComponent("codex"))
    }

    private func codexServers() throws -> [String: String] {
        let folder = home.appendingPathComponent("servers")
        return try fm.contentsOfDirectory(atPath: folder.path).reduce(into: [:]) {
            $0[$1] = try String(contentsOf: folder.appendingPathComponent($1), encoding: .utf8)
        }
    }

    func testCodex() async throws {
        let missing = await connection.state(of: .codex)
        XCTAssertEqual(missing, .missing)
        try installCodex()
        let absent = await connection.state(of: .codex)
        XCTAssertEqual(absent, .absent)
        try write("/Old/vedivox-mcp", to: home.appendingPathComponent("servers/vedivox"))
        try write("npx", to: home.appendingPathComponent("servers/notes"))
        let outdated = await connection.state(of: .codex)
        XCTAssertEqual(outdated, .outdated)
        try await connection.add(.codex)
        XCTAssertEqual(try codexServers(), ["vedivox": server, "notes": "npx"])
        try await connection.remove(.codex)
        XCTAssertEqual(try codexServers(), ["notes": "npx"])
        let removed = await connection.state(of: .codex)
        XCTAssertEqual(removed, .absent)
    }

    /// No answer is not "no such server": `codex mcp add` would replace what is there.
    func testNothingIsAddedToCodexThatDoesNotSayWhatItHas() async throws {
        for (list, message) in [
            ("sleep 60", "did not answer in time"),
            ("echo 'Error: bad line: KEY = made-up-key' >&2; exit 1", "could not read its settings"),
            ("echo 'no servers'; exit 0", "could not read the list"),
        ] {
            try installCodex(list: list)
            try write("ssh", to: home.appendingPathComponent("servers/vedivox"))
            var connection = connection
            connection.listTimeout = .seconds(1)
            let state = await connection.state(of: .codex)
            XCTAssertEqual(state, .unknown, list)
            await assertFails(message) { [connection] in try await connection.add(.codex) }
            await assertFails(message) { [connection] in try await connection.remove(.codex) }
            XCTAssertEqual(try codexServers(), ["vedivox": "ssh"], list)
        }
        // Executable, but not a program: it cannot be started.
        let codex = bin.appendingPathComponent("codex")
        try write("", to: codex)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codex.path)
        try Data([0xCF, 0xFA, 0xED, 0xFE]).write(to: codex)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: codex.path)
        await assertFails("Codex") { try await connection.add(.codex) }
        XCTAssertEqual(try codexServers(), ["vedivox": "ssh"])
        XCTAssertFalse(calls.contains("mcp add"), calls)
    }

    // MARK: - The name from before the rename

    func testTheOldNameCountsAndIsUpdatedInPlace() async throws {
        let old = LegacyNames.mcpServer, gone = "/Old/Vox.app/Contents/Helpers/vox-mcp" // rename:keep
        let entry = "{\"mcpServers\":{\"\(old)\":{\"command\":\"\(gone)\"}}}"
        try write(entry, to: connection.claudeFile)
        try write(entry, to: home.appendingPathComponent(".claude.json"))
        try write("", to: home.appendingPathComponent(".claude/skills/vedivox/SKILL.md"))
        try installClaude()
        try installCodex()
        try write(gone, to: home.appendingPathComponent("servers/\(old)"))

        for agent in Agent.allCases {
            let outdated = await connection.state(of: agent)
            XCTAssertEqual(outdated, .outdated, agent.name)
            try await connection.add(agent)
            let added = await connection.state(of: agent)
            XCTAssertEqual(added, .added, agent.name)
        }
        XCTAssertEqual(try json(connection.claudeFile), ["mcpServers": [old: ["command": server]]])
        XCTAssertEqual(try json(home.appendingPathComponent(".claude.json")), ["mcpServers": [old: ["type": "stdio", "command": server]]])
        XCTAssertEqual(try codexServers(), [old: server])

        for agent in Agent.allCases {
            try await connection.remove(agent)
            let removed = await connection.state(of: agent)
            XCTAssertEqual(removed, .absent, agent.name)
        }
        XCTAssertEqual(try json(connection.claudeFile), ["mcpServers": [:] as NSDictionary])
        XCTAssertEqual(try codexServers(), [:])
    }

    func testAnotherProgramUnderTheOldNameIsLeftAlone() async throws {
        let theirs = home.appendingPathComponent("theirs/vox-mcp") // rename:keep
        try script("echo another program", at: theirs)
        let old = LegacyNames.mcpServer
        try write("{\"mcpServers\":{\"\(old)\":{\"command\":\"\(theirs.path)\"}}}", to: connection.claudeFile)
        let before = try json(connection.claudeFile)
        let absent = await connection.state(of: .claude)
        XCTAssertEqual(absent, .absent)
        try await connection.add(.claude)
        try await connection.remove(.claude)
        XCTAssertEqual(try json(connection.claudeFile), before)

        // A build of ours from then is ours.
        try script("# vox://meeting/", at: theirs) // rename:keep
        let outdated = await connection.state(of: .claude)
        XCTAssertEqual(outdated, .outdated)
    }

    func testAHungCommandIsStopped() async throws {
        try script("sleep 60", at: bin.appendingPathComponent("claude"))
        var connection = connection
        connection.timeout = .seconds(1)
        let start = ContinuousClock.now
        await assertFails("did not answer in time") { [connection] in try await connection.add(.claudeCode) }
        XCTAssertLessThan(start.duration(to: .now), .seconds(20))
    }

    @MainActor
    func testABusyTileDoesNotStartTwice() async throws {
        try installClaude()
        try script("sleep 1\n" + String(contentsOf: bin.appendingPathComponent("claude"), encoding: .utf8), at: bin.appendingPathComponent("claude"))
        let connection = connection
        let agents = AgentConnections { connection }
        async let first: Void = agents.add(.claudeCode)
        async let second: Void = agents.add(.claudeCode)
        _ = await (first, second)
        XCTAssertEqual(calls.components(separatedBy: "mcp\nadd\n").count, 2)
        XCTAssertEqual(agents.states[.claudeCode], .added)
        XCTAssertEqual(agents.result, .success("Vedivox is added to Claude Code. Start a new session to use it."))
        XCTAssertTrue(agents.busy.isEmpty)
    }

    func testNothingIsAddedFromAPlaceThatWillBeGone() async {
        var connection = connection
        XCTAssertNil(connection.blocker)
        connection.app = URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/1/d/Vedivox.app")
        await assertFails("move it to Applications") { [connection] in try await connection.add(.claude) }
        // The system volume is read-only, as a disk image is.
        connection.app = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        await assertFails("move it to Applications") { [connection] in _ = try await connection.installCommand() }
        XCTAssertFalse(fm.fileExists(atPath: connection.claudeFile.path))
    }

    // MARK: - The vedivox command

    func testCommandIsLinkedAndTheTerminalAsked() async throws {
        try script("echo welcome; echo /usr/bin:/bin", at: home.appendingPathComponent("shell"))
        let absent = await connection.commandState()
        XCTAssertEqual(absent, .absent)
        let advice = try await connection.installCommand()
        XCTAssertTrue(advice.contains("does not look in ~/.local/bin"), advice)
        let link = bin.appendingPathComponent("vedivox").path
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: link), app.path + "/Contents/Helpers/vedivox")
        let added = await connection.commandState()
        XCTAssertEqual(added, .added)

        try script("echo '\(bin.path):/usr/bin'", at: home.appendingPathComponent("shell"))
        let found = try await connection.installCommand()
        XCTAssertTrue(found.contains("vedivox --help"), found)
    }

    func testCommandOfAnotherProgramStays() async throws {
        let link = bin.appendingPathComponent("vedivox")
        try write("someone else's", to: link)
        await assertFails("another program") { _ = try await connection.installCommand() }
        XCTAssertEqual(try String(contentsOf: link, encoding: .utf8), "someone else's")

        try fm.removeItem(at: link)
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "/elsewhere/vedivox")
        await assertFails("another program") { _ = try await connection.installCommand() }
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: link.path), "/elsewhere/vedivox")

        try fm.removeItem(at: link)
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "/Old/Vedivox.app/Contents/Helpers/vedivox")
        let outdated = await connection.commandState()
        XCTAssertEqual(outdated, .outdated)
        _ = try await connection.installCommand()
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: link.path), app.path + "/Contents/Helpers/vedivox")
    }
}
