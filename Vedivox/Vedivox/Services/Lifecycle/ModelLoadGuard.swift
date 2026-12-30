import Foundation

/// Remembers which model was loading when the app died, so the next launch
/// does not walk into the same crash.
///
/// CoreML can crash the process while it loads a damaged model (seen on one
/// Mac: `EXC_BAD_ACCESS` in the Neural Engine compiler on every launch, ~1 s
/// in; a fresh download of the models fixed it). A crash runs no code of
/// ours, so the mark is set before the load and cleared after it: a mark
/// found at launch means the last load of that model never came back.
///
/// Deaths in a row on one model climb a ladder, cheapest first, because a
/// kill, a sleep or a power cut during a long compile leaves the same mark
/// as a crash: the first only drops CoreML's compiled-model cache, the
/// second moves the model's files to the Trash and downloads them again
/// (up to 1 GB), the third and later load it without the Neural Engine,
/// and that one stays. A load that comes back resets the count. A normal
/// quit clears the marks (`endAll`), so quitting during a long first load
/// is not taken for a crash.
///
/// A file in the data directory, not UserDefaults: a copy of the app run on
/// a test data directory must not trip the marks of the real one.
struct ModelLoadGuard {
    enum Plan: String, Sendable, Equatable, Codable {
        case normal
        /// The last load of this model died: compile it afresh.
        case clearCache
        /// It died again after that: its files go and come again.
        case redownload
        /// It died on a fresh download too: no Neural Engine, from then on.
        case withoutNeuralEngine

        static func rung(_ deaths: Int) -> Plan {
            switch deaths {
            case ...0: .normal
            case 1: .clearCache
            case 2: .redownload
            default: .withoutNeuralEngine
            }
        }
    }

    private struct Entry: Codable, Equatable {
        var loading = false
        var crashes = 0
    }

    let file: URL

    static var shared: ModelLoadGuard {
        ModelLoadGuard(file: DataDirectory.root.appendingPathComponent("model-loading.json"))
    }

    /// The loads run concurrently (dictation's model next to the others).
    private static let lock = NSLock()

    /// Marks `stage` as loading and says how to load it. A stage with several
    /// models on disk counts each `variant` apart, or one that loads well
    /// would reset the count of one that crashes.
    func begin(_ stage: ModelLoadStage, variant: String? = nil) -> Plan {
        let key = Self.key(stage, variant)
        return update { entries in
            var entry = entries[key] ?? entries[stage.rawValue] ?? Entry()
            // Before variants a stage had one count. The first to load takes it
            // (dictation, whose it was, goes first at launch), so one death is
            // not answered twice; only «no Neural Engine» holds for them all.
            if entries[key] == nil, Plan.rung(entry.crashes) != .withoutNeuralEngine {
                entries[stage.rawValue] = nil
            }
            let plan: Plan
            if entry.loading {
                entry.crashes += 1
                plan = .rung(entry.crashes)
            } else {
                // The cache and download rungs were spent on the launch that
                // found the death; only the last one is kept.
                plan = Plan.rung(entry.crashes) == .withoutNeuralEngine ? .withoutNeuralEngine : .normal
            }
            entry.loading = true
            entries[key] = entry
            return plan
        }
    }

    /// The load came back, with or without the model. A load that worked
    /// resets the count, except off the Neural Engine: back on it, it dies
    /// again.
    func end(_ stage: ModelLoadStage, variant: String? = nil, succeeded: Bool) {
        let key = Self.key(stage, variant)
        update { entries in
            var entry = entries[key] ?? Entry()
            entry.loading = false
            if succeeded, Plan.rung(entry.crashes) != .withoutNeuralEngine { entry.crashes = 0 }
            entries[key] = entry
        }
    }

    private static func key(_ stage: ModelLoadStage, _ variant: String?) -> String {
        variant.map { "\(stage.rawValue)/\($0)" } ?? stage.rawValue
    }

    /// A normal termination: whatever was loading did not crash.
    func endAll() {
        update { entries in
            for key in entries.keys { entries[key]?.loading = false }
        }
    }

    private func update<T>(_ body: (inout [String: Entry]) -> T) -> T {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        var entries = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        let before = entries
        let result = body(&entries)
        if entries != before, let data = try? JSONEncoder().encode(entries) {
            // Written before the load starts: it has to survive the crash.
            try? FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try? data.write(to: file, options: .atomic)
        }
        return result
    }
}
