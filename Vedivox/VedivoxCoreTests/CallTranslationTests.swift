import Foundation
import os
import XCTest

/// Call translation without its models: how speech becomes phrases, what the
/// panel is told, and that its queue is its own.
final class CallTranslationTests: XCTestCase {

    /// Says what the script has for each chunk; the text grows until it is told to start over.
    private actor ScriptedRecogniser: CallRecognising {
        private let additions: [String]
        private let reason: String?
        private var text = ""
        private var heard: [Float] = []
        /// The calls that fail, by their number from zero.
        private let failing: Set<Int>
        /// Everything asked of it, in order.
        private(set) var calls: [String] = []
        private var onStatus: (@Sendable (String) -> Void)?

        init(_ additions: [String], reason: String? = nil, failing: Set<Int> = []) {
            self.additions = additions
            self.reason = reason
            self.failing = failing
        }

        func prepare(onStatus: @escaping @Sendable (String) -> Void) async -> String? {
            calls.append("prepare")
            onStatus("Loading the speech model… 40%")
            self.onStatus = onStatus
            return reason
        }

        func reportLate() { onStatus?("Loading the speech model… 50%") }

        /// A chunk is all one number — which line of the script it says. Heard
        /// again from a fresh state, it says it again only if it was lost: «+» marks those.
        func hear(_ chunk: [Float]) async -> String? {
            let number = calls.count { $0.hasPrefix("hear") }
            calls.append("hear \(Int(chunk[0]))")
            if failing.contains(number) { return nil }
            let line = additions.indices.contains(Int(chunk[0])) ? additions[Int(chunk[0])] : ""
            if line.hasPrefix("+") {
                if text.isEmpty { text = String(line.dropFirst()) }
            } else if heard.last != chunk[0] {
                text += line
            }
            heard.append(chunk[0])
            return text
        }

        func startOver() async {
            text = ""
            calls.append("startOver")
        }
    }

    private actor UppercaseTranslator: CallTranslating {
        struct Failure: Error {}
        private let reason: String?
        private let failing: Bool
        private(set) var asked: [String] = []

        init(reason: String? = nil, failing: Bool = false) {
            self.reason = reason
            self.failing = failing
        }

        func obstacle() async -> String? { reason }

        func translate(_ text: String) async throws -> String {
            asked.append(text)
            if failing { throw Failure() }
            return text.uppercased()
        }
    }

    /// Answers nothing until released, not even to a cancellation.
    private actor StuckTranslator: CallTranslating {
        private let obstacleToo: Bool
        private let failsFirst: Bool
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private(set) var asked = 0
        private(set) var cancelled = 0

        init(obstacleToo: Bool = false, failsFirst: Bool = false) {
            self.obstacleToo = obstacleToo
            self.failsFirst = failsFirst
        }

        func obstacle() async -> String? {
            if obstacleToo { await withCheckedContinuation { waiting.append($0) } }
            return nil
        }

        func translate(_ text: String) async throws -> String {
            asked += 1
            if failsFirst, asked == 1 { throw CancellationError() }
            await withCheckedContinuation { waiting.append($0) }
            if Task.isCancelled { cancelled += 1 }
            return text
        }

        func release() {
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    private final class Weak<T: AnyObject>: @unchecked Sendable {
        weak var value: T?
        init(_ value: T) { self.value = value }
    }

    private final class Screens: Sendable {
        private let list = OSAllocatedUnfairLock<[CallPrompter.Screen]>(initialState: [])
        func add(_ screen: CallPrompter.Screen) { list.withLock { $0.append(screen) } }
        var all: [CallPrompter.Screen] { list.withLock { $0 } }
    }

    private func chunk(_ number: Int) -> [Float] {
        [Float](repeating: Float(number), count: CallPrompter.chunkSamples)
    }

    /// Runs a script chunk by chunk and returns every screen it drew.
    private func play(_ script: [String], translator: UppercaseTranslator = UppercaseTranslator()) async -> [CallPrompter.Screen] {
        let screens = Screens()
        let prompter = CallPrompter(recogniser: ScriptedRecogniser(script), translator: translator) { screens.add($0) }
        for number in script.indices { await prompter.take(chunk(number)) }
        return screens.all
    }

    func testTheDraftIsRetranslatedWholeAndAPauseMakesItFinal() async {
        let screens = await play(["Tiene que", " traer el", " documento", ""])

        XCTAssertEqual(
            screens.compactMap { $0.draft?.translation },
            ["TIENE QUE", "TIENE QUE TRAER EL", "TIENE QUE TRAER EL DOCUMENTO"]
        )
        XCTAssertEqual(screens.last?.finished.map(\.translation), ["TIENE QUE TRAER EL DOCUMENTO"])
        XCTAssertNil(screens.last?.draft)
        XCTAssertTrue(screens.dropLast().allSatisfy(\.finished.isEmpty), "nothing is final before the pause")
    }

    func testAPauseDoesNotTranslateTheSameTextTwice() async {
        let translator = UppercaseTranslator()
        _ = await play(["Hola", ""], translator: translator)
        let asked = await translator.asked
        XCTAssertEqual(asked, ["Hola"])
    }

    func testPhrasesStayApartAndInOrder() async {
        let screens = await play(["Uno", "", "Dos", "", "Tres"])
        XCTAssertEqual(screens.last?.finished.map(\.original), ["Uno", "Dos"])
        XCTAssertEqual(screens.last?.draft?.original, "Tres")
        XCTAssertEqual(Set(screens.last!.finished.map(\.id) + [screens.last!.draft!.id]).count, 3)
    }

    /// The chunk that ended one phrase holds the first words of the next, and
    /// the running model said nothing for them: a fresh state hears them.
    func testWordsLostAfterAPauseAreHeardAgain() async {
        let screens = await play(["Uno", "+Dos", " tres", ""])
        XCTAssertEqual(screens.last?.finished.map(\.original), ["Uno", "Dos tres"])
    }

    func testSilenceAndLatePunctuationAreNotPhrases() async {
        let translator = UppercaseTranslator()
        let screens = await play(["", "", ".", "", ""], translator: translator)
        XCTAssertTrue(screens.allSatisfy { $0.finished.isEmpty && $0.draft == nil })
        let asked = await translator.asked
        XCTAssertEqual(asked, [])
    }

    func testAFailedTranslationKeepsTheOriginal() async {
        let screens = await play(["Hola", ""], translator: UppercaseTranslator(failing: true))
        XCTAssertEqual(screens.last?.finished.first?.original, "Hola")
        XCTAssertNil(screens.last?.finished.first?.translation)
    }

    // MARK: - Failures

    /// The model keeps the audio it failed on, so a failure that looked like
    /// silence piled it up for the rest of the call.
    func testAModelThatKeepsFailingStopsTheTranslationWithAReason() async {
        let backlog = LiveAudioBacklog()
        for number in 0 ... 4 { backlog.push(chunk(number), capturedAt: 0) }
        let recogniser = ScriptedRecogniser(["Uno"], failing: Set(0 ... 9))
        let screens = Screens()
        let prompter = CallPrompter(recogniser: recogniser, translator: UppercaseTranslator()) { screens.add($0) }
        let session = Task { await prompter.run(reading: backlog) }
        defer { session.cancel() }

        await waitUntil("the reason") {
            if case .unavailable(let reason) = screens.all.last?.status { return reason.contains("stopped working") }
            return false
        }
        await waitUntil("the end") { await recogniser.calls.last == "startOver" }
        let calls = await recogniser.calls
        XCTAssertEqual(calls, ["prepare", "hear 0", "startOver", "hear 0", "startOver"])

        await session.value
        await recogniser.reportLate()
        try? await Task.sleep(for: .milliseconds(200))
        guard case .unavailable = screens.all.last?.status else { return XCTFail("a late report took the reason away") }
    }

    func testOneFailureKeepsTheWordsAndGoesOn() async {
        let recogniser = ScriptedRecogniser(["Uno", "Dos", " tres"], failing: [1])
        let screens = Screens()
        let prompter = CallPrompter(recogniser: recogniser, translator: UppercaseTranslator()) { screens.add($0) }
        for number in 0 ... 2 { await prompter.take(chunk(number)) }

        XCTAssertEqual(screens.all.last?.finished.map(\.original), ["Uno"])
        XCTAssertEqual(screens.all.last?.draft?.original, "Dos tres")
        let calls = await recogniser.calls
        XCTAssertEqual(calls, ["hear 0", "hear 1", "startOver", "hear 1", "hear 2"])
    }

    func testATranslatorThatNeverAnswersIsAskedOnce() async {
        let translator = StuckTranslator()
        let screens = Screens()
        let prompter = CallPrompter(recogniser: ScriptedRecogniser(["Uno", "", "Dos", ""]), translator: translator) { screens.add($0) }
        for number in 0 ... 3 { await prompter.take(chunk(number)) }

        XCTAssertEqual(screens.all.last?.finished.map(\.original), ["Uno", "Dos"])
        XCTAssertEqual(screens.all.last?.finished.compactMap(\.translation), [])
        let asked = await translator.asked
        XCTAssertEqual(asked, 1)
        await translator.release()
        await waitUntil("the cancellation") { await translator.cancelled == 1 }
    }

    func testATranslatorThatNeverSaysWhatItCanDoIsNotWaitedForForever() async {
        let translator = StuckTranslator(obstacleToo: true)
        let screens = Screens()
        let prompter = CallPrompter(recogniser: ScriptedRecogniser([]), translator: translator) { screens.add($0) }
        let session = Task { await prompter.run(reading: LiveAudioBacklog()) }
        defer { session.cancel() }

        await waitUntil("the reason") {
            if case .unavailable(let reason) = screens.all.last?.status { return reason.contains("does not answer") }
            return false
        }
        await translator.release()
    }

    // MARK: - Sessions

    /// Turned off while a finished phrase waits for its translation, the draft
    /// having had none, and on again at once: the old session used to reset the new one's recogniser and feed
    /// it the old audio.
    func testAStoppedSessionLeavesTheNextOneACleanRecogniser() async {
        let recogniser = ScriptedRecogniser(["Uno", "", "Dos"])
        let translator = StuckTranslator(failsFirst: true)
        let old = CallPrompter(recogniser: recogniser, translator: translator) { _ in }
        let first = LiveAudioBacklog()
        first.push(chunk(0), capturedAt: 0)
        first.push(chunk(1), capturedAt: 0)
        let oldSession = Task { await old.run(reading: first) }
        await waitUntil("the finished phrase") { await translator.asked == 2 }

        oldSession.cancel()
        let screens = Screens()
        let next = CallPrompter(recogniser: recogniser, translator: UppercaseTranslator()) { screens.add($0) }
        let second = LiveAudioBacklog()
        second.push(chunk(2), capturedAt: 0)
        let nextSession = Task { await next.run(reading: second, after: oldSession) }
        defer { nextSession.cancel() }
        try? await Task.sleep(for: .milliseconds(200))
        await translator.release()

        await waitUntil("the new phrase") { screens.all.last?.draft?.original == "Dos" }
        let calls = await recogniser.calls
        XCTAssertEqual(calls, ["prepare", "hear 0", "hear 1", "startOver", "prepare", "hear 2"])
        let cancelled = await translator.cancelled
        XCTAssertEqual(cancelled, 1, "turning off cancels the request")
    }

    /// A request that never returns used to keep the stopped session with its
    /// text, and every new session could add one more.
    func testARequestThatNeverReturnsKeepsNoTextAndLetsNoOtherIn() async {
        let stuck = StuckTranslator()
        let gate = TranslatorGate()
        let recogniser = ScriptedRecogniser(["Uno", "Dos"])

        func startOld() -> (Weak<CallPrompter>, Task<Void, Never>) {
            let backlog = LiveAudioBacklog()
            backlog.push(chunk(0), capturedAt: 0)
            let old = CallPrompter(recogniser: recogniser, translator: stuck, gate: gate) { _ in }
            return (Weak(old), Task { await old.run(reading: backlog) })
        }
        let (old, oldSession) = startOld()
        await waitUntil("the request") { await stuck.asked == 1 }
        oldSession.cancel()
        await oldSession.value
        await waitUntil("the old session to go") { old.value == nil }

        func next(_ translator: UppercaseTranslator) async -> CallPrompter.Screen? {
            let backlog = LiveAudioBacklog()
            backlog.push(chunk(1), capturedAt: 0)
            let screens = Screens()
            let prompter = CallPrompter(recogniser: recogniser, translator: translator, gate: gate) { screens.add($0) }
            let session = Task { await prompter.run(reading: backlog) }
            await waitUntil("an answer") {
                if case .unavailable = screens.all.last?.status { return true }
                return screens.all.last?.draft != nil
            }
            session.cancel()
            await session.value
            return screens.all.last
        }
        let translator = UppercaseTranslator()
        let whileStuck = await next(translator)
        guard case .unavailable(let reason) = whileStuck?.status else { return XCTFail("a second request got in") }
        XCTAssertTrue(reason.contains("does not answer"))
        let asked = await translator.asked
        XCTAssertEqual(asked, [])

        await stuck.release()
        await waitUntil("the request to return") { await stuck.cancelled == 1 }
        try? await Task.sleep(for: .milliseconds(100))
        let afterwards = await next(translator)
        XCTAssertEqual(afterwards?.draft?.translation, "DOS")
    }

    /// Less than a chunk was waiting when it was turned off: that speech is
    /// not translated yet, so it stays for the next time.
    func testTheTailOfAChunkIsLeftForTheNextSession() async {
        let backlog = LiveAudioBacklog()
        let audio = chunk(0)
        for start in stride(from: 0, to: 17000, by: 1000) {
            backlog.push(Array(audio[start ..< start + 1000]), capturedAt: 0)
        }
        let recogniser = ScriptedRecogniser(["Uno"])
        let old = CallPrompter(recogniser: recogniser, translator: UppercaseTranslator()) { _ in }
        let oldSession = Task { await old.run(reading: backlog) }
        await waitUntil("the first session") { await recogniser.calls == ["prepare"] }
        try? await Task.sleep(for: .milliseconds(300))
        oldSession.cancel()

        let screens = Screens()
        let next = CallPrompter(recogniser: recogniser, translator: UppercaseTranslator()) { screens.add($0) }
        let nextSession = Task { await next.run(reading: backlog, after: oldSession) }
        defer { nextSession.cancel() }
        backlog.push(Array(audio[17000...]), capturedAt: 0)
        await waitUntil("the phrase") { screens.all.last?.draft?.original == "Uno" }
    }

    /// Turned off while a phrase was being finished, before the chunk that
    /// ended it was heard again for the start of the next one.
    func testAChunkInHandWhenTurnedOffIsHeardByTheNextSession() async {
        let recogniser = ScriptedRecogniser(["Uno", "+Dos"])
        let translator = StuckTranslator(failsFirst: true)
        let backlog = LiveAudioBacklog()
        backlog.push(chunk(0), capturedAt: 0)
        backlog.push(chunk(1), capturedAt: 0)
        let old = CallPrompter(recogniser: recogniser, translator: translator) { _ in }
        let oldSession = Task { await old.run(reading: backlog) }
        await waitUntil("the finished phrase") { await translator.asked == 2 }
        oldSession.cancel()

        let screens = Screens()
        let next = CallPrompter(recogniser: recogniser, translator: UppercaseTranslator()) { screens.add($0) }
        let nextSession = Task { await next.run(reading: backlog, after: oldSession) }
        defer { nextSession.cancel() }
        await translator.release()

        await waitUntil("the words") { screens.all.last?.draft?.original == "Dos" }
        XCTAssertEqual(screens.all.last?.finished, [], "the old phrase does not come back")
        XCTAssertNil(backlog.pop(maxSamples: .max), "heard once")
    }

    /// The model may hang in a call that no cancellation ends.
    func testASessionSaysItWaitsForOneThatDoesNotEnd() async {
        let (hanging, release) = AsyncStream<Void>.makeStream()
        let previous = Task { for await _ in hanging {} }
        let recogniser = ScriptedRecogniser([])
        let screens = Screens()
        let prompter = CallPrompter(recogniser: recogniser, translator: UppercaseTranslator()) { screens.add($0) }
        let session = Task { await prompter.run(reading: LiveAudioBacklog(), after: previous) }
        defer { session.cancel() }

        await waitUntil("the reason", seconds: 10) {
            if case .preparing(let reason) = screens.all.last?.status { return reason.contains("still loading or finishing") }
            return false
        }
        let calls = await recogniser.calls
        XCTAssertEqual(calls, [], "the recogniser is not shared")
        release.finish()
        await waitUntil("the start") { screens.all.last?.status == .listening }
    }

    /// Switched off in Settings while its load waited for its turn.
    func testAModelNoLongerWantedIsNotLoaded() async {
        let transcriber = DictationLiveTranscriber(isWanted: { false })
        await transcriber.prewarm(chunkSize: .ms1120)
        let state = await transcriber.state
        XCTAssertEqual(state, .idle)
    }

    // MARK: - Long phrases

    private func words(_ count: Int) -> String { (0 ..< count).map { "w\($0)" }.joined(separator: " ") }

    func testAShortPhraseIsNeverCut() {
        XCTAssertNil(CallTranslation.longPhraseCut("Sí. Claro, y luego"))
        XCTAssertNil(CallTranslation.longPhraseCut(Substring(words(CallTranslation.longPhraseWords))))
    }

    func testALongPhraseIsCutAtItsLastSentenceThenCommaThenSpace() {
        func cut(_ text: String) -> String? { CallTranslation.longPhraseCut(Substring(text)).map { String(text.prefix($0)) } }

        XCTAssertEqual(cut("Uno. \(words(20)). Dos, tres \(words(5))"), "Uno. \(words(20)).")
        XCTAssertEqual(cut("\(words(20)), dos \(words(8))"), "\(words(20)),")
        XCTAssertNil(cut(words(30)), "no mark yet: wait for one")
        XCTAssertEqual(cut(words(51)), words(50) + " ")
        XCTAssertNil(cut("\(words(28)) 3.5 más."), "neither a decimal point nor the closing mark is a place to cut")
    }

    func testSomeoneWhoNeverPausesStillGetsFinishedPhrases() async {
        let screens = await play([words(20) + ".", " " + words(10), " más", ""])
        XCTAssertEqual(screens.last?.finished.map(\.original), [words(20) + ".", words(10) + " más"])
    }

    // MARK: - Reasons

    func testEveryObstacleIsNamedAndTheFirstOneWins() {
        func reason(_ system: Bool, _ enabled: Bool, _ live: Bool, _ track: Bool) -> String? {
            CallTranslation.obstacle(systemSupported: system, enabled: enabled, liveText: live, systemTrack: track)
        }
        XCTAssertNil(reason(true, true, true, true))
        XCTAssertTrue(reason(false, false, false, false)!.contains("macOS 26"))
        XCTAssertTrue(reason(true, false, false, false)!.contains("Call translation is off"))
        XCTAssertTrue(reason(true, true, false, false)!.contains("Live transcript is off"))
        XCTAssertTrue(reason(true, true, true, false)!.contains("no system audio"))
    }

    func testAMissingLanguagePackOrModelIsShownNotSilent() async {
        for (translator, recogniser, expected) in [
            (UppercaseTranslator(reason: "no pack"), ScriptedRecogniser([]), "no pack"),
            (UppercaseTranslator(), ScriptedRecogniser([], reason: "no model"), "no model"),
        ] {
            let screens = Screens()
            let prompter = CallPrompter(recogniser: recogniser, translator: translator) { screens.add($0) }
            await prompter.run(reading: LiveAudioBacklog())
            XCTAssertEqual(screens.all.last?.status, .unavailable(expected))
        }
    }

    // MARK: - The queue

    func testTurnedOnMidCallItReadsTheAudioAlreadyWaiting() async {
        let backlog = LiveAudioBacklog()
        for number in 0 ... 1 { backlog.push(chunk(number), capturedAt: 0) }
        let screens = Screens()
        let prompter = CallPrompter(recogniser: ScriptedRecogniser(["Hola", ""]), translator: UppercaseTranslator()) { screens.add($0) }

        let session = Task { await prompter.run(reading: backlog) }
        await waitUntil("the phrase") { screens.all.last?.finished.map(\.translation) == ["HOLA"] }

        // Turned off, it reads no more: the audio stays in the queue.
        session.cancel()
        await session.value
        backlog.push(chunk(0), capturedAt: 0)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(backlog.pop(maxSamples: 1))
    }

    func testTheLanguageIsDetectedAndKeptWhenAPhraseDoesNotTell() {
        var detector = CallTranslation.LanguageDetector()
        XCTAssertEqual(detector.language(of: "Hola, buenos días, ¿en qué puedo ayudarle?"), .spanish)
        // «No» is a word of half the languages: alone it reads as Portuguese.
        XCTAssertEqual(detector.language(of: "No."), .spanish)
        XCTAssertEqual(detector.language(of: "Good morning, how can I help you?"), .english)
        XCTAssertEqual(detector.language(of: "No."), .english)
        // Ukrainian at 0.83, and wrong: one word is not enough to change the language.
        XCTAssertEqual(detector.language(of: "Добрый день, чем я могу вам помочь?"), .russian)
        XCTAssertEqual(detector.language(of: "Завтра."), .russian)
    }

    func testAPhraseSaysWhatIsMissingForItsLanguage() async {
        struct NoPack: CallTranslating {
            func obstacle() async -> String? { nil }
            func translate(_ text: String) async throws -> String { throw CallTranslation.Untranslated(reason: "Download German") }
        }
        let screens = Screens()
        let prompter = CallPrompter(recogniser: ScriptedRecogniser(["Guten Tag."]), translator: NoPack()) { screens.add($0) }
        await prompter.take(chunk(0))
        XCTAssertEqual(screens.all.last?.draft?.problem, "Download German")
    }

    func testDetectionIsChosenInPlaceOfALanguage() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "CallTranslationTests.detected"))
        defer { defaults.removePersistentDomain(forName: "CallTranslationTests.detected") }
        defaults.set(CallTranslation.detected, forKey: CallTranslation.sourceKey)
        XCTAssertNil(CallTranslation.languages(defaults).source)
    }

    func testTheLanguagesDefaultToSpanishIntoRussian() throws {
        let suite = "CallTranslationTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertFalse(CallTranslation.isEnabled(defaults))
        XCTAssertEqual(CallTranslation.languages(defaults).source, .spanish)
        XCTAssertEqual(CallTranslation.languages(defaults).target, .russian)
        defaults.set("pt", forKey: CallTranslation.sourceKey)
        XCTAssertEqual(CallTranslation.languages(defaults).source, .portuguese)
    }

    private func waitUntil(_ what: String, seconds: TimeInterval = 5, _ condition: () async -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("timed out waiting for \(what)")
    }
}
