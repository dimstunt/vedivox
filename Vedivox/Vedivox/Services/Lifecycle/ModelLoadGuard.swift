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
/// The first such crash gets the model's files moved to the Trash and
/// downloaded again; a crash after that loads the model without the Neural
/// Engine from then on, instead of downloading it forever. A normal quit
/// clears the marks (`endAll`), so quitting during a long first load is not
/// taken for a crash.
///
/// A file in the data directory, not UserDefaults: a copy of the app run on
/// a test data directory must not trip the marks of the real one.
struct ModelLoadGuard {
    enum Plan: String, Sendable, Equatable, Codable {
        case normal
        /// The last load of this model crashed: its files go and come again.
        case redownload
        /// It crashed after a fresh download too: no Neural Engine.
        case withoutNeuralEngine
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

    /// Marks `stage` as loading and says how to load it.
    func begin(_ stage: ModelLoadStage) -> Plan {
        update { entries in
            var entry = entries[stage.rawValue] ?? Entry()
            let plan: Plan
            if entry.loading {
                entry.crashes += 1
                plan = entry.crashes == 1 ? .redownload : .withoutNeuralEngine
            } else {
                plan = entry.crashes >= 2 ? .withoutNeuralEngine : .normal
            }
            entry.loading = true
            entries[stage.rawValue] = entry
            return plan
        }
    }

    /// The load came back, with or without the model. A load that worked
    /// after a re-download forgets the crash; one without the Neural Engine
    /// stays that way.
    func end(_ stage: ModelLoadStage, succeeded: Bool) {
        update { entries in
            var entry = entries[stage.rawValue] ?? Entry()
            entry.loading = false
            if succeeded, entry.crashes == 1 { entry.crashes = 0 }
            entries[stage.rawValue] = entry
        }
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
