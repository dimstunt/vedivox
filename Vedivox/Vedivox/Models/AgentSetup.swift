import Foundation

/// What Settings → Agents puts on the clipboard. The commands are named by their place inside this copy of the
/// app, so the text is right wherever the app is and whether or not anything links to them (`HELPERS` in the Makefile).
enum AgentSetup {
    static func mcpConfiguration(app: URL) throws -> String {
        let servers = ["mcpServers": ["vedivox": ["command": helper("vedivox-mcp", in: app)]]]
        let json = try JSONSerialization.data(withJSONObject: servers, options: [.prettyPrinted, .withoutEscapingSlashes])
        return String(decoding: json, as: UTF8.self)
    }

    /// For a shell: a path with a space or a quote in it stays one word.
    static func command(app: URL) -> String {
        let path = helper("vedivox", in: app)
        let isPlain = path.range(of: #"^[A-Za-z0-9/._-]+$"#, options: .regularExpression) != nil
        return isPlain ? path : "'" + path.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    /// The plugin of the README, for a terminal: Claude Code takes two pasted `/plugin` lines as one message.
    static let skillsInstall = """
    claude plugin marketplace add dimstunt/vedivox
    claude plugin install vedivox@vedivox
    """

    private static func helper(_ name: String, in app: URL) -> String {
        app.appendingPathComponent("Contents/Helpers/\(name)").path
    }
}
