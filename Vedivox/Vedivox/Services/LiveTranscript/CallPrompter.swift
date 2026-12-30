import Foundation
import os

/// The streaming recogniser as call translation needs it; a protocol so the
/// loop is tested without a model.
protocol CallRecognising: Sendable {
    /// Loads the model if needed. Returns why it cannot, nil when it is ready.
    func prepare(onStatus: @escaping @Sendable (String) -> Void) async -> String?
    /// Takes one chunk and returns the whole text since the last `startOver`;
    /// nil when the model failed on it.
    func hear(_ chunk: [Float]) async -> String?
    func startOver() async
}

protocol CallTranslating: Sendable {
    /// Why this pair cannot be translated on this Mac, nil when it can.
    func obstacle() async -> String?
    func translate(_ text: String) async throws -> String
}

/// One request to macOS translation at a time, over all sessions: one that
/// never answers cannot be ended, only not followed by others.
final class TranslatorGate: Sendable {
    struct Busy: Error {}
    private let busy = OSAllocatedUnfairLock(initialState: false)

    func start<T: Sendable>(_ request: @escaping @Sendable () async throws -> T) throws -> Task<T, any Error> {
        let wasBusy = busy.withLock { busy in
            defer { busy = true }
            return busy
        }
        if wasBusy { throw Busy() }
        return Task {
            defer { busy.withLock { $0 = false } }
            return try await request()
        }
    }
}

/// The other side of a call, translated while it speaks.
///
/// Reads the call track's own queue, so a slow model or translator loses its
/// own oldest audio and holds up neither the recording nor the live text. The
/// phrase being spoken is translated again, whole, on every new word and may
/// change entirely; a pause makes it final. Memory only.
actor CallPrompter {
    struct Phrase: Equatable, Identifiable, Sendable {
        let id: Int
        let original: String
        /// nil — the translator failed on it.
        let translation: String?
        /// Why, when the owner can do something about it.
        var problem: String?
    }

    struct Screen: Equatable, Sendable {
        enum Status: Equatable, Sendable {
            case preparing(String), listening, unavailable(String)
        }

        var status: Status = .preparing("Preparing call translation…")
        var finished: [Phrase] = []
        var draft: Phrase?
    }

    /// The model reads whole chunks of 1.12 s, so it is fed exactly those: a
    /// chunk that brought no new words is the pause that ends a phrase.
    static let chunkSamples = DictationChunkSize.ms1120.milliseconds * 16
    private static let pollInterval: Duration = .milliseconds(100)
    private static let translatorLimit: Duration = .seconds(3)
    /// Longer than that: a stopped session may be waiting out the translator.
    private static let previousLimit: Duration = .seconds(5)
    /// More than the panel shows; the rest of a long call is not kept.
    private static let keptPhrases = 20

    private let recogniser: any CallRecognising
    private let translator: any CallTranslating
    private let gate: TranslatorGate
    private let onScreen: @Sendable (Screen) -> Void
    private var screen = Screen()
    /// The model's text of the current phrase, and how much of it a cut inside
    /// a long phrase has already finished.
    private var heard = ""
    private var finishedCharacters = 0
    private var nextId = 0
    private var load = (audio: 0.0, model: 0.0, translations: 0, translating: 0.0, slowest: 0.0, failures: 0)

    init(
        recogniser: any CallRecognising, translator: any CallTranslating, gate: TranslatorGate = TranslatorGate(),
        onScreen: @escaping @Sendable (Screen) -> Void
    ) {
        self.recogniser = recogniser
        self.translator = translator
        self.gate = gate
        self.onScreen = onScreen
    }

    /// One session, until its task is cancelled. Sessions share the recogniser,
    /// so this one waits for `previous` to end, and at its own end leaves the
    /// recogniser without its words and audio.
    func run(reading backlog: LiveAudioBacklog, after previous: Task<Void, Never>? = nil) async {
        if let previous {
            do {
                try await Deadline.run(limit: Self.previousLimit) { await previous.value }
            } catch {
                if !Task.isCancelled {
                    Log.info("Call translation: waiting for the previous session to end")
                    // Mostly its load of the model, which cannot be cancelled. Not
                    // «unavailable»: the reports of this session's own load follow.
                    show {
                        $0.status = .preparing("The speech model is still loading or finishing the previous translation. "
                            + "Translation starts when it is ready.")
                    }
                }
                // Still waited for, cancelled or not: the next session waits
                // for this one, and must not get to a recogniser in use.
                await previous.value
            }
        }
        guard !Task.isCancelled else { return }
        let before = backlog.snapshot
        await listen(to: backlog)
        await recogniser.startOver()
        // The text only: the status may be the reason the panel still shows.
        screen.finished = []
        screen.draft = nil
        heard = ""
        let after = backlog.snapshot
        PerfTrace.report("call translation", String(
            format: "recognised %.1f s in %.2f s, dropped %.1f s, queue max %.1f s, "
                + "%d translations in %.2f s (slowest %.2f s, %d failed)",
            load.audio, load.model, Double(after.droppedSamples - before.droppedSamples) / LiveAudioBacklog.sampleRate,
            Double(after.maxPendingSamples) / LiveAudioBacklog.sampleRate,
            load.translations, load.translating, load.slowest, load.failures
        ), always: true)
    }

    private func listen(to backlog: LiveAudioBacklog) async {
        var reason: String?
        do {
            reason = try await ask { [translator] in await translator.obstacle() }
        } catch {
            reason = "macOS translation does not answer. Turn call translation off and on to try again."
        }
        guard !Task.isCancelled else { return }
        if reason == nil {
            reason = await recogniser.prepare { [weak self] status in
                Task { await self?.preparing(status) }
            }
        }
        guard !Task.isCancelled else { return }
        if let reason { return giveUp(reason) }
        show { $0.status = .listening }
        while !Task.isCancelled, screen.status == .listening {
            if let chunk = backlog.pop(exactly: Self.chunkSamples) {
                await take(chunk)
                // Turned off before its words were shown: for the next session.
                if Task.isCancelled { backlog.putBack(chunk) }
            } else {
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
    }

    private func giveUp(_ reason: String) {
        Log.info("Call translation: unavailable — \(reason)")
        show { $0.status = .unavailable(reason) }
    }

    /// One whole chunk. Internal for tests.
    func take(_ chunk: [Float]) async {
        load.audio += Double(chunk.count) / LiveAudioBacklog.sampleRate
        var text = await hear(chunk)
        if text == nil || text == heard {
            guard text == nil || !heard.isEmpty else { return }
            var failures = text == nil ? 1 : 0
            await finish(heard.dropFirst(finishedCharacters))
            // Left running over pauses, the model now and then drops the first
            // words after one (FluidAudio issue 838); from a fresh state it does
            // not. This chunk may hold the start of the next phrase: heard again.
            // After an error the fresh state also frees the audio it piled up.
            repeat {
                guard !Task.isCancelled else { return }
                await recogniser.startOver()
                text = await hear(chunk)
                if text == nil { failures += 1 }
            } while text == nil && failures < 2
            finishedCharacters = 0
        }
        heard = text ?? ""
        guard text != nil else {
            return giveUp("The speech model stopped working. Turn call translation off and on to try again.")
        }
        while let cut = CallTranslation.longPhraseCut(heard.dropFirst(finishedCharacters)) {
            await finish(heard.dropFirst(finishedCharacters).prefix(cut))
            finishedCharacters += cut
        }
        await draft(heard.dropFirst(finishedCharacters))
    }

    private func hear(_ chunk: [Float]) async -> String? {
        let started = ProcessInfo.processInfo.systemUptime
        defer { load.model += ProcessInfo.processInfo.systemUptime - started }
        return await recogniser.hear(chunk)
    }

    private func draft(_ text: Substring) async {
        let phrase = await self.phrase(text)
        show { $0.draft = phrase }
    }

    private func finish(_ text: Substring) async {
        let phrase = await self.phrase(text)
        show {
            $0.draft = nil
            guard let phrase else { return }
            $0.finished = ($0.finished + [phrase]).suffix(Self.keptPhrases)
        }
        nextId += 1
    }

    private func phrase(_ text: Substring) async -> Phrase? {
        guard CallTranslation.hasWords(text) else { return nil }
        let original = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let draft = screen.draft, draft.original == original, draft.translation != nil { return draft }
        let (translation, problem) = await translate(original)
        return Phrase(id: nextId, original: original, translation: translation, problem: problem)
    }

    private func translate(_ text: String) async -> (translation: String?, problem: String?) {
        guard !Task.isCancelled else { return (nil, nil) }
        let started = ProcessInfo.processInfo.systemUptime
        defer {
            let seconds = ProcessInfo.processInfo.systemUptime - started
            load.translations += 1
            load.translating += seconds
            load.slowest = max(load.slowest, seconds)
        }
        do {
            return (try await ask { [translator] in try await translator.translate(text) }, nil)
        } catch {
            // The kind only: a description could carry the text.
            let kind = error as NSError
            if load.failures == 0 { Log.error("Call translation: a phrase was not translated — \(kind.domain) \(kind.code)") }
            load.failures += 1
            return (nil, (error as? CallTranslation.Untranslated)?.reason)
        }
    }

    /// Past the limit the request is cancelled but may live on, so it must not
    /// hold this actor and its text; until it returns the gate lets no other in.
    private func ask<T: Sendable>(_ question: @escaping @Sendable () async throws -> T) async throws -> T {
        let request = try gate.start(question)
        defer { request.cancel() }
        return try await withTaskCancellationHandler {
            try await Deadline.run(limit: Self.translatorLimit) { try await request.value }
        } onCancel: {
            request.cancel()
        }
    }

    private func preparing(_ status: String) {
        guard case .preparing = screen.status else { return }
        show { $0.status = .preparing(status) }
    }

    private func show(_ change: (inout Screen) -> Void) {
        let before = screen
        change(&screen)
        if screen != before { onScreen(screen) }
    }
}

/// The streaming model that drafts dictation, in an instance of its own: a
/// dictation in the middle of the call must not mix into the other side's text.
struct CallRecogniser: CallRecognising {
    let transcriber: DictationLiveTranscriber
    /// nil — the model is not told; it hears about as well without.
    let language: CallTranslation.Language?
    var onProgress: (@Sendable (ModelLoadProgress) -> Void)?

    func prepare(onStatus: @escaping @Sendable (String) -> Void) async -> String? {
        await transcriber.prepare(chunkSize: .ms1120, language: language?.speechHint ?? "auto", onState: { state in
            switch state {
            // No percentage: a load already running reports its progress only to
            // whoever started it, and here the number would stand still.
            case .downloading: onStatus("Loading the speech model…")
            case .preparing: onStatus("Preparing the speech model…")
            case .idle, .ready, .unavailable: break
            }
        }, onProgress: onProgress)
        if case .ready = await transcriber.state { return nil }
        return "The speech model could not be loaded. Turn call translation off and on to try again."
    }

    func hear(_ chunk: [Float]) async -> String? {
        guard await transcriber.append(chunk) else { return nil }
        return await transcriber.draft()
    }

    func startOver() async { await transcriber.startOver() }
}
