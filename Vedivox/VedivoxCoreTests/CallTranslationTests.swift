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
        private(set) var restarts = 0

        init(_ additions: [String], reason: String? = nil) {
            self.additions = additions
            self.reason = reason
        }

        func prepare(onStatus: @escaping @Sendable (String) -> Void) async -> String? {
            onStatus("Loading the speech model… 40%")
            return reason
        }

        /// A chunk is all one number — which line of the script it says. Heard
        /// again from a fresh state, it says it again only if it was lost: «+» marks those.
        func hear(_ chunk: [Float]) async -> String {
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
            restarts += 1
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

    func testAudioIsFedInWholeChunksWhateverItsBlocks() async {
        let screens = Screens()
        let prompter = CallPrompter(recogniser: ScriptedRecogniser(["Uno", ""]), translator: UppercaseTranslator()) { screens.add($0) }
        let audio = chunk(0) + chunk(1)
        for start in stride(from: 0, to: audio.count, by: 1000) {
            await prompter.take(Array(audio[start ..< min(start + 1000, audio.count)]))
        }
        XCTAssertEqual(screens.all.last?.finished.map(\.original), ["Uno"])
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
            await prompter.start(reading: LiveAudioBacklog())
            await waitUntil("the reason") { screens.all.last?.status == .unavailable(expected) }
        }
    }

    // MARK: - The queue

    func testTurnedOnMidCallItReadsTheAudioAlreadyWaiting() async {
        let backlog = LiveAudioBacklog()
        for number in 0 ... 1 { backlog.push(chunk(number), capturedAt: 0) }
        let screens = Screens()
        let prompter = CallPrompter(recogniser: ScriptedRecogniser(["Hola", ""]), translator: UppercaseTranslator()) { screens.add($0) }

        await prompter.start(reading: backlog)
        await waitUntil("the phrase") { screens.all.last?.finished.map(\.translation) == ["HOLA"] }

        // Turned off, it reads no more: the audio stays in the queue.
        await prompter.stop()
        try? await Task.sleep(for: .milliseconds(300))
        backlog.push(chunk(0), capturedAt: 0)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(backlog.pop(maxSamples: 1))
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

    private func waitUntil(_ what: String, _ condition: () async -> Bool) async {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("timed out waiting for \(what)")
    }
}
