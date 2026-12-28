import Foundation

/// An agent's answer, checked: a transcript is other people's text, and what a
/// model made of it is not trusted either.
struct NotesReply: Equatable {
    /// Empty when the answer had none; the meeting then keeps its title.
    let title: String
    let description: String

    private struct Answer: Decodable {
        struct Item: Decodable {
            let text: String
            let block: Int
        }

        struct Headings: Decodable {
            let summary, decisions, actionItems, topics: String
        }

        let title, summary: String
        let headings: Headings
        let decisions, actionItems, topics: [Item]
    }

    init(json: String, prompt: NotesPrompt, meetingId: String) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let answer = try? decoder.decode(Answer.self, from: Data(json.utf8)) else {
            throw NotesFailure.badAnswer
        }

        func heading(_ text: String, _ fallback: String) -> String {
            let text = Self.clean(text, limit: 40)
            return "## " + Self.escape(text.isEmpty ? fallback : text)
        }
        // A block the prompt did not have is an invented source: the item goes.
        func list(_ title: String, _ items: [Answer.Item], bullet: String) -> String? {
            let lines = items.prefix(50).compactMap { item -> String? in
                let text = Self.clean(item.text, limit: 600)
                guard !text.isEmpty, let start = prompt.blockStarts[item.block] else { return nil }
                let link = "[\(TranscriptSegment.windowTime(start))](vedivox://meeting/\(meetingId)?t=\(Int(start)))"
                return "\(bullet) \(link) \(Self.escape(text))"
            }
            return lines.isEmpty ? nil : title + "\n\n" + lines.joined(separator: "\n")
        }

        let summary = Self.clean(answer.summary, limit: 4000)
        guard !summary.isEmpty else { throw NotesFailure.badAnswer }
        title = Self.clean(answer.title, limit: 120)
        description = [
            heading(answer.headings.summary, "Summary") + "\n\n" + Self.escape(summary),
            list(heading(answer.headings.decisions, "Decisions"), answer.decisions, bullet: "-"),
            list(heading(answer.headings.actionItems, "Action items"), answer.actionItems, bullet: "- [ ]"),
            list(heading(answer.headings.topics, "Topics"), answer.topics, bullet: "-"),
        ].compactMap { $0 }.joined(separator: "\n\n")
    }

    // MARK: - Text

    /// One line without terminal sequences, control characters, characters that
    /// reorder text, and the private ones the description view uses as marks.
    static func clean(_ text: String, limit: Int = .max) -> String {
        let plain = text.replacing(#/\x{1B}\[[0-9;?]*[ -\/]*[@-~]/#, with: "")
        let scalars = plain.unicodeScalars.compactMap { scalar -> Character? in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: " "
            case .privateUse: nil
            case .format where scalar != "\u{200D}": nil // the joiner inside emoji stays
            default: Character(scalar)
            }
        }
        let words = String(scalars).split(whereSeparator: \.isWhitespace)
        return truncate(words.joined(separator: " "), limit)
    }

    /// Cut, not dropped: a long title is still a better title than «Zoom».
    static func truncate(_ text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = text.prefix(limit - 1)
        let atWord = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return String(atWord) + "…"
    }

    /// Markdown in the model's text shows as typed: no links, images, headings
    /// or checkboxes of its own. The only links are the app's timecodes.
    static func escape(_ text: String) -> String {
        var result = ""
        for character in text {
            if "\\`*_[]<>#|~&".contains(character) { result.append("\\") }
            result.append(character)
        }
        // Bare web addresses become links by themselves (an e-mail address still does); list marks count at the start.
        result = result.replacing("://", with: "\\://").replacing("www.", with: "www\\.")
        if let first = result.first, "-+=".contains(first) { result = "\\" + result }
        return result
    }
}
