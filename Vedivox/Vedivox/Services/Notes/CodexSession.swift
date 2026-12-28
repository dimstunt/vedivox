import Foundation

/// The conversation with `codex app-server` for one answer, line by line,
/// without the process — see `CodexAgent`.
///
/// Why the app server and not `codex exec`: `exec` has no way to run without
/// tools. With every tool feature disabled it still offered the model a code
/// runner and put the user's global AGENTS.md and skill list into the request
/// (checked on 0.180.0 against a local stand-in for the service). A thread with
/// `isolatedDynamicTools` has no tools, no MCP and no instructions but ours, and
/// the server confirms it in its answer. The transcript is sent only after that.
struct CodexSession {
    enum Step: Equatable {
        case wait
        case send(Data)
        case finished(String)
    }

    private enum Call: Int {
        case initialize = 1, account, thread, turn
    }

    /// Everything a thread without tools produces. Anything else means the
    /// agent is doing something we did not ask for.
    private static let harmlessItems: Set<String> = ["userMessage", "reasoning", "agentMessage", "contextCompaction"]
    /// Without a network Codex reconnects for ever; its own limits add up to 9.
    private static let maxReconnects = 12

    let prompt: NotesPrompt
    let directory: String
    let version: String
    private var answer: String?
    private var reconnects = 0
    private(set) var hasStarted = false

    init(prompt: NotesPrompt, directory: String, version: String) {
        self.prompt = prompt
        self.directory = directory
        self.version = version
    }

    func opening() -> Data {
        Self.line(["id": Call.initialize.rawValue, "method": "initialize", "params": [
            "clientInfo": ["name": "vedivox", "title": "Vedivox", "version": version],
            "capabilities": ["experimentalApi": true],
        ]])
            + Self.line(["method": "initialized"])
            + Self.line(["id": Call.account.rawValue, "method": "account/read", "params": [String: Any]()])
    }

    mutating func receive(_ line: Data) throws -> Step {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return .wait }
        let params = message["params"] as? [String: Any] ?? [:]
        if let method = message["method"] as? String {
            // A request to us — an approval, a tool call. There is nothing to approve.
            guard message["id"] == nil else { throw NotesFailure.needsUpdate }
            return try receive(method, params)
        }

        guard let call = (message["id"] as? Int).flatMap(Call.init(rawValue:)) else { return .wait }
        guard let result = message["result"] as? [String: Any] else {
            throw call == .turn ? NotesFailure.badAnswer : .needsUpdate
        }
        switch call {
        case .initialize:
            hasStarted = true
            return .wait
        case .account:
            let signedOut = !(result["account"] is [String: Any]) && result["requiresOpenaiAuth"] as? Bool != false
            guard !signedOut else { throw NotesFailure.notSignedIn }
            return .send(startThread())
        case .thread:
            // A version that does not know the option starts an ordinary agent.
            guard result["isolatedDynamicTools"] as? Bool == true,
                  let thread = (result["thread"] as? [String: Any])?["id"] as? String
            else { throw NotesFailure.needsUpdate }
            return .send(startTurn(thread))
        case .turn:
            return .wait
        }
    }

    private mutating func receive(_ method: String, _ params: [String: Any]) throws -> Step {
        switch method {
        case "item/started", "item/completed":
            let item = params["item"] as? [String: Any] ?? [:]
            guard let type = item["type"] as? String, Self.harmlessItems.contains(type) else {
                throw NotesFailure.needsUpdate
            }
            if type == "agentMessage", method == "item/completed" { answer = item["text"] as? String }
        case "error" where params["willRetry"] as? Bool == true:
            reconnects += 1
            if reconnects > Self.maxReconnects { throw NotesFailure.unavailable }
        case "turn/completed":
            let turn = params["turn"] as? [String: Any] ?? [:]
            guard turn["status"] as? String == "completed" else {
                throw Self.failure((turn["error"] as? [String: Any])?["codexErrorInfo"])
            }
            guard let answer else { throw NotesFailure.badAnswer }
            return .finished(answer)
        default: break
        }
        return .wait
    }

    /// `codexErrorInfo` is a string, or an object with the kind as its only key.
    static func failure(_ info: Any?) -> NotesFailure {
        switch info as? String ?? (info as? [String: Any])?.keys.first {
        case "unauthorized": .notSignedIn
        case "usageLimitExceeded", "sessionBudgetExceeded", "apiKeySpendLimitExceeded", "projectSpendLimitExceeded",
             "organizationSpendLimitExceeded", "gatewaySpendLimitExceeded": .usageLimit
        case "contextWindowExceeded": .tooLong
        case "serverOverloaded", "internalServerError", "rateLimitExceeded", "flexUnavailable", "policyCapacityUnavailable",
             "httpConnectionFailed", "responseStreamConnectionFailed", "responseStreamDisconnected",
             "responseTooManyFailedAttempts": .unavailable
        default: .badAnswer
        }
    }

    private func startThread() -> Data {
        Self.line(["id": Call.thread.rawValue, "method": "thread/start", "params": [
            "isolatedDynamicTools": true, "dynamicTools": [Any](), "environments": [Any](), "ephemeral": true,
            "approvalPolicy": "never", "sandbox": "read-only", "cwd": directory,
            "baseInstructions": "You write notes for recorded meetings and answer only with JSON.",
            "developerInstructions": prompt.instructions,
        ]])
    }

    private func startTurn(_ thread: String) -> Data {
        Self.line(["id": Call.turn.rawValue, "method": "turn/start", "params": [
            "threadId": thread,
            "input": [["type": "text", "text": prompt.text]],
            "outputSchema": (try? JSONSerialization.jsonObject(with: Data(NotesPrompt.schema.utf8))) ?? [:],
        ]])
    }

    private static func line(_ message: [String: Any]) -> Data {
        ((try? JSONSerialization.data(withJSONObject: message)) ?? Data()) + Data("\n".utf8)
    }
}
