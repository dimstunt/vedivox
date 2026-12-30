import FluidAudio
import XCTest

/// The crash guard around model loads: a load that never came back is
/// retried once from a fresh download, then without the Neural Engine.
final class ModelLoadGuardTests: XCTestCase {
    private var file: URL!

    override func setUp() {
        file = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModelLoadGuardTests-\(UUID().uuidString)/model-loading.json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    /// A new guard each time: every launch reads the file afresh.
    private var loadGuard: ModelLoadGuard { ModelLoadGuard(file: file) }

    func testLoadsThatComeBackAreNormal() {
        XCTAssertEqual(loadGuard.begin(.transcription), .normal)
        loadGuard.end(.transcription, succeeded: true)
        XCTAssertEqual(loadGuard.begin(.transcription), .normal)
        loadGuard.end(.transcription, succeeded: false)
        XCTAssertEqual(loadGuard.begin(.transcription), .normal, "an error is not a crash")
    }

    /// Deaths in a row climb: cache, fresh download, no Neural Engine.
    func testDeathsInARowClimbTheLadder() {
        _ = loadGuard.begin(.transcription) // the launch dies here
        XCTAssertEqual(loadGuard.begin(.transcription), .clearCache, "a kill or a sleep must not cost a 1 GB download")
        XCTAssertEqual(loadGuard.begin(.transcription), .redownload)
        XCTAssertEqual(loadGuard.begin(.transcription), .withoutNeuralEngine)
        loadGuard.end(.transcription, succeeded: true)
        XCTAssertEqual(loadGuard.begin(.transcription), .withoutNeuralEngine, "stays off: back on it, it dies again")
        _ = loadGuard.begin(.transcription)
        XCTAssertEqual(loadGuard.begin(.transcription), .withoutNeuralEngine, "never downloads forever")
    }

    /// A load that comes back resets the count, on the cache rung and on the download rung.
    func testLoadThatComesBackResets() {
        _ = loadGuard.begin(.diarization)
        XCTAssertEqual(loadGuard.begin(.diarization), .clearCache)
        loadGuard.end(.diarization, succeeded: true)
        XCTAssertEqual(loadGuard.begin(.diarization), .normal)
        XCTAssertEqual(loadGuard.begin(.diarization), .clearCache, "a later death starts from the bottom")
        XCTAssertEqual(loadGuard.begin(.diarization), .redownload)
        loadGuard.end(.diarization, succeeded: true)
        _ = loadGuard.begin(.diarization)
        XCTAssertEqual(loadGuard.begin(.diarization), .clearCache)
    }

    /// An error between deaths (no network for the fresh copy) neither resets
    /// the count nor repeats the rung it got.
    func testFailedLoadKeepsTheCount() {
        _ = loadGuard.begin(.transcription)
        XCTAssertEqual(loadGuard.begin(.transcription), .clearCache)
        XCTAssertEqual(loadGuard.begin(.transcription), .redownload)
        loadGuard.end(.transcription, succeeded: false)
        XCTAssertEqual(loadGuard.begin(.transcription), .normal)
        XCTAssertEqual(loadGuard.begin(.transcription), .withoutNeuralEngine)
    }

    func testStagesAreApart() {
        _ = loadGuard.begin(.liveDictation)
        XCTAssertEqual(loadGuard.begin(.transcription), .normal)
        XCTAssertEqual(loadGuard.begin(.liveDictation), .clearCache)
    }

    /// Dictation and call translation load variants of one model: the one that
    /// loads well used to reset the count of the one that crashes the app.
    func testVariantsCountTheirDeathsApart() {
        for expected in [ModelLoadGuard.Plan.normal, .clearCache, .redownload, .withoutNeuralEngine] {
            _ = loadGuard.begin(.liveDictation, variant: "2240ms")
            loadGuard.end(.liveDictation, variant: "2240ms", succeeded: true)
            XCTAssertEqual(loadGuard.begin(.liveDictation, variant: "1120ms"), expected) // and dies here
        }
        XCTAssertEqual(loadGuard.begin(.liveDictation, variant: "2240ms"), .normal)
    }

    /// A Mac already kept off the Neural Engine stays off it after the update.
    func testAVariantStartsFromTheCountOfItsStage() {
        for _ in 0 ... 3 { _ = loadGuard.begin(.liveDictation) }
        loadGuard.end(.liveDictation, succeeded: true)
        XCTAssertEqual(loadGuard.begin(.liveDictation, variant: "1120ms"), .withoutNeuralEngine)
    }

    /// The death of the one model there was used to cost each variant its files.
    func testADeathBeforeTheUpdateIsAnsweredOnce() {
        for _ in 0 ... 1 { _ = loadGuard.begin(.liveDictation) }
        XCTAssertEqual(loadGuard.begin(.liveDictation, variant: "2240ms"), .redownload)
        loadGuard.end(.liveDictation, variant: "2240ms", succeeded: true)
        XCTAssertEqual(loadGuard.begin(.liveDictation, variant: "1120ms"), .normal)
    }

    /// Quit during a long first load: the app terminates normally and drops the marks.
    func testQuitIsNotACrash() {
        _ = loadGuard.begin(.transcription)
        _ = loadGuard.begin(.liveDictation)
        loadGuard.endAll()
        XCTAssertEqual(loadGuard.begin(.transcription), .normal)
        XCTAssertEqual(loadGuard.begin(.liveDictation), .normal)
    }
}

/// The banner's step: download with real percentages, preparation against
/// the time it took last time.
final class ModelLoadStepTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    private func report(_ activity: ModelLoadProgress.Activity, _ recovery: ModelLoadGuard.Plan = .normal) -> ModelLoadProgress {
        ModelLoadProgress(stage: .transcription, activity: activity, recovery: recovery)
    }

    func testPreparationRunsOnTheLastMeasure() {
        var step = ModelLoadStep(stage: .transcription, startedAt: t0)
        step.apply(report(.preparing), now: t0) { cold in cold ? 195 : 40 }
        XCTAssertEqual(step.estimate, 40)
        XCTAssertEqual(step.preparingFraction(now: t0.addingTimeInterval(10)), 0.25)
        XCTAssertEqual(step.secondsLeft(now: t0.addingTimeInterval(10)), 30)
        XCTAssertEqual(step.preparingFraction(now: t0.addingTimeInterval(39.9))!, 0.95, accuracy: 1e-9, "never sits full")
        XCTAssertFalse(step.isOverdue(now: t0.addingTimeInterval(39)))
        XCTAssertTrue(step.isOverdue(now: t0.addingTimeInterval(41)))
        XCTAssertEqual(step.preparationSeconds(finishedAt: t0.addingTimeInterval(33)), 33)
    }

    /// After a download the compile is a cold one, timed from its own start.
    func testDownloadThenColdPreparation() {
        var step = ModelLoadStep(stage: .transcription, startedAt: t0)
        step.apply(report(.preparing), now: t0) { _ in nil }
        step.apply(report(.downloading(fraction: 0.3)), now: t0.addingTimeInterval(5)) { _ in nil }
        XCTAssertNil(step.preparationSeconds(finishedAt: t0.addingTimeInterval(6)))
        step.apply(report(.preparing), now: t0.addingTimeInterval(100)) { cold in cold ? 195 : 40 }
        XCTAssertTrue(step.downloaded)
        XCTAssertEqual(step.estimate, 195)
        XCTAssertEqual(step.preparationSeconds(finishedAt: t0.addingTimeInterval(300)), 200)
    }

    func testTexts() {
        var step = ModelLoadStep(stage: .transcription, startedAt: t0)
        step.apply(report(.downloading(fraction: 0.42)), now: t0) { _ in nil }
        var text = ModelLoadingText(step: step, now: t0)
        XCTAssertEqual(text.title, "Downloading the transcription model…")
        XCTAssertEqual(text.fraction, 0.42)
        XCTAssertTrue(text.showsPercent)

        step = ModelLoadStep(stage: .diarization, startedAt: t0)
        step.apply(report(.preparing), now: t0) { _ in nil }
        text = ModelLoadingText(step: step, now: t0.addingTimeInterval(5))
        XCTAssertEqual(text.message, "Compiling it for this Mac")
        XCTAssertNil(text.fraction, "no measure yet: a spinner")

        step.apply(report(.preparing), now: t0) { _ in 30 } // estimate is taken once per preparation
        XCTAssertNil(step.estimate)

        step = ModelLoadStep(stage: .liveDictation, startedAt: t0)
        step.apply(report(.preparing, .withoutNeuralEngine), now: t0) { _ in 20 }
        text = ModelLoadingText(step: step, now: t0.addingTimeInterval(25))
        XCTAssertEqual(text.message, "Taking longer than usual · Running without the Neural Engine — it crashed on this Mac")
        XCTAssertNil(text.fraction, "past the estimate the bar would stand still: a spinner")

        step = ModelLoadStep(stage: .transcription, startedAt: t0)
        step.apply(report(.downloading(fraction: nil), .redownload), now: t0) { _ in nil }
        XCTAssertEqual(ModelLoadingText(step: step, now: t0).title, "The transcription model failed to load last time — downloading a fresh copy…")
        XCTAssertNil(ModelLoadingText(step: step, now: t0).fraction)

        step = ModelLoadStep(stage: .transcription, startedAt: t0)
        step.apply(report(.preparing, .clearCache), now: t0) { _ in nil }
        XCTAssertEqual(ModelLoadingText(step: step, now: t0).title, "The transcription model failed to load last time — preparing it again…")

        XCTAssertEqual(ModelLoadingText.timeLeft(0.2), "About 1 s left")
        XCTAssertEqual(ModelLoadingText.timeLeft(150), "About 3 min left")
    }

    func testPrepareTimesKeepColdAndWarmApart() {
        let times = ModelPrepareTimes(defaults: UserDefaults(suiteName: "ModelPrepareTimes-\(UUID().uuidString)")!)
        XCTAssertNil(times.seconds(.transcription, cold: false))
        times.record(195, for: .transcription, cold: true)
        times.record(33, for: .transcription, cold: false)
        XCTAssertEqual(times.seconds(.transcription, cold: true), 195)
        XCTAssertEqual(times.seconds(.transcription, cold: false), 33)
        XCTAssertNil(times.seconds(.diarization, cold: false))
    }
}

/// Vedivox's own models folder and FluidAudio's reports.
final class ModelStoreTests: XCTestCase {
    func testMoveInTakesOnlyOurFoldersAndKeepsExisting() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("ModelStoreTests-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        let legacy = base.appendingPathComponent("FluidAudio/Models")
        let root = base.appendingPathComponent("data/models")
        for name in [ModelStore.folderName(.transcription), ModelStore.folderName(.diarization), "someone-elses-model"] {
            try fm.createDirectory(at: legacy.appendingPathComponent(name), withIntermediateDirectories: true)
            try Data(name.utf8).write(to: legacy.appendingPathComponent("\(name)/weights.bin"))
        }
        // Already in place: stays as it is, the shared one is left alone.
        try fm.createDirectory(at: ModelStore.folder(.diarization, in: root), withIntermediateDirectories: true)

        XCTAssertEqual(ModelStore.moveIn(from: legacy, to: root), [ModelStore.folderName(.transcription)])
        XCTAssertTrue(fm.fileExists(atPath: ModelStore.folder(.transcription, in: root).appendingPathComponent("weights.bin").path))
        XCTAssertFalse(fm.fileExists(atPath: ModelStore.folder(.transcription, in: legacy).path))
        XCTAssertTrue(fm.fileExists(atPath: ModelStore.folder(.diarization, in: legacy).path))
        XCTAssertTrue(fm.fileExists(atPath: legacy.appendingPathComponent("someone-elses-model").path))
        XCTAssertEqual(ModelStore.moveIn(from: legacy, to: root), [], "once")
    }

    /// The live-dictation variants carry no revision check of FluidAudio's own.
    func testOtherRevisionIsDroppedUnmarkedIsAdopted() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ModelStoreTests-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let folder = ModelStore.folder(.liveDictation, in: root)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        XCTAssertFalse(ModelStore.dropIfOtherRevision(.liveDictation, revision: "new", in: root), "no mark: adopted")
        ModelStore.markRevision(.liveDictation, revision: "new", in: root)
        XCTAssertFalse(ModelStore.dropIfOtherRevision(.liveDictation, revision: "new", in: root))
        XCTAssertTrue(ModelStore.dropIfOtherRevision(.liveDictation, revision: "newer", in: root) {
            try? fm.removeItem(at: $0)
        })
        XCTAssertFalse(fm.fileExists(atPath: folder.path))
    }

    /// FluidAudio's fraction spends 0–0.5 on the download and the rest on
    /// compiling; the banner gets the download's own bytes fraction.
    func testActivityFromFluidAudioPhases() {
        func activity(_ fraction: Double, _ phase: DownloadPhase, weight: Double = 0.5) -> ModelLoadProgress.Activity? {
            ModelStore.activity(DownloadProgress(fractionCompleted: fraction, phase: phase), downloadWeight: weight)
        }
        XCTAssertNil(activity(0, .listing))
        XCTAssertEqual(activity(0.2, .downloading(completedFiles: 1, totalFiles: 4)), .downloading(fraction: 0.4))
        XCTAssertEqual(activity(0.5, .downloading(completedFiles: 0, totalFiles: 0)), .preparing, "cached: nothing downloads")
        XCTAssertEqual(activity(0.62, .compiling(modelName: "Encoder")), .preparing)
        XCTAssertEqual(activity(0.3, .downloading(completedFiles: 2, totalFiles: 9), weight: 1), .downloading(fraction: 0.3))
    }
}
