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
        url = (Self.smallDisk ?? FileManager.default.temporaryDirectory).appendingPathComponent("disk-full-\(UUID().uuidString).wav")
        signal(SIGXFSZ, SIG_IGN)
    }

    override func tearDown() {
        Self.limitFiles(to: nil)
        try? FileManager.default.removeItem(at: url)
        if let image = Self.smallDisk { Self.clear(image) }
    }

    /// The same on a real full disk: mount a small image and pass its path as
    /// TEST_RUNNER_VEDIVOX_SMALL_DISK.
    private static var smallDisk: URL? {
        ProcessInfo.processInfo.environment["VEDIVOX_SMALL_DISK"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private static func ballast(_ image: URL) -> URL { image.appendingPathComponent("ballast") }

    /// To the brim and for good: APFS hands back deleted blocks a little later,
    /// so what looks full may have room again in a moment.
    private static func fill(_ image: URL) {
        FileManager.default.createFile(atPath: ballast(image).path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: ballast(image)) else { return }
        defer { try? handle.close() }
        for _ in 0 ..< 10 {
            for size in [1 << 20, 4096, 512] {
                while (try? handle.write(contentsOf: Data(count: size))) != nil {}
            }
            try? handle.synchronize()
            usleep(100_000)
        }
    }

    private static func clear(_ image: URL) {
        try? FileManager.default.removeItem(at: ballast(image))
        for _ in 0 ..< 50 where (RecordingSpace.freeBytes(at: image) ?? 0) < 40_000_000 { usleep(100_000) }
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
    private func record(bytesPerSecond: Int, neverCleared: Bool = false, feed: (_ block: Int, _ hostTime: UInt64) throws -> Void) rethrows {
        let start = mach_absolute_time() - MicrophoneCapture.hostTicks(fromSeconds: 3)
        for i in 0 ..< 300 {
            if let image = Self.smallDisk {
                if i == 100 { Self.fill(image) }
                if i == 200, !neverCleared { Self.clear(image) }
            } else {
                if i == 50 { Self.limitFiles(to: 4096 + bytesPerSecond + 100) }
                if i == 200, !neverCleared { Self.limitFiles(to: nil) }
            }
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

    private func assertInPlace(_ samples: [Float], seconds: Double = 3) {
        XCTAssertEqual(Double(samples.count) / Self.rate, seconds, accuracy: 0.1, "as long as the recording")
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
            if i == 190 { XCTAssertEqual(writer?.totalFramesWritten ?? 0, 48000, accuracy: Self.smallDisk == nil ? 100 : 9600, "only what is in the file") }
        }
        writer?.finish() // pads up to now: filling a real disk takes a while
        let seconds = MicrophoneCapture.seconds(fromHostTicks: mach_absolute_time() - start)
        XCTAssertEqual(writer?.writeHealth, RecordingWriteHealth(failing: false, lostAudio: true))
        XCTAssertEqual(writer?.rateSegments.count, 1, "a full disk is not a change of the device's rate")
        let counted = writer?.totalFramesWritten
        writer = nil

        let samples = try samples()
        XCTAssertEqual(counted, Int64(samples.count))
        assertInPlace(samples, seconds: seconds)
    }

    /// Twenty seconds of debt: paid in parts of 5 s, so no callback writes it
    /// all, and what comes meanwhile stays behind it.
    func testALongDebtIsPaidInPartsAndInOrder() throws {
        try XCTSkipIf(Self.smallDisk != nil, "the size limit is enough here")
        let format = try Self.format(2)
        let start = mach_absolute_time() - MicrophoneCapture.hostTicks(fromSeconds: 23)
        var writer: SystemAudioWriter? = SystemAudioWriter(
            file: try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false),
            tapFormat: format, captureStartHostTime: start
        )
        let tone = try Self.tone(format)
        var steps: [Int64] = []
        for i in 0 ..< 2300 {
            if i == 100 { Self.limitFiles(to: 4096 + 48000 * 8) }
            if i == 2100 { Self.limitFiles(to: nil) }
            var time = AudioTimeStamp()
            time.mSampleTime = Double(i * Self.block)
            time.mHostTime = start + MicrophoneCapture.hostTicks(fromSeconds: Double(i * Self.block) / Self.rate)
            let before = writer?.totalFramesWritten ?? 0
            writer?.writeAudio(from: tone.audioBufferList, inputTime: &time)
            if i >= 2100 { steps.append((writer?.totalFramesWritten ?? 0) - before) }
        }
        XCTAssertLessThanOrEqual(steps.max() ?? 0, 48000 * 5 + Int64(Self.block))
        XCTAssertEqual(steps.filter { $0 > Int64(Self.block) }.count, 5, "4 parts of 5 s and what came meanwhile")
        XCTAssertEqual(writer?.writeHealth, RecordingWriteHealth(failing: false, lostAudio: true), "paid in full")
        writer?.finish()
        let seconds = MicrophoneCapture.seconds(fromHostTicks: mach_absolute_time() - start)
        writer = nil

        let samples = try samples()
        XCTAssertEqual(Double(samples.count) / Self.rate, seconds, accuracy: 0.1)
        XCTAssertEqual(level(samples, from: 1.02, to: 20.9), 0, accuracy: 0.01)
        XCTAssertEqual(level(samples, from: 21.1, to: 22.9), 0.5, accuracy: 0.01)
    }

    /// An hour without a place to write, then a few megabytes: the silence owed
    /// takes no room, and what is said next is where it was said. The volume here
    /// or the small image; one without holes in files is not this case.
    func testAnHourOfLostSoundTakesNoRoom() throws {
        let folder = url.deletingLastPathComponent()
        try XCTSkipUnless(SilenceHoles.supported(at: folder), "no holes in files on this volume")
        for channels: AVAudioChannelCount in [2, 1] {
            let format = try Self.format(channels)
            let frameBytes = 4 * Int(channels)
            let lost = 3600.0
            // Times ahead of the clock: nothing is padded at the end, and a
            // freshly started machine has no hour behind it.
            let start = mach_absolute_time()
            var health: () -> RecordingWriteHealth = { RecordingWriteHealth() }
            var total: () -> Int64 = { 0 }
            var end = 0
            var counted: Int64 = 0
            try autoreleasepool {
                let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
                let tone = try Self.tone(format)
                let feed: (Int, UInt64) -> Void
                var finish: () -> Void = {}
                if channels == 2 {
                    let writer = SystemAudioWriter(file: file, tapFormat: format, captureStartHostTime: start)
                    feed = { block, hostTime in
                        var time = AudioTimeStamp()
                        time.mSampleTime = Double(block * Self.block)
                        time.mHostTime = hostTime
                        writer.writeAudio(from: tone.audioBufferList, inputTime: &time)
                    }
                    finish = { writer.finish() }
                    (health, total) = ({ writer.writeHealth }, { writer.totalFramesWritten })
                } else {
                    let state = TapState()
                    state.setCaptureStart(start)
                    state.expectFirstFrame(after: "start")
                    let tap = try MicrophoneCapture.tapBlock(from: format, to: format, outputFile: file, state: state)
                    feed = { _, hostTime in tap(tone, AVAudioTime(hostTime: hostTime)) }
                    (health, total) = ({ state.writeHealth }, { state.framesWritten })
                }
                func at(_ block: Int) { feed(block, start + MicrophoneCapture.hostTicks(fromSeconds: Double(block) / 100)) }

                for block in 0 ..< 100 { at(block) }
                if let image = Self.smallDisk { Self.fill(image) } else { Self.limitFiles(to: 4096 + 48000 * frameBytes) }
                for block in 100 ..< 110 { at(block) }
                XCTAssertTrue(health().failing)
                if let image = Self.smallDisk { Self.clear(image) } else { Self.limitFiles(to: nil) }
                // The hour passes in one step: the stream says so itself.
                end = Int(lost * 100)
                var paying = 0
                while health().failing, paying < 5000 {
                    at(end)
                    end += 1
                    paying += 1
                    if Self.smallDisk != nil { usleep(10_000) } // the pace of a device
                }
                XCTAssertFalse(health().failing, "paid in \(paying) callbacks")
                for block in end ..< end + 100 { at(block) }
                end += 100
                finish()
                counted = total()
                (health, total) = ({ RecordingWriteHealth() }, { 0 }) // lets the file go: its header is final then
            }

            var info = stat()
            stat(url.path, &info)
            XCTAssertLessThan(info.st_blocks * 512, 40_000_000, "\(channels) ch, of \(info.st_size >> 20) MB")
            let file = try AVAudioFile(forReading: url)
            XCTAssertEqual(file.length, counted)
            XCTAssertEqual(Double(file.length) / Self.rate, Double(end) / 100, accuracy: 0.05)
            // Whole, to the last frame.
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1 << 20))
            var read: Int64 = 0
            while file.framePosition < file.length {
                try file.read(into: buffer)
                guard buffer.frameLength > 0 else { break }
                read += Int64(buffer.frameLength)
            }
            XCTAssertEqual(read, file.length)
            func sample(_ second: Double) throws -> Float {
                file.framePosition = AVAudioFramePosition(second * Self.rate)
                try file.read(into: buffer, frameCount: 1)
                return buffer.floatChannelData![0][0]
            }
            XCTAssertEqual(try sample(0.5), 0.5)
            XCTAssertEqual(try sample(lost / 2), 0)
            XCTAssertEqual(try sample(lost - 1), 0)
            XCTAssertEqual(try sample(Double(end) / 100 - 0.9), 0.5, "what is said after it is in its place")
            XCTAssertEqual(try sample(Double(end) / 100 - 0.1), 0.5)
            try FileManager.default.removeItem(at: url)
        }
    }

    /// A hole is made only where the file reads as zeros.
    func testAHoleNeverCostsASound() throws {
        try XCTSkipUnless(SilenceHoles.supported(at: url.deletingLastPathComponent()), "no holes in files on this volume")
        var bytes = Data(count: 1 << 20)
        bytes[500_000] = 1
        try bytes.write(to: url)
        let holes = try XCTUnwrap(SilenceHoles(url: url))
        holes.release(0 ..< holes.fileSize, wait: true)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        holes.release(0 ..< 400_000, wait: true)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        var info = stat()
        stat(url.path, &info)
        XCTAssertLessThan(info.st_blocks * 512, 1 << 20, "the silent part is given back")
    }

    /// Stopped while the disk is still full: the file is what it was.
    func testWhatWasWrittenBeforeStaysReadable() throws {
        let format = try Self.format(1)
        let state = TapState()
        state.setCaptureStart(mach_absolute_time() - MicrophoneCapture.hostTicks(fromSeconds: 3))
        state.expectFirstFrame(after: "start")
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let tap = try MicrophoneCapture.tapBlock(from: format, to: format, outputFile: file, state: state)
            let tone = try Self.tone(format)
            record(bytesPerSecond: 48000 * 4, neverCleared: true) { _, hostTime in tap(tone, AVAudioTime(hostTime: hostTime)) }
        }
        XCTAssertEqual(state.writeHealth, RecordingWriteHealth(failing: true, lostAudio: true))
        let samples = try samples()
        XCTAssertEqual(state.framesWritten, Int64(samples.count))
        XCTAssertGreaterThan(Double(samples.count) / Self.rate, 0.9)
        XCTAssertEqual(level(samples, from: 0.1, to: 0.9), 0.5, accuracy: 0.01)
    }

    func testLowSpaceIsSaidBeforeARecording() throws {
        XCTAssertNil(RecordingSpace.warning(freeBytes: nil), "no telling is not a warning")
        XCTAssertNil(RecordingSpace.warning(freeBytes: 5_000_000_000))
        let warning = try XCTUnwrap(RecordingSpace.warning(freeBytes: 1_036_800_000))
        XCTAssertTrue(warning.hasPrefix("About 30 min of recording fit"), warning)
        XCTAssertNotNil(RecordingSpace.warning(freeBytes: 0))
        let free = try XCTUnwrap(RecordingSpace.freeBytes(at: Self.smallDisk ?? FileManager.default.temporaryDirectory))
        XCTAssertGreaterThan(free, 0)
        if let image = Self.smallDisk {
            XCTAssertNotNil(RecordingSpace.warning(freeBytes: free))
            Self.fill(image)
            // A full APFS volume still reports a couple of megabytes.
            let left = RecordingSpace.freeBytes(at: image)
            XCTAssertLessThan(try XCTUnwrap(left), RecordingSpace.bytesToResume(lost: 0, bytesPerSecond: 48000 * 4, silenceIsFree: true))
            XCTAssertTrue(RecordingWriteHealth.bannerMessage(freeBytes: left, lostSeconds: 0, silenceIsFree: true).hasPrefix("The disk is full"))
        }
    }

    /// AVAudioFile answers −40 whatever happened: the free space tells.
    func testTheCauseIsNamedByTheFreeSpace() {
        func message(_ free: Int64?, after seconds: Double = 0, holes: Bool = false) -> String {
            RecordingWriteHealth.bannerMessage(freeBytes: free, lostSeconds: seconds, silenceIsFree: holes)
        }
        XCTAssertTrue(message(0).hasPrefix("The disk is full. Free up at least"))
        XCTAssertFalse(message(9_000_000_000).contains("full"))
        XCTAssertFalse(message(nil).contains("full"))
        XCTAssertTrue(message(1_000_000_000, after: 3600).hasPrefix("The disk is full"), "not enough for an hour of silence")
        XCTAssertFalse(message(1_000_000_000, after: 3600, holes: true).contains("full"), "that hour takes no room")
        XCTAssertFalse(message(0, holes: true).contains("longer"))
    }

    /// An hour of silence is 1.4 GB on the call's track where files have no
    /// holes: out of 100 freed megabytes it would only fill the disk again.
    func testTheDebtWaitsForRoomToSpare() {
        let perSecond = 48000.0 * 8
        let hour = Int64(perSecond * 3600)
        XCTAssertEqual(RecordingSpace.bytesToResume(lost: hour, bytesPerSecond: perSecond, silenceIsFree: false), hour * 2 + 23_040_000)
        XCTAssertEqual(RecordingSpace.bytesToResume(lost: hour, bytesPerSecond: perSecond, silenceIsFree: true), 23_040_000)
    }

    /// Twenty failures of 0.2 s: each was under the threshold that hides the
    /// restart of an input, so the microphone track lost them all, 4 s in sum,
    /// while the call's track made up every one.
    func testShortFailuresAddUpToNothing() throws {
        try XCTSkipIf(Self.smallDisk != nil, "the size limit is enough here")
        let format = try Self.format(1)
        let state = TapState()
        let start = mach_absolute_time() - MicrophoneCapture.hostTicks(fromSeconds: 20)
        state.setCaptureStart(start)
        state.expectFirstFrame(after: "start")
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            let tap = try MicrophoneCapture.tapBlock(from: format, to: format, outputFile: file, state: state)
            let tone = try Self.tone(format)
            for i in 0 ..< 2000 {
                if i % 100 == 50 { Self.limitFiles(to: 4096 + Int(state.framesWritten) * 4) }
                if i % 100 == 70 { Self.limitFiles(to: nil) }
                tap(tone, AVAudioTime(hostTime: start + MicrophoneCapture.hostTicks(fromSeconds: Double(i) / 100)))
            }
        }
        XCTAssertEqual(state.writeHealth, RecordingWriteHealth(failing: false, lostAudio: true))
        XCTAssertEqual(Double(try samples().count) / Self.rate, 20, accuracy: 0.05)
    }

    func testAWarningThatGoesLeavesTheOthers() {
        func line(_ notSaved: Bool, _ silent: Bool, _ chopped: Bool) -> String? {
            RecordingWriteHealth.statusLine(notSaved: notSaved, silentCall: silent, choppedCall: chopped)
        }
        XCTAssertEqual(line(true, true, false), RecordingWriteHealth.menuLine)
        XCTAssertEqual(line(true, false, false), RecordingWriteHealth.menuLine, "the call sounded, the disk is still full")
        XCTAssertEqual(line(false, false, true), TapChopDetector.menuLine)
        XCTAssertNil(line(false, false, false))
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
                    XCTAssertLessThan(age, 5, "the input is alive: the watchdog must not leave it")
                }
            }
        }
        XCTAssertEqual(state.writeHealth, RecordingWriteHealth(failing: false, lostAudio: true))

        let samples = try samples()
        XCTAssertEqual(state.framesWritten, Int64(samples.count))
        assertInPlace(samples)
    }
}
