import Foundation

/// One of the models Vedivox loads at launch, in the order it loads them.
enum ModelLoadStage: String, Sendable, Equatable, CaseIterable {
    case transcription
    case diarization
    /// The streaming model behind dictation's live text.
    case liveDictation

    var displayName: String {
        switch self {
        case .transcription: "transcription model"
        case .diarization: "speaker model"
        case .liveDictation: "live dictation model"
        }
    }
}

/// What a loader is doing with its model, as one report.
///
/// Download and preparation are told apart: the download has real byte
/// progress, preparation (CoreML compiling the model for this Mac) has none.
/// FluidAudio's single `fractionCompleted` mixed the two — the download took
/// 0–50 %, so on a cached launch the banner jumped to 50 % and stood there
/// for the whole compile.
struct ModelLoadProgress: Sendable, Equatable {
    enum Activity: Sendable, Equatable {
        /// Bytes fraction in [0, 1], or nil while the size is unknown.
        case downloading(fraction: Double?)
        case preparing
        case finished(succeeded: Bool)
    }

    let stage: ModelLoadStage
    let activity: Activity
    /// What the crash guard decided for this load (`ModelLoadGuard`).
    var recovery: ModelLoadGuard.Plan = .normal
}

/// A model load the banner shows: what it is doing, and for preparation how
/// far along it is by the time the same step took last time on this Mac.
struct ModelLoadStep: Equatable {
    let stage: ModelLoadStage
    let startedAt: Date
    private(set) var activity: ModelLoadProgress.Activity = .preparing
    private(set) var recovery: ModelLoadGuard.Plan = .normal
    /// A download happened in this run, so the compile is a cold one.
    private(set) var downloaded = false
    /// When the current preparation began; nil while downloading.
    private(set) var preparingSince: Date?
    /// Seconds the preparation took last time, nil before the first measure.
    private(set) var estimate: TimeInterval?

    init(stage: ModelLoadStage, startedAt: Date) {
        self.stage = stage
        self.startedAt = startedAt
    }

    /// Applies a report. `estimate(cold)` looks up the last measure of this
    /// step's preparation, after a download (`cold`) or from a warm cache.
    mutating func apply(
        _ report: ModelLoadProgress,
        now: Date,
        estimate lookup: (_ cold: Bool) -> TimeInterval?
    ) {
        recovery = report.recovery
        switch report.activity {
        case .downloading:
            downloaded = true
            preparingSince = nil
        case .preparing:
            if preparingSince == nil {
                preparingSince = now
                estimate = lookup(downloaded)
            }
        case .finished:
            break
        }
        activity = report.activity
    }

    /// Seconds the preparation took, to store as the next estimate; nil when
    /// the step never prepared.
    func preparationSeconds(finishedAt now: Date) -> TimeInterval? {
        preparingSince.map { now.timeIntervalSince($0) }
    }

    /// Progress of the preparation against the estimate. Stops short of the
    /// end: a bar at 100 % that keeps waiting reads as a hang.
    func preparingFraction(now: Date) -> Double? {
        guard let preparingSince, let estimate, estimate > 0 else { return nil }
        return min(now.timeIntervalSince(preparingSince) / estimate, 0.95)
    }

    /// Seconds left by the estimate, nil without one or once it has passed.
    func secondsLeft(now: Date) -> TimeInterval? {
        guard let preparingSince, let estimate else { return nil }
        let left = estimate - now.timeIntervalSince(preparingSince)
        return left > 0 ? left : nil
    }

    /// Preparation has run past the time it took last time.
    func isOverdue(now: Date) -> Bool {
        guard let preparingSince, let estimate else { return false }
        return now.timeIntervalSince(preparingSince) > estimate
    }
}

/// The last preparation time of each step on this Mac, cold and warm apart:
/// the first compile after a download took 195 s on one Mac where a cached
/// launch takes 32–35 s.
struct ModelPrepareTimes {
    var defaults: UserDefaults = .standard

    private static func key(_ stage: ModelLoadStage, cold: Bool) -> String {
        "modelPrepareSeconds.\(stage.rawValue).\(cold ? "cold" : "warm")"
    }

    func seconds(_ stage: ModelLoadStage, cold: Bool) -> TimeInterval? {
        let value = defaults.double(forKey: Self.key(stage, cold: cold))
        return value > 0 ? value : nil
    }

    func record(_ seconds: TimeInterval, for stage: ModelLoadStage, cold: Bool) {
        defaults.set(seconds, forKey: Self.key(stage, cold: cold))
    }
}

/// What the loading banner says about a step.
struct ModelLoadingText: Equatable {
    let title: String
    let message: String?
    /// The bar's value; nil shows a spinner instead.
    let fraction: Double?
    /// Percentages are real for a download only; a preparation bar is an estimate.
    let showsPercent: Bool
    let symbol: String

    init(step: ModelLoadStep, now: Date) {
        let name = step.stage.displayName
        var notes: [String] = []
        switch step.activity {
        case let .downloading(fraction):
            title = step.recovery == .redownload
                ? "The \(name) failed to load last time — downloading a fresh copy…"
                : "Downloading the \(name)…"
            self.fraction = fraction
            showsPercent = fraction != nil
            symbol = "arrow.down.circle"
        case .preparing, .finished:
            switch step.recovery {
            case .clearCache: title = "The \(name) failed to load last time — preparing it again…"
            case .redownload: title = "The \(name) failed to load last time — preparing the fresh copy…"
            case .normal, .withoutNeuralEngine: title = "Preparing the \(name)…"
            }
            if step.isOverdue(now: now) {
                notes.append("Taking longer than usual")
                fraction = nil
            } else if let left = step.secondsLeft(now: now) {
                notes.append(Self.timeLeft(left))
                fraction = step.preparingFraction(now: now)
            } else {
                notes.append(step.downloaded
                    ? "Compiling it for this Mac — the first time can take several minutes"
                    : "Compiling it for this Mac")
                fraction = nil
            }
            showsPercent = false
            symbol = "cpu"
        }
        if step.recovery == .withoutNeuralEngine {
            notes.append("Running without the Neural Engine — it crashed on this Mac")
        }
        message = notes.isEmpty ? nil : notes.joined(separator: " · ")
    }

    static func timeLeft(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return "About \(max(Int(seconds.rounded(.up)), 1)) s left" }
        return "About \(Int((seconds / 60).rounded(.up))) min left"
    }
}
