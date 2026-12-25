import Foundation
@preconcurrency import Translation

/// macOS's own translation, on this Mac: no download of ours, about 0.05 s a
/// phrase. A session outside a view exists since macOS 26.
@available(macOS 26.0, *)
actor AppleCallTranslator: CallTranslating {
    private let source: CallTranslation.Language
    private let target: CallTranslation.Language
    private var session: TranslationSession?

    init(source: CallTranslation.Language, target: CallTranslation.Language) {
        self.source = source
        self.target = target
    }

    func obstacle() async -> String? {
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
        let session = self.session ?? make()
        self.session = session
        return try await withTaskCancellationHandler {
            try await translate(text, in: session)
        } onCancel: {
            session.cancel()
            // A cancelled session translates nothing more.
            Task { await self.drop(session) }
        }
    }

    private func drop(_ session: TranslationSession) {
        if self.session === session { self.session = nil }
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

    private func make() -> TranslationSession {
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
