import Foundation
@preconcurrency import Translation

/// macOS's own translation, on this Mac: no download of ours, about 0.05 s a
/// phrase. A session outside a view exists since macOS 26.
@available(macOS 26.0, *)
actor AppleCallTranslator: CallTranslating {
    /// nil — detected in every phrase.
    private let source: CallTranslation.Language?
    private let target: CallTranslation.Language
    private var detector = CallTranslation.LanguageDetector()
    private var sessions: [CallTranslation.Language: TranslationSession] = [:]

    init(source: CallTranslation.Language?, target: CallTranslation.Language) {
        self.source = source
        self.target = target
    }

    func obstacle() async -> String? {
        if let source { return await obstacle(from: source) }
        for language in CallTranslation.Language.allCases where language != target {
            if await obstacle(from: language) == nil { return nil }
        }
        return "Download \(target.title) and the languages of your calls in System Settings → General → "
            + "Language & Region → Translation Languages, then turn translation on again."
    }

    private func obstacle(from source: CallTranslation.Language) async -> String? {
        guard source != target else { return "Pick two different languages in Settings → Recording." }
        let availability: LanguageAvailability
        if #available(macOS 26.4, *) {
            availability = LanguageAvailability(preferredStrategy: .lowLatency)
        } else {
            availability = LanguageAvailability()
        }
        switch await availability.status(from: Self.locale(source), to: Self.locale(target)) {
        case .installed: return nil
        case .supported:
            return "Download \(source.title) and \(target.title) in System Settings → General → Language & Region → "
                + "Translation Languages, then turn translation on again."
        case .unsupported: return "macOS does not translate \(source.title) to \(target.title)."
        @unknown default: return "macOS cannot translate \(source.title) to \(target.title) now."
        }
    }

    func translate(_ text: String) async throws -> String {
        guard let language = source ?? detector.language(of: text) else { throw TranslationError.unableToIdentifyLanguage }
        // They switched to the owner's language.
        if language == target { return text }
        // A chosen language was checked before the start, a detected one is new here.
        if source == nil, sessions[language] == nil, let reason = await obstacle(from: language) {
            throw CallTranslation.Untranslated(reason: reason)
        }
        let session = sessions[language] ?? make(from: language)
        sessions[language] = session
        return try await withTaskCancellationHandler {
            try await translate(text, in: session)
        } onCancel: {
            session.cancel()
            // A cancelled session translates nothing more.
            Task { await self.drop(session) }
        }
    }

    private func drop(_ session: TranslationSession) {
        sessions = sessions.filter { $0.value !== session }
    }

    private func translate(_ text: String, in session: TranslationSession) async throws -> String {
        // An installed pack is also reported missing for a second or two while
        // the system's idle translation service wakes up: about 2.5 s of tries.
        for _ in 0 ..< 12 {
            do {
                return try await session.translate(text).targetText
            } catch TranslationError.notInstalled {
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        return try await session.translate(text).targetText
    }

    private func make(from source: CallTranslation.Language) -> TranslationSession {
        if #available(macOS 26.4, *) {
            return TranslationSession(
                installedSource: Self.locale(source), target: Self.locale(target), preferredStrategy: .lowLatency
            )
        }
        return TranslationSession(installedSource: Self.locale(source), target: Self.locale(target))
    }

    private static func locale(_ language: CallTranslation.Language) -> Locale.Language {
        Locale.Language(identifier: language.rawValue)
    }
}
