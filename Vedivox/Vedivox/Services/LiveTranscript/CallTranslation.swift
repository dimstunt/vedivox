import Foundation

/// Call translation: the other side's speech as text in the owner's language,
/// one to two seconds behind the voice.
enum CallTranslation {
    /// Settings → Recording → «Call translation», off by default: its speech
    /// model may be a download of its own.
    static let enabledKey = "callTranslationEnabled"
    static let sourceKey = "callTranslationSource"
    static let targetKey = "callTranslationTarget"

    /// The languages offered: read by the streaming model and translated by macOS.
    enum Language: String, CaseIterable, Sendable {
        case spanish = "es", portuguese = "pt", english = "en", french = "fr"
        case german = "de", italian = "it", russian = "ru", ukrainian = "uk"

        var title: String {
            switch self {
            case .spanish: "Spanish"
            case .portuguese: "Portuguese"
            case .english: "English"
            case .french: "French"
            case .german: "German"
            case .italian: "Italian"
            case .russian: "Russian"
            case .ukrainian: "Ukrainian"
            }
        }

        /// The hint the streaming model takes (`prompt_dictionary` in its metadata).
        var speechHint: String {
            switch self {
            case .spanish: "es-ES"
            case .portuguese: "pt-PT"
            case .english: "en-US"
            case .french: "fr-FR"
            case .german: "de-DE"
            case .italian: "it-IT"
            case .russian: "ru-RU"
            case .ukrainian: "uk-UA"
            }
        }
    }

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: enabledKey) }

    static func languages(_ defaults: UserDefaults = .standard) -> (source: Language, target: Language) {
        (
            defaults.string(forKey: sourceKey).flatMap(Language.init) ?? .spanish,
            defaults.string(forKey: targetKey).flatMap(Language.init) ?? .russian
        )
    }

    /// Why translation cannot run in this recording, in words for the user;
    /// nil when nothing known in advance stands in the way.
    static func obstacle(systemSupported: Bool, enabled: Bool, liveText: Bool, systemTrack: Bool) -> String? {
        if !systemSupported { return "Call translation needs macOS 26 or later." }
        if !enabled { return "Call translation is off. Turn it on in Settings → Recording." }
        if !liveText {
            return "Live transcript is off for this recording. Turn it on in Settings → Recording; it applies from the next one."
        }
        if !systemTrack { return "This recording has no system audio, so the other side cannot be heard." }
        return nil
    }

    // MARK: - Long phrases

    /// A phrase ends at a pause. Someone who never pauses would grow one for
    /// minutes, so past this many words it is cut inside.
    static let longPhraseWords = 25

    /// How many characters of an unfinished phrase to finish now: up to the
    /// last sentence end, else the last comma, else, at twice the length, the
    /// last space. nil — the phrase is short enough to keep growing.
    static func longPhraseCut(_ text: Substring) -> Int? {
        let words = text.split(whereSeparator: \.isWhitespace).count
        guard words > longPhraseWords else { return nil }
        /// The last of `marks` with a space and more words after it.
        func end(at marks: String) -> Int? {
            text.indices.last { index in
                let rest = text[text.index(after: index)...]
                return marks.contains(text[index]) && rest.first?.isWhitespace == true && hasWords(rest)
            }.map { text.distance(from: text.startIndex, to: $0) + 1 }
        }
        return end(at: ".?!…") ?? end(at: ",;:") ?? (words > 2 * longPhraseWords
            ? text.lastIndex(where: \.isWhitespace).map { text.distance(from: text.startIndex, to: $0) + 1 }
            : nil)
    }

    /// Punctuation alone is not a phrase: the model adds it after the words.
    static func hasWords(_ text: some StringProtocol) -> Bool {
        text.contains { $0.isLetter || $0.isNumber }
    }
}
