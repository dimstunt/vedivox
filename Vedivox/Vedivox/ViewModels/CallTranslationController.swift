import Foundation

/// Call translation of the running recording: on and off by hand, the panel,
/// and the speech model loaded ahead of the first call.
@MainActor
final class CallTranslationController {
    private let transcriber = DictationLiveTranscriber()
    private let panel = CallTranslationPanelController()
    private var prompter: CallPrompter?
    private var feed: AsyncStream<CallPrompter.Screen>.Continuation?
    private(set) var isOn = false

    /// Loads the speech model while nobody waits for it: at launch and when
    /// the setting is turned on.
    func prewarm(onProgress: @escaping @Sendable (ModelLoadProgress) -> Void) {
        guard #available(macOS 26.0, *), CallTranslation.isEnabled() else { return }
        let recogniser = CallRecogniser(
            transcriber: transcriber, language: CallTranslation.languages().source, onProgress: onProgress
        )
        Task.detached(priority: .background) {
            _ = await recogniser.prepare(onStatus: { _ in })
        }
    }

    /// Shows the panel: with the translation, or with the reason there is none.
    func start(live: MeetingLiveTranscript?, systemTrack: Bool, onProgress: @escaping @Sendable (ModelLoadProgress) -> Void) {
        stop()
        isOn = true
        let model = CallTranslationModel()
        panel.show(model)

        var systemSupported = false
        if #available(macOS 26.0, *) { systemSupported = true }
        if let reason = CallTranslation.obstacle(
            systemSupported: systemSupported, enabled: CallTranslation.isEnabled(),
            liveText: live != nil, systemTrack: systemTrack
        ) {
            Log.info("Call translation: unavailable — \(reason)")
            model.screen.status = .unavailable(reason)
            return
        }
        guard #available(macOS 26.0, *), let live else { return }

        let languages = CallTranslation.languages()
        // One stream, so the panel gets the states in order; it ends with the
        // prompter, and a stopped one can no longer draw.
        let (screens, feed) = AsyncStream<CallPrompter.Screen>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let prompter = CallPrompter(
            recogniser: CallRecogniser(transcriber: transcriber, language: languages.source, onProgress: onProgress),
            translator: AppleCallTranslator(source: languages.source, target: languages.target),
            onScreen: { feed.yield($0) }
        )
        self.prompter = prompter
        self.feed = feed
        Task {
            for await screen in screens { model.screen = screen }
        }
        Log.info("Call translation: on, \(languages.source.rawValue) → \(languages.target.rawValue)")
        Task { await prompter.start(reading: live.callBacklog) }
    }

    /// Hides the panel and drops the text.
    func stop() {
        guard isOn else { return }
        isOn = false
        panel.hide()
        if let prompter { Task { await prompter.stop() } }
        prompter = nil
        feed?.finish()
        feed = nil
    }
}
