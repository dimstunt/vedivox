import Foundation

/// Runs the Claude Code command line the user has installed and signed in.
enum ClaudeAgent {
    /// How `claude` signs in. The key unless the user chose otherwise: Anthropic
    /// does not expressly allow a subscription inside other apps.
    enum Access: String {
        case apiKey, ownSignIn

        static let defaultsKey = "claudeAccess"
        static var current: Access {
            UserDefaults.standard.string(forKey: defaultsKey).flatMap(Access.init(rawValue:)) ?? .apiKey
        }
    }

    /// The one tool left: how Claude Code returns an answer by a schema.
    private static let answerTool = "StructuredOutput"

    /// Nothing but an answer. A version that lacks one of these flags quits on
    /// it before it sends anything.
    private static let isolation = [
        "--safe-mode", "--tools", "", "--strict-mcp-config", "--setting-sources", "",
        "--permission-prompts", "none", "--no-session-persistence",
    ]

    static func ask(_ prompt: NotesPrompt, executable: URL) async throws -> String {
        guard Access.current == .apiKey else { return try await ask(prompt, executable: executable, key: nil) }
        guard let key = AnthropicKey.load() else { throw NotesFailure.noKey }
        return try await ask(prompt, executable: executable, key: key)
    }

    /// Without a key `claude` uses the login the user made in it.
    static func ask(
        _ prompt: NotesPrompt, executable: URL, key: String?, timeout: Duration = .seconds(300)
    ) async throws -> String {
        // Other processes can read arguments: the transcript is not among them.
        let arguments = ["-p"] + isolation + [
            "--system-prompt", prompt.instructions, "--json-schema", NotesPrompt.schema,
            "--output-format", "stream-json", "--verbose",
        ]
        return try await AgentProcess.run(
            executable, arguments: arguments, inherited: ["CLAUDE_CONFIG_DIR"],
            extra: (key.map { ["ANTHROPIC_API_KEY": $0] } ?? [:]).merging([
                // Without it «@path» said in a meeting puts that file into the request, tools or no tools.
                "CLAUDE_CODE_DISABLE_ATTACHMENTS": "1",
                "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
                "ENABLE_CLAUDEAI_MCP_SERVERS": "false",
                "CLAUDE_CODE_MAX_RETRIES": "2",
            ]) { $1 },
            timeout: timeout
        ) { _, chunks, stdin in
            // The same guard again, for a version that would drop the variable.
            let text = prompt.text.replacingOccurrences(of: "@", with: "@ ")
            // A broken pipe: it has quit, and its output says why.
            try? stdin.write(contentsOf: Data(text.utf8))
            try? stdin.close()
            var output = Data()
            for await chunk in chunks { output.append(chunk) }
            try Task.checkCancellation()
            return try answer(in: output, withKey: key != nil)
        }
    }

    /// The events of one run, a JSON object per line.
    static func answer(in output: Data, withKey: Bool) throws -> String {
        var started = false
        var failure: NotesFailure?
        for line in output.split(separator: UInt8(ascii: "\n")) {
            guard let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            switch event["type"] as? String {
            case "system" where event["subtype"] as? String == "init":
                guard let tools = event["tools"] as? [String], tools.allSatisfy({ $0 == answerTool }),
                      (event["mcp_servers"] as? [Any])?.isEmpty == true
                else { throw NotesFailure.needsUpdate }
                // Asked to use the key, it must not spend the subscription instead.
                guard !withKey || event["apiKeySource"] as? String == "ANTHROPIC_API_KEY" else { throw NotesFailure.badAnswer }
                started = true
            case "assistant":
                if let error = event["error"] as? String { failure = named(error) }
                let content = (event["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
                // Refused by Claude Code already; an answer after it is not trusted.
                guard content.allSatisfy({ $0["type"] as? String != "tool_use" || $0["name"] as? String == answerTool })
                else { throw NotesFailure.badAnswer }
            case "result":
                guard started else { throw NotesFailure.needsUpdate }
                guard event["is_error"] as? Bool == false, let answer = event["structured_output"] as? [String: Any]
                else { throw failure ?? .badAnswer }
                return String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
            default: break
            }
        }
        // Not a word from it: a flag this version does not know, or not Claude Code at all.
        throw started ? failure ?? .unavailable : .needsUpdate
    }

    private static func named(_ error: String) -> NotesFailure {
        switch error {
        case "authentication_failed", "oauth_org_not_allowed": .notSignedIn
        case "rate_limit", "billing_error": .usageLimit
        case "server_error", "overloaded": .unavailable
        default: .badAnswer
        }
    }
}
