import AVFoundation
import FluidAudio
import Foundation

/// Live draft transcript for dictation, on FluidAudio's streaming Nemotron
///
/// What it is **not**: the text that gets pasted. This model mishears where
/// Parakeet does not — the difference is of the kind «Отчёт не мог
/// согласование… пять дней с УПД ждать» against «Отчёт не получит
/// согласование… 5 дней ЭЦП ждать» — so the insertion stays with Parakeet
/// and this produces a draft, shown while the user is still speaking.
///
/// What holds regardless: the draft is never rewritten under the user.
/// `getPartialTranscript()` and `finish()` decode the same accumulating token
/// array, so text once shown only ever gets appended to.
///
/// An actor, and fed straight from the audio tap: `DictationController` is
/// `@MainActor`, and routing ~50 buffers/second through the main actor is what
/// made live text arrive in bursts at the end of the recording for pindrop.
actor DictationLiveTranscriber {

    enum State: Sendable, Equatable {
        case idle
        /// Model is being fetched. `fraction` is nil while the size is unknown.
        case downloading(fraction: Double?)
        /// Downloaded; CoreML is compiling it for this Mac. Seconds on a
        /// cached launch, minutes after a download on a slower Mac — and it
        /// reports no progress, so this is all there is to show.
        case preparing
        case ready
        /// Live text is off for this dictation; recording and insertion are not
        /// affected. The reason is for the user, not for the log.
        case unavailable(reason: String)
    }

    private(set) var state: State = .idle

    private var manager: StreamingNemotronMultilingualAsrManager?
    private var loadedChunkSize: DictationChunkSize?
    private var vocabulary: TermNormalizer.Vocabulary?
    private var loading: Task<Void, Never>?
    /// Loads of all instances, one at a time: dictation and call translation
    /// keep one each, on one model folder and one crash-guard stage.
    private static let loads = LoadQueue()
    /// Asked when a load's turn comes: it may have waited out a long download
    /// and be wanted no more.
    private let isWanted: @Sendable () -> Bool

    init(isWanted: @escaping @Sendable () -> Bool = { true }) {
        self.isWanted = isWanted
    }

    /// Counts what actually reached the model this dictation. Without it,
    /// «no live text» is indistinguishable between «audio never arrived» and
    /// «the model heard it and produced nothing».
    private var fedChunks = 0
    private var fedSamples = 0
    /// Every call into the model goes through `serialized`. An actor is
    /// reentrant at each `await`: without this, `endDictation()` (finish +
    /// reset) ran while an `append()` was still inside `processChunk`, and the
    /// two interleaved chunks shared one CoreML output backing for `logits` —
    /// `findMaxIndex` then read past the end of it (SIGSEGV in
    /// `vDSP_maxvi`). The chain keeps at most one model call in flight.
    private var chain: Task<Void, Never>?

    private func serialized<T: Sendable>(_ body: @escaping @Sendable () async -> T) async -> T {
        let previous = chain
        let task = Task {
            await previous?.value
            return await body()
        }
        chain = Task { _ = await task.value }
        return await task.value
    }

    /// Prepares the model for `chunkSize`, downloading it if needed.
    ///
    /// Safe to call on every dictation: it returns immediately once the right
    /// variant is loaded. Changing the chunk size drops the old model and
    /// fetches another — each variant is a separate 640 MB download.
    /// `onProgress` reports a load this call starts, for the launch banner.
    /// `language` is the model's hint (`es-ES`) when the speech is known to be
    /// in one; the owner's vocabulary, written for dictation, is then left out.
    func prepare(
        chunkSize: DictationChunkSize,
        language: String? = nil,
        onState: @escaping @Sendable (State) -> Void,
        onProgress: (@Sendable (ModelLoadProgress) -> Void)? = nil
    ) async {
        // Per dictation, so a vocabulary edit applies without a relaunch.
        vocabulary = language == nil ? TermNormalizer.loadVocabulary() : nil
        if loadedChunkSize == chunkSize, let manager {
            // Clear the previous dictation's tokens before anything is fed in,
            // or this draft opens with the last one's words.
            await startOver(manager, language: language)
            set(.ready, notify: onState)
            return
        }

        // A dictation started while loading is already in flight must not kick
        // off a parallel 640 MB fetch — it joins the one running. Report the
        // current state first: the caller is showing a HUD right now and would
        // otherwise see nothing until the load finishes ~17 s later.
        if let loading {
            set(state, notify: onState)
            await loading.value
            if let manager { await startOver(manager, language: language) }
            set(state, notify: onState)
            return
        }

        manager = nil
        loadedChunkSize = nil

        let task = Task { [chunkSize] in
            await Self.loads.run { await self.load(chunkSize: chunkSize, onState: onState, onProgress: onProgress) }
        }
        loading = task
        await task.value
        loading = nil
        if let manager, language != nil { await startOver(manager, language: language) }
    }

    /// Loads the model ahead of its use. Unlike `prepare` it leaves a loaded
    /// model alone: a call may be going through it.
    func prewarm(chunkSize: DictationChunkSize, onProgress: (@Sendable (ModelLoadProgress) -> Void)? = nil) async {
        guard loadedChunkSize != chunkSize, loading == nil else { return }
        await prepare(chunkSize: chunkSize, onState: { _ in }, onProgress: onProgress)
    }

    private func startOver(_ manager: StreamingNemotronMultilingualAsrManager, language: String?) async {
        await serialized {
            if let language { await manager.setLanguage(language) }
            await manager.reset()
        }
    }

    /// Drops the text and the audio heard so far, keeping the language.
    func startOver() async {
        guard let manager else { return }
        await startOver(manager, language: nil)
    }

    private func load(
        chunkSize: DictationChunkSize,
        onState: @escaping @Sendable (State) -> Void,
        onProgress: (@Sendable (ModelLoadProgress) -> Void)?
    ) async {
        guard isWanted() else { return set(.idle, notify: onState) }
        set(.downloading(fraction: nil), notify: onState)
        ModelPins.apply()
        do {
            let revision = ModelPins.revisions[Repo.nemotronMultilingual.remotePath]
            // Where `downloadVariant` puts it in the model's folder.
            let variant = "\(StreamingNemotronMultilingualAsrManager.languageDirectory(for: "auto"))/\(chunkSize.milliseconds)ms"
            let manager = try await ModelStore.load(.liveDictation, variant: variant, onProgress: onProgress) { plan, report in
                if let revision { ModelStore.dropIfOtherRevision(.liveDictation, revision: revision) }
                let directory = try await StreamingNemotronMultilingualAsrManager.downloadVariant(
                    languageCode: "auto",
                    chunkMs: chunkSize.milliseconds,
                    to: ModelStore.root,
                    progressHandler: { [weak self] progress in
                        Task { await self?.setDownloading(progress.fractionCompleted, notify: onState) }
                        if let activity = ModelStore.activity(progress, downloadWeight: 1) { report(activity) }
                    }
                )
                report(.preparing)
                self.set(.preparing, notify: onState)
                let units = ModelStore.computeUnits(plan)
                ModelStore.logLoading(.liveDictation, from: directory, units: units)
                let manager = StreamingNemotronMultilingualAsrManager(configuration: ModelStore.configuration(units))
                try await manager.loadModels(from: directory)
                if let revision { ModelStore.markRevision(.liveDictation, revision: revision) }
                return manager
            }

            self.manager = manager
            self.loadedChunkSize = chunkSize
            set(.ready, notify: onState)
            Log.info("Live transcript: model ready (\(chunkSize.milliseconds) ms chunk)")
        } catch {
            manager = nil
            loadedChunkSize = nil
            Log.error("Live transcript unavailable: \(error.localizedDescription)")
            set(.unavailable(reason: "Live text unavailable"), notify: onState)
        }
    }

    /// Feeds 16 kHz mono samples. Errors are swallowed on purpose: a failing
    /// draft must not disturb a recording that is going fine. False when the
    /// model did not take them; it then keeps them and tries again next time.
    @discardableResult
    func append(_ samples: [Float]) async -> Bool {
        guard let manager, case .ready = state else { return false }
        return await serialized {
            do {
                _ = try await manager.process(samples: samples)
                // Counted inside the chain, so `endDictation` sees every chunk
                // queued before it and none of the next dictation's.
                await self.noteFed(samples.count)
                return true
            } catch {
                Log.error("Live transcript: chunk dropped — \(error.localizedDescription)")
                return false
            }
        }
    }

    private func noteFed(_ sampleCount: Int) {
        fedChunks += 1
        fedSamples += sampleCount
    }

    private func logAndResetCounters() {
        Log.info(
            "Live transcript: fed \(fedChunks) chunks, "
                + String(format: "%.1f s of audio", Double(fedSamples) / 16000.0)
        )
        fedChunks = 0
        fedSamples = 0
    }

    /// The draft as it stands, normalised the same way the final text will be
    /// so that «дашборд» does not read differently in the HUD than in the
    /// pasted result.
    func draft() async -> String {
        guard let manager, case .ready = state else { return "" }
        let text = await manager.getPartialTranscript()
        guard !text.isEmpty, let vocabulary else { return text }
        return TermNormalizer.normalize(text, vocabulary: vocabulary)
    }

    /// Ends the dictation and drops its audio from the model's buffer. The
    /// resulting text is discarded — Parakeet produces what gets pasted.
    func endDictation() async {
        guard let manager else { return }
        await serialized {
            await self.logAndResetCounters()
            _ = try? await manager.finish()
            await manager.reset()
        }
    }

    /// A download report hops here through its own task and can land after
    /// the download is over: it must not take the state back from `.preparing`.
    private func setDownloading(_ fraction: Double, notify: @escaping @Sendable (State) -> Void) {
        guard case .downloading = state else { return }
        set(.downloading(fraction: fraction), notify: notify)
    }

    private func set(_ newState: State, notify: @escaping @Sendable (State) -> Void) {
        state = newState
        notify(newState)
    }
}

private actor LoadQueue {
    private var last: Task<Void, Never>?

    func run(_ body: @escaping @Sendable () async -> Void) async {
        let previous = last
        let task = Task {
            await previous?.value
            await body()
        }
        last = task
        await task.value
    }
}
