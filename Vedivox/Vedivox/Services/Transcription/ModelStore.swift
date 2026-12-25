import CoreML
import FluidAudio
import Foundation

/// Where Vedivox keeps its speech models, and what happens around each load:
/// the log line before and after, the crash guard, the recovery it orders.
///
/// The models live in `<data directory>/models`. FluidAudio's default is
/// `~/Library/Application Support/FluidAudio/Models`, shared by every app
/// built on it and left behind when Vedivox is removed; every loader takes
/// a directory, so Vedivox passes its own.
enum ModelStore {
    static var root: URL { DataDirectory.subdirectory("models") }

    /// FluidAudio's shared location, where earlier versions downloaded to.
    static var legacyRoot: URL { MLModelConfigurationUtils.defaultModelsDirectory() }

    /// The folder a stage's files live in, under `root`.
    static func folderName(_ stage: ModelLoadStage) -> String {
        switch stage {
        case .transcription: Repo.parakeetV3.folderName
        case .diarization: Repo.diarizer.folderName
        case .liveDictation: Repo.nemotronMultilingual.folderName
        }
    }

    static func folder(_ stage: ModelLoadStage, in root: URL = root) -> URL {
        root.appendingPathComponent(folderName(stage), isDirectory: true)
    }

    // MARK: - Moving In

    /// Moves Vedivox's models out of FluidAudio's shared folder into `root`,
    /// once, by `rename`: instant on one volume, nothing downloaded again.
    /// Only the folders Vedivox uses; a folder already in `root` stays as it
    /// is and the shared one is left alone. Returns what moved.
    @discardableResult
    static func moveIn(from legacy: URL = legacyRoot, to root: URL = root) -> [String] {
        let fm = FileManager.default
        var moved: [String] = []
        for stage in ModelLoadStage.allCases {
            let from = folder(stage, in: legacy)
            let to = folder(stage, in: root)
            guard fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) else { continue }
            do {
                try fm.createDirectory(at: root, withIntermediateDirectories: true)
                try fm.moveItem(at: from, to: to)
                moved.append(folderName(stage))
            } catch {
                Log.error("Models: could not move \(folderName(stage)) into the data directory — \(error.localizedDescription)")
            }
        }
        return moved
    }

    /// At launch, on the real data directory only: a copy of the app on a
    /// test directory must not take the owner's models away.
    static func moveInAtLaunch() {
        guard DataDirectory.root.standardizedFileURL == DataDirectory.production.standardizedFileURL else { return }
        let moved = moveIn()
        if !moved.isEmpty { Log.info("Models: moved \(moved.joined(separator: ", ")) into \(root.path)") }
    }

    // MARK: - Revision

    /// FluidAudio checks the pinned revision of a whole-repo download
    /// (`.fluidaudio-revision`, files adopted by hash), but not of the
    /// live-dictation variants: those count as present once their
    /// `metadata.json` exists, so bumping the pin would keep the old files.
    /// Vedivox keeps its own mark there and drops a folder whose mark names
    /// another revision. A folder without a mark is adopted: nothing says it
    /// is wrong, and dropping it costs every user a 640 MB download.
    private static let revisionMarkName = ".vedivox-revision"

    /// Moves the stage's folder to the Trash (`discard`; a test deletes
    /// instead, or every run fills the user's Trash) when its mark names a
    /// revision other than `revision`. Returns whether it did.
    @discardableResult
    static func dropIfOtherRevision(
        _ stage: ModelLoadStage,
        revision: String,
        in root: URL = root,
        discard: (URL) -> Void = trash
    ) -> Bool {
        let folder = folder(stage, in: root)
        guard let mark = try? String(contentsOf: folder.appendingPathComponent(revisionMarkName), encoding: .utf8),
              mark.trimmingCharacters(in: .whitespacesAndNewlines) != revision else { return false }
        Log.info("Models: the \(stage.displayName) on disk is revision \(mark.prefix(8)), the app wants \(revision.prefix(8)) — downloading it again")
        discard(folder)
        return true
    }

    static func markRevision(_ stage: ModelLoadStage, revision: String, in root: URL = root) {
        try? Data((revision + "\n").utf8).write(to: folder(stage, in: root).appendingPathComponent(revisionMarkName), options: .atomic)
    }

    // MARK: - Around a Load

    typealias Report = @Sendable (ModelLoadProgress.Activity) -> Void

    /// Runs one model load inside the crash guard: asks it for the plan,
    /// reports `.preparing` first and `.finished` last, logs both ends.
    /// `body` gets the plan (its compute units are the body's to apply) and
    /// the report function for what happens in between. `variant` is the
    /// subfolder of the stage's folder, for a stage with several models.
    static func load<T>(
        _ stage: ModelLoadStage,
        variant: String? = nil,
        onProgress: (@Sendable (ModelLoadProgress) -> Void)?,
        isolation: isolated (any Actor)? = #isolation,
        _ body: (ModelLoadGuard.Plan, @escaping Report) async throws -> T
    ) async throws -> T {
        let startedAt = Date()
        let plan = begin(stage, variant)
        let report: Report = { activity in
            onProgress?(ModelLoadProgress(stage: stage, activity: activity, recovery: plan))
        }
        report(.preparing)
        do {
            let result = try await body(plan, report)
            end(stage, variant, startedAt: startedAt, error: nil)
            report(.finished(succeeded: true))
            return result
        } catch {
            end(stage, variant, startedAt: startedAt, error: error)
            report(.finished(succeeded: false))
            throw error
        }
    }

    /// Asks the crash guard and carries out its plan.
    private static func begin(_ stage: ModelLoadStage, _ variant: String?, guard loadGuard: ModelLoadGuard = .shared) -> ModelLoadGuard.Plan {
        let plan = loadGuard.begin(stage, variant: variant)
        switch plan {
        case .normal:
            break
        case .clearCache:
            Log.error("Models: the last launch died loading the \(stage.displayName) — dropping CoreML's compiled cache")
            dropCompiledCache()
        case .redownload:
            Log.error("Models: the \(stage.displayName) died loading twice in a row — moving its files to the Trash and downloading again")
            trash(variant.map { folder(stage).appendingPathComponent($0, isDirectory: true) } ?? folder(stage))
            dropCompiledCache()
        case .withoutNeuralEngine:
            Log.error("Models: the \(stage.displayName) crashed the app after a fresh download too — loading it without the Neural Engine")
        }
        return plan
    }

    private static func end(_ stage: ModelLoadStage, _ variant: String?, startedAt: Date, error: Error?, guard loadGuard: ModelLoadGuard = .shared) {
        loadGuard.end(stage, variant: variant, succeeded: error == nil)
        let seconds = String(format: "%.1f", Date().timeIntervalSince(startedAt))
        if let error {
            Log.error("Models: \(stage.displayName) failed to load after \(seconds) s — \(error.localizedDescription)")
        } else {
            Log.info("Models: \(stage.displayName) loaded in \(seconds) s")
        }
    }

    /// The log line before a load: if CoreML takes the process down, this is
    /// the last line, and it names the model.
    static func logLoading(_ stage: ModelLoadStage, from path: URL, units: MLComputeUnits?) {
        Log.info("Models: loading the \(stage.displayName) from \(path.path), compute units \(units.map(describe) ?? "default")")
    }

    /// Compute units for a load under `plan`: the caller's own choice unless
    /// the Neural Engine is out.
    static func computeUnits(_ plan: ModelLoadGuard.Plan, otherwise units: MLComputeUnits? = nil) -> MLComputeUnits? {
        plan == .withoutNeuralEngine ? .cpuAndGPU : units
    }

    /// A configuration carrying `units`, nil to keep the loader's default.
    static func configuration(_ units: MLComputeUnits?) -> MLModelConfiguration? {
        guard let units else { return nil }
        let config = MLModelConfiguration()
        config.computeUnits = units
        return config
    }

    /// CoreML's cache of models compiled for this Mac: it may hold the bad
    /// compile. Shared by all of the app's models and by every copy of the
    /// app with this bundle id; a dropped one costs a recompile, nothing else.
    private static func dropCompiledCache() {
        guard let bundleId = Bundle.main.bundleIdentifier,
              let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        try? FileManager.default.removeItem(at: caches.appendingPathComponent("\(bundleId)/com.apple.e5rt.e5bundlecache"))
    }

    /// To the Trash, not deleted: the files may be needed to tell what was wrong.
    static func trash(_ folder: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return }
        do {
            try fm.trashItem(at: folder, resultingItemURL: nil)
        } catch {
            Log.error("Models: could not move \(folder.path) to the Trash — \(error.localizedDescription); deleting it")
            try? fm.removeItem(at: folder)
        }
    }

    private static func describe(_ units: MLComputeUnits) -> String {
        switch units {
        case .cpuOnly: "cpuOnly"
        case .cpuAndGPU: "cpuAndGPU"
        case .cpuAndNeuralEngine: "cpuAndNeuralEngine"
        case .all: "all"
        @unknown default: "unknown"
        }
    }

    // MARK: - Progress

    /// FluidAudio's report as download or preparation. `downloadWeight` is
    /// the share of `fractionCompleted` the download takes in that call:
    /// 0.5 for a whole-repo load, 1 for a plain download. nil for reports
    /// that say nothing new (the listing).
    static func activity(_ progress: DownloadProgress, downloadWeight: Double) -> ModelLoadProgress.Activity? {
        switch progress.phase {
        case .listing:
            return nil
        case let .downloading(_, totalFiles) where totalFiles > 0:
            return .downloading(fraction: min(progress.fractionCompleted / downloadWeight, 1))
        case .downloading, .compiling:
            // Zero files: the cache was complete, nothing is downloading.
            return .preparing
        }
    }
}
