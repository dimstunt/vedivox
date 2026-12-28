import Foundation

/// Whose command line writes the title and the summary. Off until the user has
/// agreed to what is sent.
enum NotesAgent: String {
    case off
    case codex
    case claude

    static let defaultsKey = "notesAgent"
    static var current: NotesAgent {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(NotesAgent.init(rawValue:)) ?? .off
    }

    var name: String { self == .claude ? "claude" : "Codex" }
    /// What the user runs, not a feature of Vedivox: in Settings `claude` goes by its command name.
    /// Who receives the text.
    var company: String { self == .claude ? "Anthropic" : "OpenAI" }
    var pathKey: String { "\(rawValue)Path" }

    /// The path chosen in Settings, else the usual places. An app opened from
    /// Finder does not get the terminal's PATH, and a login shell would run the
    /// user's profile to find it.
    func locate(
        chosen: String? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let fm = FileManager.default
        if let chosen = chosen ?? UserDefaults.standard.string(forKey: pathKey), !chosen.isEmpty {
            return fm.isExecutableFile(atPath: chosen) ? URL(fileURLWithPath: chosen) : nil
        }
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let nodes = ((try? fm.contentsOfDirectory(atPath: nvm.path)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        let folders = [".local/bin", ".volta/bin", ".bun/bin"].map { home.appendingPathComponent($0) }
            + ["/opt/homebrew/bin", "/usr/local/bin"].map { URL(fileURLWithPath: $0) }
            + nodes.map { nvm.appendingPathComponent("\($0)/bin") }
        return folders.map { $0.appendingPathComponent(rawValue) }.first { fm.isExecutableFile(atPath: $0.path) }
    }

    func ask(_ prompt: NotesPrompt, executable: URL) async throws -> String {
        switch self {
        case .off: throw NotesFailure.notInstalled
        case .codex: try await CodexAgent.ask(prompt, executable: executable)
        case .claude: try await ClaudeAgent.ask(prompt, executable: executable)
        }
    }
}

/// Why a meeting got no title and summary. The meeting itself is untouched.
enum NotesFailure: String, Error, Codable {
    case notInstalled, needsUpdate, notSignedIn, noKey, usageLimit
    case unavailable, timedOut, badAnswer, tooLong, noSpeech

    /// Every next meeting would fail the same way: the queue stops until
    /// «Retry» or the next launch.
    var stopsQueue: Bool {
        switch self {
        case .notInstalled, .needsUpdate, .notSignedIn, .noKey, .usageLimit: true
        default: false
        }
    }

    /// Only the reasons that stop the queue name the agent: they go when it changes.
    func message(_ agent: NotesAgent = .current) -> String {
        switch self {
        case .notInstalled: "The \(agent.rawValue) command was not found on this Mac"
        case .needsUpdate: "This version of \(agent.name) cannot run without tools; update it"
        case .notSignedIn where agent == .claude && ClaudeAgent.Access.current == .apiKey: "Anthropic did not accept the API key"
        case .noKey: "No Anthropic API key is set in Settings → Meetings"
        case .notSignedIn: "\(agent.name) is not signed in; run “\(agent == .claude ? "claude auth login" : "codex login")” in Terminal"
        case .usageLimit: "The usage limit of your \(agent.company) account is reached"
        case .unavailable: "The service could not be reached"
        case .timedOut: "No answer came in time"
        case .badAnswer: "The answer could not be used"
        case .tooLong: "The transcript is too long for one request"
        case .noSpeech: "There is nothing to send in this transcript"
        }
    }
}
