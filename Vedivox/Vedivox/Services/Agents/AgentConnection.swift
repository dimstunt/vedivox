import Accessibility
import AppKit

/// An agent that Settings → Agents connects in one click.
enum Agent: CaseIterable {
    case claudeCode, claude, codex

    var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .claude: "Claude"
        case .codex: "Codex"
        }
    }
}

/// A sentence for the user: what went wrong and what to do.
struct AgentFailure: Error, Equatable {
    let message: String
}

/// Adds the MCP server inside this copy of the app to the settings of an agent, and the `vedivox` command to
/// `~/.local/bin`. Claude Code and Codex change their settings themselves, through their own commands; the
/// Claude app has no such command, so its file is edited here. Another program's entry is never touched.
struct AgentConnection: Sendable {
    enum State {
        /// The agent is not on this Mac.
        case missing
        case absent
        /// Another path to our server, such as a copy of the app that has moved.
        case outdated
        case added
        /// The name `vedivox` belongs to a server that is not ours.
        case taken
    }

    var app = Bundle.main.bundleURL
    var home = FileManager.default.homeDirectoryForCurrentUser
    var environment = ProcessInfo.processInfo.environment
    /// Where commands are looked for.
    var folders = AgentCommand.folders(home: FileManager.default.homeDirectoryForCurrentUser)
    var codexPath = UserDefaults.standard.string(forKey: CodexAgent.pathKey)
    var hasClaudeApp: @Sendable () -> Bool = {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") != nil
    }
    /// Claude Code gives a download of the plugin two minutes.
    var timeout = Duration.seconds(150)

    private var server: URL { AgentSetup.server(in: app) }

    /// Why nothing may be added from this copy of the app: its path would stop working.
    var blocker: String? {
        // macOS opens a downloaded app from a random read-only folder until it is moved; a disk image is read-only too.
        // `volumeIsReadOnlyKey` says false even for the sealed system volume.
        var volume = statfs()
        let isReadOnly = statfs(app.path, &volume) == 0 && volume.f_flags & UInt32(MNT_RDONLY) != 0
        if isReadOnly || app.path.contains("/AppTranslocation/") {
            return "Vedivox is open from a disk image or a temporary folder, and agents would lose it. Quit it, move it to Applications and open it from there."
        }
        guard FileManager.default.isExecutableFile(atPath: server.path) else {
            return "This copy of Vedivox has no commands inside. Install Vedivox again."
        }
        return nil
    }

    // MARK: - Agents

    func state(of agent: Agent) async -> State {
        switch agent {
        case .claudeCode:
            guard executable(agent) != nil else { return .missing }
            let state = state(ofEntry: claudeCodeEntry)
            return state == .added && !hasSkills ? .absent : state
        case .claude:
            guard hasClaudeApp() else { return .missing }
            return state(ofEntry: Self.entry(in: claudeFile))
        case .codex:
            guard executable(agent) != nil else { return .missing }
            // An error is also the answer when there is no such server.
            guard let json = try? await run(agent, Self.codexGet, timeout: .seconds(15)),
                  let entry = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            else { return .absent }
            return state(ofEntry: entry["transport"])
        }
    }

    func add(_ agent: Agent) async throws {
        if let blocker { throw AgentFailure(message: blocker) }
        let before = await state(of: agent)
        switch before {
        case .added: return
        case .missing: throw AgentFailure(message: "\(agent.name) is not on this Mac.")
        case .taken:
            throw AgentFailure(message: "\(agent.name) already has another server named vedivox. Remove or rename it there, then try again.")
        case .absent, .outdated: break
        }
        switch agent {
        case .claudeCode:
            // `mcp add` refuses a name that is there.
            if before == .outdated { try await run(agent, ["mcp", "remove", "-s", "user", "vedivox"]) }
            if state(ofEntry: claudeCodeEntry) != .added {
                try await run(agent, ["mcp", "add", "-s", "user", "vedivox", "--", server.path])
            }
            if !hasSkills {
                do {
                    for arguments in AgentSetup.skillsInstall { try await run(agent, arguments) }
                } catch let failure as AgentFailure {
                    throw AgentFailure(message: "Claude Code can read your meetings now, but the Vedivox skills are not installed. \(failure.message)")
                }
            }
        case .claude:
            try editClaudeFile { servers in
                var entry = servers["vedivox"] as? [String: Any] ?? [:]
                entry["command"] = server.path
                servers["vedivox"] = entry
            }
        case .codex:
            try await run(agent, ["mcp", "add", "vedivox", "--", server.path])
        }
        guard await state(of: agent) == .added else {
            throw AgentFailure(message: "\(agent.name) did not keep the change. Check its settings and try again.")
        }
    }

    func remove(_ agent: Agent) async throws {
        guard await state(of: agent) == .added else { return }
        switch agent {
        case .claudeCode:
            // The skills first: if that fails, the tile still says Added and offers Remove.
            if hasPlugin { try await run(agent, AgentSetup.skillsRemove) }
            try await run(agent, ["mcp", "remove", "-s", "user", "vedivox"])
        case .claude: try editClaudeFile { $0["vedivox"] = nil }
        case .codex: try await run(agent, ["mcp", "remove", "vedivox"])
        }
    }

    private static let codexGet = ["mcp", "get", "vedivox", "--json"]

    private func executable(_ agent: Agent) -> URL? {
        guard agent == .codex else { return AgentCommand.find("claude", in: folders) }
        if let codexPath, !codexPath.isEmpty { return CodexAgent.locate(chosen: codexPath) }
        return AgentCommand.find("codex", in: folders)
    }

    @discardableResult
    private func run(_ agent: Agent, _ arguments: [String], timeout: Duration? = nil) async throws -> String {
        guard let executable = executable(agent) else { throw AgentFailure(message: "\(agent.name) is not on this Mac.") }
        var variables = AgentCommand.environment(
            for: executable, keeping: ["USER", "TMPDIR", "CODEX_HOME", "CLAUDE_CONFIG_DIR"], of: environment
        )
        variables["HOME"] = home.path
        do {
            return try await AgentCommand.run(executable, arguments, environment: variables, timeout: timeout ?? self.timeout)
        } catch AgentCommand.Failure.timedOut {
            throw AgentFailure(message: "\(agent.name) did not answer in time. Check your connection and try again.")
        } catch AgentCommand.Failure.failed(let printed) {
            // Reading the state of an agent without the server is not an error.
            if arguments != Self.codexGet { Log.error("\(agent.name) \(arguments.prefix(3).joined(separator: " ")): \(printed)") }
            throw AgentFailure(message: "\(agent.name) reported: \(Self.reason(in: printed)) Fix that and try again.")
        } catch {
            throw AgentFailure(message: "\(agent.name) could not be started. Check that it runs in the terminal, then try again.")
        }
    }

    /// The sentence that names the error; all of it goes to the log.
    static func reason(in printed: String) -> String {
        let lines = printed.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard var line = lines.first(where: { $0.contains("✘") }) ?? lines.first(where: { $0.lowercased().hasPrefix("error") }) ?? lines.last
        else { return "an error without an explanation." }
        if let mark = line.range(of: "✘") { line = line[mark.upperBound...].trimmingCharacters(in: .whitespaces) }
        // The first sentence: what follows is the output of git and the like.
        if let end = line.range(of: ". ") { line = String(line[..<end.lowerBound]) }
        if line.count > 160 { return line.prefix(160) + "…" }
        return line.hasSuffix(".") ? line : line + "."
    }

    // MARK: - What the settings say

    private func state(ofEntry entry: Any?) -> State {
        guard let entry else { return .absent }
        guard let command = (entry as? [String: Any])?["command"] as? String else { return .taken }
        let url = URL(fileURLWithPath: command)
        // A link to it, in ~/.local/bin or Homebrew's bin, is as good.
        if url.resolvingSymlinksInPath() == server.resolvingSymlinksInPath() { return .added }
        return url.lastPathComponent == server.lastPathComponent ? .outdated : .taken
    }

    private static func entry(in file: URL) -> Any? {
        (json(in: file)?["mcpServers"] as? [String: Any])?["vedivox"]
    }

    private static func json(in file: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private var claudeFolder: URL? {
        environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
    }

    private var claudeCodeEntry: Any? { Self.entry(in: (claudeFolder ?? home).appendingPathComponent(".claude.json")) }

    private var hasPlugin: Bool {
        let settings = Self.json(in: (claudeFolder ?? home.appendingPathComponent(".claude")).appendingPathComponent("settings.json"))
        return (settings?["enabledPlugins"] as? [String: Any])?["vedivox@vedivox"] as? Bool == true
    }

    /// As the plugin, or as the copies install.sh makes: with both, Claude Code would show each skill twice.
    private var hasSkills: Bool {
        let copy = (claudeFolder ?? home.appendingPathComponent(".claude")).appendingPathComponent("skills/vedivox/SKILL.md")
        return hasPlugin || FileManager.default.fileExists(atPath: copy.path)
    }

    // MARK: - The Claude app

    var claudeFile: URL { home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json") }

    /// Changes `mcpServers` and nothing else. A file that is not what it should be stays as it is.
    private func editClaudeFile(_ change: (inout [String: Any]) -> Void) throws {
        let fm = FileManager.default
        // The file itself when a link stands in its place.
        let file = claudeFile.resolvingSymlinksInPath()
        var root: [String: Any] = [:]
        var permissions: Any = 0o600
        // Does not follow a link: a broken one is there too, and then cannot be read.
        let exists = (try? fm.attributesOfItem(atPath: claudeFile.path)) != nil
        if exists {
            guard let json = Self.json(in: file), json["mcpServers"] == nil || json["mcpServers"] is [String: Any] else {
                throw AgentFailure(message: "Vedivox cannot read Claude\u{2019}s settings file and did not change it. In Claude, open Settings → Developer → Edit Config, correct the file and try again.")
            }
            root = json
            permissions = (try? fm.attributesOfItem(atPath: file.path))?[.posixPermissions] ?? permissions
        }
        var servers = root["mcpServers"] as? [String: Any] ?? [:]
        change(&servers)
        root["mcpServers"] = servers

        let new = file.deletingLastPathComponent().appendingPathComponent(".vedivox-\(UUID().uuidString).json")
        defer { try? fm.removeItem(at: new) }
        do {
            let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if exists {
                // Beside the link, not beside its target: that may be a folder the user shares.
                let copy = claudeFile.appendingPathExtension("vedivox-backup")
                try? fm.removeItem(at: copy)
                try fm.copyItem(at: file, to: copy)
            }
            // Private from the start: the file may hold keys.
            guard fm.createFile(atPath: new.path, contents: data, attributes: [.posixPermissions: permissions]),
                  rename(new.path, file.path) == 0
            else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            throw AgentFailure(message: "Vedivox could not write Claude\u{2019}s settings file: \(error.localizedDescription) Nothing was changed.")
        }
    }

    // MARK: - The vedivox command

    private var link: URL { home.appendingPathComponent(".local/bin/vedivox") }

    func commandState() async -> State {
        let command = AgentSetup.helpers(in: app).appendingPathComponent("vedivox").resolvingSymlinksInPath()
        if ([link.deletingLastPathComponent()] + folders).contains(where: {
            $0.appendingPathComponent("vedivox").resolvingSymlinksInPath() == command
        }) { return .added }
        let entry = CommandLineLinks.entry(at: link.path)
        if entry == .missing { return .absent }
        return CommandLineLinks.specs(helpers: AgentSetup.helpers(in: app)).contains {
            $0.name == "vedivox" && CommandLineLinks.shouldReplace(entry, with: $0)
        } ? .outdated : .taken
    }

    /// Returns what to tell the user.
    func installCommand() async throws -> String {
        if let blocker { throw AgentFailure(message: blocker) }
        let helpers = AgentSetup.helpers(in: app)
        let bin = link.deletingLastPathComponent()
        switch await commandState() {
        case .added, .missing: break
        case .taken:
            throw AgentFailure(message: "~/.local/bin/vedivox belongs to another program, and Vedivox left it as it is. Rename it and try again.")
        case .outdated: CommandLineLinks.repair(binDirectory: bin, helpers: helpers)
        case .absent:
            do {
                try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
                // Fails when something has taken the name meanwhile.
                try FileManager.default.createSymbolicLink(
                    atPath: link.path, withDestinationPath: helpers.appendingPathComponent("vedivox").path
                )
            } catch {
                throw AgentFailure(message: "Vedivox could not write to ~/.local/bin: \(error.localizedDescription)")
            }
        }
        guard await commandState() == .added else {
            throw AgentFailure(message: "Vedivox could not write to ~/.local/bin. Check that the folder is yours and try again.")
        }
        let advice = #"add this line to your shell's profile: export PATH="$HOME/.local/bin:$PATH""#
        switch await terminalFinds(bin) {
        case true?: return "The vedivox command is installed. Type vedivox --help in a terminal."
        case false?: return "The vedivox command is installed, but your terminal does not look in ~/.local/bin. To use it by name, \(advice)"
        case nil: return "The vedivox command is installed. If your terminal does not find it, \(advice)"
        }
    }

    /// Asks the user's own shell, started as a terminal starts it; nil when it does not say.
    private func terminalFinds(_ bin: URL) async -> Bool? {
        let shell = URL(fileURLWithPath: environment["SHELL"] ?? "/bin/zsh")
        var variables = environment.filter { ["USER", "TMPDIR", "LANG"].contains($0.key) }
        variables["HOME"] = home.path
        variables["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin"
        guard let printed = try? await AgentCommand.run(shell, ["-l", "-i", "-c", "printenv PATH"], environment: variables, timeout: .seconds(10))
        else { return nil }
        // The profile may print lines of its own.
        return printed.split(whereSeparator: \.isNewline).contains { $0.split(separator: ":").contains { $0 == bin.path } }
    }
}

/// The states behind Settings → Agents. Outlives the section: a command goes on when the user looks elsewhere,
/// and its tile is still busy on return.
@MainActor
@Observable
final class AgentConnections {
    /// Made anew for each action: the path of Codex may have been changed below. nil in snapshots: only what
    /// is set is drawn, and nothing on this Mac is read.
    private let connect: (() -> AgentConnection)?
    /// No value until the agent's settings have been read.
    var states: [Agent: AgentConnection.State] = [:]
    var busy: Set<Agent> = []
    var command: AgentConnection.State?
    var isInstallingCommand = false
    var blocker: String?
    var result: Result<String, AgentFailure>?
    var commandResult: Result<String, AgentFailure>?

    init(connect: (() -> AgentConnection)? = { AgentConnection() }) { self.connect = connect }

    func refresh() async {
        guard let connection = connect?() else { return }
        blocker = connection.blocker
        command = await connection.commandState()
        for agent in Agent.allCases {
            let state = await connection.state(of: agent)
            if !busy.contains(agent) { states[agent] = state }
        }
    }

    func add(_ agent: Agent) async {
        await change(agent, done: "Vedivox is added to \(agent.name). \(agent == .claude ? "Quit and reopen Claude." : "Start a new session to use it.")") {
            try await $0.add(agent)
        }
    }

    func remove(_ agent: Agent) async {
        await change(agent, done: "Vedivox is removed from \(agent.name).\(agent == .claude ? " Quit and reopen Claude." : "")") {
            try await $0.remove(agent)
        }
    }

    func installCommand() async {
        guard let connection = connect?(), !isInstallingCommand else { return }
        isInstallingCommand = true
        defer { isInstallingCommand = false }
        commandResult = nil
        let outcome = await Self.outcome { try await connection.installCommand() }
        command = await connection.commandState()
        commandResult = outcome
        announce(outcome)
    }

    private func change(_ agent: Agent, done: String, _ action: @escaping @Sendable (AgentConnection) async throws -> Void) async {
        guard let connection = connect?(), busy.insert(agent).inserted else { return }
        defer { busy.remove(agent) }
        result = nil
        let outcome = await Self.outcome {
            try await action(connection)
            return done
        }
        states[agent] = await connection.state(of: agent)
        result = outcome
        announce(outcome)
    }

    private nonisolated static func outcome(_ action: @Sendable () async throws -> String) async -> Result<String, AgentFailure> {
        do { return .success(try await action()) } catch {
            Log.error("Settings → Agents: \(error)")
            return .failure(error as? AgentFailure ?? AgentFailure(message: error.localizedDescription))
        }
    }

    private func announce(_ outcome: Result<String, AgentFailure>) {
        AccessibilityNotification.Announcement(outcome.text).post()
    }
}

extension Result where Success == String, Failure == AgentFailure {
    var text: String {
        switch self {
        case .success(let text): text
        case .failure(let failure): failure.message
        }
    }
}
