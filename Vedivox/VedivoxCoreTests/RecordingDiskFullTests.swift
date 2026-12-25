import AVFoundation
import XCTest

/// A disk that fills up in the middle of a recording and is cleared again.
/// The stand-in is the process's own file size limit: AVAudioFile then fails
/// as it does with no space left, a part of the last buffer already written
/// (compared on a full 12 MB disk image).
final class RecordingDiskFullTests: XCTestCase {
    private var url: URL!
    private static let rate = 48000.0
    private static let block = 480

    override func setUp() {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("disk-full-\(UUID().uuidString).wav")
        signal(SIGXFSZ, SIG_IGN)
    }

    override func tearDown() {
        Self.limitFiles(to: nil)
        try? FileManager.default.removeItem(at: url)
    }

    private static func limitFiles(to bytes: Int?) {
        var limit = rlimit()
        getrlimit(RLIMIT_FSIZE, &limit)
        limit.rlim_cur = bytes.map { rlim_t($0) } ?? limit.rlim_max
        setrlimit(RLIMIT_FSIZE, &limit)
    }

    private static func format(_ channels: AVAudioChannelCount) throws -> AVAudioFormat {
        try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
    }

    private static func tone(_ format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(block)))
        buffer.frameLength = AVAudioFrameCount(block)
        for channel in 0 ..< Int(format.channelCount) {
            for i in 0 ..< block { buffer.floatChannelData![channel][i] = 0.5 }
        }
        return buffer
    }

    /// The disk fills at second 1 and is cleared at 2; the recording ends at 3.
    private func record(bytesPerSecond: Int, feed: (_ block: Int, _ hostTime: UInt64) throws -> Void) rethrows {
        let start = mach_absolute_time() - MicrophoneCapture.hostTicks(fromSeconds: 3)
        for i in 0 ..< 300 {
            if i == 50 { Self.limitFiles(to: 4096 + bytesPerSecond + 100) }
            if i == 200 { Self.limitFiles(to: nil) }
            try feed(i, start + MicrophoneCapture.hostTicks(fromSeconds: Double(i * Self.block) / Self.rate))
        }
    }

    private func level(_ samples: [Float], from: Double, to: Double) -> Float {
        guard samples.count >= Int(to * Self.rate) else { return -1 }
        let part = samples[Int(from * Self.rate) ..< Int(to * Self.rate)]
        return part.reduce(0) { $0 + abs($1) } / Float(part.count)
    }

    private func samples() throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        var out: [Float] = []
        while file.framePosition < file.length {
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 65536))
            try file.read(into: buffer)
            guard buffer.frameLength > 0 else { break }
            out += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        }
        return out
    }

    private func assertInPlace(_ samples: [Float]) {
        XCTAssertEqual(Double(samples.count) / Self.rate, 3, accuracy: 0.1, "as long as the recording")
        XCTAssertEqual(level(samples, from: 0.1, to: 0.9), 0.5, accuracy: 0.01)
        XCTAssertEqual(level(samples, from: 1.1, to: 1.9), 0, accuracy: 0.01, "silence where the disk was full")
        XCTAssertEqual(level(samples, from: 2.02, to: 2.9), 0.5, accuracy: 0.01, "what follows is where it was said")
    }

    func testSystemTrackStaysInPlace() throws {
        let format = try Self.format(2)
        let start = mach_absolute_time() - MicrophoneCapture.hostTicks(fromSeconds: 3)
        var writer: SystemAudioWriter? = SystemAudioWriter(
            file: try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false),
            tapFormat: format, captureStartHostTime: start
        )
        let tone = try Self.tone(format)
        record(bytesPerSecond: 48000 * 8) { i, hostTime in
            var time = AudioTimeStamp()
            time.mSampleTime = Double(i * Self.block)
            time.mHostTime = hostTime
            writer?.writeAudio(from: tone.audioBufferList, inputTime: &time)
            if i == 60 { XCTAssertEqual(writer?.writeHealth, RecordingWriteHealth()) }
            if i == 190 { XCTAssertEqual(writer?.writeHealth, RecordingWriteHealth(failing: true, lostAudio: true)) }
            if i == 190 { XCTAssertEqual(writer?.totalFramesWritten ?? 0, 48000, accuracy: 100, "only what is in the file") }
        }
        writer?.finish()
        XCTAssertEqual(writer?.writeHealth, RecordingWriteHealth(failing: false, lostAudio: true))
        XCTAssertEqual(writer?.rateSegments.count, 1, "a full disk is not a change of the device's rate")
        let counted = writer?.totalFramesWritten
        writer = nil

        let samples = try samples()
        XCTAssertEqual(counted, Int64(samples.count))
        assertInPlace(samples)
    }

    func testMicTrackStaysInPlace() throws {
        let format = try Self.format(1)
        let state = TapState()
        state.setCaptureStart(mach_absolute_time() - MicrophoneCapture.hostTicks(fromSeconds: 3))
        state.expectFirstFrame(after: "start")
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let tap = try MicrophoneCapture.tapBlock(from: format, to: format, outputFile: file, state: state)
            let tone = try Self.tone(format)
            record(bytesPerSecond: 48000 * 4) { i, hostTime in
                tap(tone, AVAudioTime(hostTime: hostTime))
                if i == 60 { XCTAssertEqual(state.writeHealth, RecordingWriteHealth()) }
                if i == 190 { XCTAssertEqual(state.writeHealth, RecordingWriteHealth(failing: true, lostAudio: true)) }
                if i == 190 {
                    let age = MicrophoneCapture.seconds(fromHostTicks: mach_absolute_time() - state.lastWriteHostTime)
                    XCTAssertLessThan(age, 0.5, "the input is alive: the watchdog must not leave it")
                }
            }
        }
        XCTAssertEqual(state.writeHealth, RecordingWriteHealth(failing: false, lostAudio: true))

        let samples = try samples()
        XCTAssertEqual(state.framesWritten, Int64(samples.count))
        assertInPlace(samples)
    }
}
