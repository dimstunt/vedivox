import Foundation

/// The streaming recogniser as call translation needs it; a protocol so the
/// loop is tested without a model.
protocol CallRecognising: Sendable {
    /// Loads the model if needed. Returns why it cannot, nil when it is ready.
    func prepare(onStatus: @escaping @Sendable (String) -> Void) async -> String?
    /// Takes one chunk and returns the whole text since the last `startOver`.
    func hear(_ chunk: [Float]) async -> String
    func startOver() async
}

protocol CallTranslating: Sendable {
    /// Why this pair cannot be translated on this Mac, nil when it can.
    func obstacle() async -> String?
    func translate(_ text: String) async throws -> String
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
    }

    struct Screen: Equatable, Sendable {
        enum Status: Equatable, Sendable {
            case preparing(String), listening, unavailable(String)
        }

        var status: Status
        var finished: [Phrase] = []
        var draft: Phrase?
    }

    /// The model reads whole chunks of 1.12 s, so it is fed exactly those: a
    /// chunk that brought no new words is the pause that ends a phrase.
    static let chunkSamples = DictationChunkSize.ms1120.milliseconds * 16
    private static let pollInterval: Duration = .milliseconds(100)
    private static let translationLimit: Duration = .seconds(3)
    /// More than the panel shows; the rest of a long call is not kept.
    private static let keptPhrases = 20

    private let recogniser: any CallRecognising
    private let translator: any CallTranslating
    private let onScreen: @Sendable (Screen) -> Void
    private var screen = Screen(status: .preparing("Preparing call translation…"))
    private var loop: Task<Void, Never>?

    private var pending: [Float] = []
    /// The model's text of the current phrase, and how much of it a cut inside
    /// a long phrase has already finished.
    private var heard = ""
    private var finishedCharacters = 0
    private var nextId = 0
    private var load = (audio: 0.0, model: 0.0, translations: 0, translating: 0.0, slowest: 0.0, failures: 0)

    init(
        recogniser: any CallRecognising, translator: any CallTranslating,
        onScreen: @escaping @Sendable (Screen) -> Void
    ) {
        self.recogniser = recogniser
        self.translator = translator
        self.onScreen = onScreen
    }

    func start(reading backlog: LiveAudioBacklog) {
        guard loop == nil else { return }
        onScreen(screen)
        loop = Task { await run(backlog) }
    }

    /// Not waited for: the loop may be inside a model download.
    func stop() {
        loop?.cancel()
    }

    private func run(_ backlog: LiveAudioBacklog) async {
        var reason = await translator.obstacle()
        if reason == nil {
            reason = await recogniser.prepare { [weak self] status in
                Task { await self?.preparing(status) }
            }
        }
        guard !Task.isCancelled else { return }
        if let reason {
            Log.info("Call translation: unavailable — \(reason)")
            return show { $0.status = .unavailable(reason) }
        }
        let before = backlog.snapshot
        show { $0.status = .listening }
        while !Task.isCancelled {
            while !Task.isCancelled, let block = backlog.pop(maxSamples: Self.chunkSamples) {
                await take(block.samples)
            }
            try? await Task.sleep(for: Self.pollInterval)
        }
        let after = backlog.snapshot
        PerfTrace.report("call translation", String(
            format: "recognised %.1f s in %.2f s, dropped %.1f s, queue max %.1f s, "
                + "%d translations in %.2f s (slowest %.2f s, %d failed)",
            load.audio, load.model, Double(after.droppedSamples - before.droppedSamples) / LiveAudioBacklog.sampleRate,
            Double(after.maxPendingSamples) / LiveAudioBacklog.sampleRate,
            load.translations, load.translating, load.slowest, load.failures
        ), always: true)
    }

    /// Audio in, whole chunks through the model. Internal for tests.
    func take(_ samples: [Float]) async {
        pending += samples
        while !Task.isCancelled, pending.count >= Self.chunkSamples {
            let chunk = Array(pending.prefix(Self.chunkSamples))
            pending.removeFirst(Self.chunkSamples)
            await take(chunk: chunk)
        }
    }

    private func take(chunk: [Float]) async {
        let text = await hear(chunk)
        if text == heard {
            guard !heard.isEmpty else { return }
            await finish(heard.dropFirst(finishedCharacters))
            // Left running over pauses, the model now and then drops the first
            // words after one (FluidAudio issue 838); from a fresh state it does
            // not. This chunk may hold the start of the next phrase: heard again.
            await recogniser.startOver()
            finishedCharacters = 0
            heard = await hear(chunk)
        } else {
            heard = text
        }
        while let cut = CallTranslation.longPhraseCut(heard.dropFirst(finishedCharacters)) {
            await finish(heard.dropFirst(finishedCharacters).prefix(cut))
            finishedCharacters += cut
        }
        await draft(heard.dropFirst(finishedCharacters))
    }

    private func hear(_ chunk: [Float]) async -> String {
        let started = ProcessInfo.processInfo.systemUptime
        let text = await recogniser.hear(chunk)
        load.audio += Double(chunk.count) / LiveAudioBacklog.sampleRate
        load.model += ProcessInfo.processInfo.systemUptime - started
        return text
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
        return Phrase(id: nextId, original: original, translation: await translate(original))
    }

    private func translate(_ text: String) async -> String? {
        let started = ProcessInfo.processInfo.systemUptime
        defer {
            let seconds = ProcessInfo.processInfo.systemUptime - started
            load.translations += 1
            load.translating += seconds
            load.slowest = max(load.slowest, seconds)
        }
        do {
            return try await Deadline.run(limit: Self.translationLimit) { [translator] in
                try await translator.translate(text)
            }
        } catch {
            if load.failures == 0 { Log.error("Call translation: a phrase was not translated — \(error.localizedDescription)") }
            load.failures += 1
            return nil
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
    let language: CallTranslation.Language
    var onProgress: (@Sendable (ModelLoadProgress) -> Void)?

    func prepare(onStatus: @escaping @Sendable (String) -> Void) async -> String? {
        await transcriber.prepare(chunkSize: .ms1120, language: language.speechHint, onState: { state in
            switch state {
            case .downloading(let fraction):
                onStatus("Loading the speech model…" + (fraction.map { " \(Int($0 * 100))%" } ?? ""))
            case .preparing: onStatus("Preparing the speech model…")
            case .idle, .ready, .unavailable: break
            }
        }, onProgress: onProgress)
        if case .ready = await transcriber.state { return nil }
        return "The speech model could not be loaded. Turn call translation off and on to try again."
    }

    func hear(_ chunk: [Float]) async -> String {
        await transcriber.append(chunk)
        return await transcriber.draft()
    }

    func startOver() async { await transcriber.startOver() }
}
