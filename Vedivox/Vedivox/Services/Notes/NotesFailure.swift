import Foundation

/// Whose command line writes the title and the summary. Off until the user has
/// agreed to what is sent.
enum NotesAgent: String {
    case off
    case codex

    static let defaultsKey = "notesAgent"
    static var current: NotesAgent {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(NotesAgent.init(rawValue:)) ?? .off
    }
}

/// Why a meeting got no title and summary. The meeting itself is untouched.
enum NotesFailure: String, Error, Codable {
    case notInstalled, needsUpdate, notSignedIn, usageLimit
    case unavailable, timedOut, badAnswer, tooLong, noSpeech

    /// Every next meeting would fail the same way: the queue stops until
    /// «Retry» or the next launch.
    var stopsQueue: Bool {
        switch self {
        case .notInstalled, .needsUpdate, .notSignedIn, .usageLimit: true
        default: false
        }
    }

    var message: String {
        switch self {
        case .notInstalled: "Codex was not found on this Mac"
        case .needsUpdate: "This version of Codex cannot run without tools; update it"
        case .notSignedIn: "Codex is not signed in; run “codex login” in Terminal"
        case .usageLimit: "The usage limit of your Codex plan is reached"
        case .unavailable: "Codex could not reach its service"
        case .timedOut: "Codex did not answer in time"
        case .badAnswer: "Codex did not return a usable answer"
        case .tooLong: "The transcript is too long for one request"
        case .noSpeech: "There is nothing to send in this transcript"
        }
    }
}
