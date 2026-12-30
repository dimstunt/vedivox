import Foundation

/// What Settings → Agents gives to agents. The commands are named by their place inside this copy of the app,
/// so the text is right wherever the app is and whether or not anything links to them (`HELPERS` in the Makefile).
enum AgentSetup {
    static func mcpConfiguration(app: URL) throws -> String {
        let servers = ["mcpServers": ["vedivox": ["command": server(in: app).path]]]
        let json = try JSONSerialization.data(withJSONObject: servers, options: [.prettyPrinted, .withoutEscapingSlashes])
        return String(decoding: json, as: UTF8.self)
    }

    static func helpers(in app: URL) -> URL { app.appendingPathComponent("Contents/Helpers") }
    static func server(in app: URL) -> URL { helpers(in: app).appendingPathComponent("vedivox-mcp") }

    /// The plugin of the README, as arguments of `claude`. It holds the skills only, not the MCP server.
    static let skillsInstall = [
        ["plugin", "marketplace", "add", "dimstunt/vedivox"],
        ["plugin", "install", plugin],
    ]
    static let plugin = "vedivox@vedivox"
    /// Undoes both lines: the plugin goes with its marketplace, which has no other.
    static let skillsRemove = ["plugin", "marketplace", "remove", "vedivox"]
}
