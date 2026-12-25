import AVFoundation
import XCTest

/// #8: a dictation without text says whether the microphone was almost silent.
final class EmptyDictationTests: XCTestCase {

    private var clip: URL!

    override func setUp() {
        clip = FileManager.default.temporaryDirectory.appendingPathComponent("empty-\(UUID().uuidString).wav")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: clip)
    }

    func testAQuietRoomNamesTheInput() async throws {
        try writeClip([(5, -60)])
        let silentInput = await DictationController.silentInput(clip: clip, input: "Desk Mic")
        XCTAssertEqual(silentInput, "Desk Mic")
    }

    func testAMutedInputNamesTheInput() async throws {
        try writeClip([(5, -.infinity)])
        let silentInput = await DictationController.silentInput(clip: clip, input: "Desk Mic")
        XCTAssertEqual(silentInput, "Desk Mic")
    }

    func testSpeechLevelIsNotSilence() async throws {
        try writeClip([(5, -30)])
        let silentInput = await DictationController.silentInput(clip: clip, input: "Desk Mic")
        XCTAssertNil(silentInput)
    }

    /// One short phrase in a long pause: the whole clip is under the floor.
    func testAShortPhraseInALongPauseIsNotSilence() async throws {
        try writeClip([(10, -60), (1.5, -32), (18, -60)])
        XCTAssertFalse(try AudioConverter.trackStats(of: clip).sounded)
        let silentInput = await DictationController.silentInput(clip: clip, input: "Desk Mic")
        XCTAssertNil(silentInput)
    }

    /// The key that ends the dictation clicks into the microphone.
    func testAClickAtTheEndIsStillSilence() async throws {
        try writeClip([(3, -60), (0.005, -20)])
        let silentInput = await DictationController.silentInput(clip: clip, input: "Desk Mic")
        XCTAssertEqual(silentInput, "Desk Mic")
    }

    func testAnUnreadableClipBlamesNothing() async {
        let silentInput = await DictationController.silentInput(clip: clip, input: "Desk Mic")
        XCTAssertNil(silentInput)
    }

    func testPeakIsTheLoudestSample() throws {
        try writeClip([(1, -60), (0.5, -20)])
        // A sine peaks 3 dB over its RMS.
        XCTAssertEqual(try AudioConverter.trackStats(of: clip).peakDBFS, -17, accuracy: 0.2)
    }

    func testReasonNamesTheInputOnlyForSilence() {
        XCTAssertTrue(Dictation.emptyReason(silentInput: "Desk Mic").contains("«Desk Mic» was almost silent"))
        XCTAssertEqual(Dictation.emptyReason(silentInput: nil), "Speech not recognized")
    }

    /// 440 Hz stretches, each with its RMS in dBFS.
    private func writeClip(_ parts: [(seconds: Double, rms: Double)]) throws {
        let rate = 48000.0
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let file = try AVAudioFile(
            forWriting: clip, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false
        )
        for part in parts {
            let frames = AVAudioFrameCount(part.seconds * rate)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
            buffer.frameLength = frames
            let amplitude = pow(10, part.rms / 20) * 2.0.squareRoot()
            let samples = try XCTUnwrap(buffer.floatChannelData)[0]
            for i in 0 ..< Int(frames) { samples[i] = Float(amplitude * sin(2 * .pi * 440 * Double(i) / rate)) }
            try file.write(from: buffer)
        }
    }
}
