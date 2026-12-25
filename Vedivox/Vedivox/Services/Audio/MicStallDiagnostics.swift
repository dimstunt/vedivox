import Foundation

/// What the log needs to explain a microphone that stops by itself.
/// On macOS 26, December 2026, most stalls fell within two seconds of a call
/// starting or ending in another app, and the longest holes were the time the
/// rebuild waited for Core Audio. Which call it waits in was not known.

/// How long each step of a rebuild took: the hole in the track is the time
/// until the stall is noticed plus these.
struct LapTimes {
    private var last: ContinuousClock.Instant
    private var laps: [(name: String, duration: Duration)] = []

    init(at now: ContinuousClock.Instant = .now) {
        last = now
    }

    /// The time since the previous lap went into `name`.
    mutating func lap(_ name: String, at now: ContinuousClock.Instant = .now) {
        laps.append((name, now - last))
        last = now
    }

    /// "3310 ms: stop 20, device list 5, open 3250, start 35"
    var line: String {
        let total = laps.reduce(Duration.zero) { $0 + $1.duration }
        return "\(Self.ms(total)) ms: " + laps.map { "\($0.name) \(Self.ms($0.duration))" }.joined(separator: ", ")
    }

    private static func ms(_ duration: Duration) -> Int {
        Int(duration / .milliseconds(1))
    }
}

/// Which other processes use a microphone while one is recorded. Polled:
/// `MicUseChanges` stays quiet as long as Vedivox itself holds the device.
enum MicUsers {
    static let interval: Duration = .seconds(2)
    /// An answer slower than this means Core Audio was holding its clients.
    static let slowAnswer: Duration = .milliseconds(500)

    /// Runs until cancelled. Off the capture's actor: the queries block for as
    /// long as Core Audio does, and a rebuild must not wait behind them.
    static func watch() -> Task<Void, Never> {
        Task.detached(priority: .utility) {
            var known: [String]?
            while !Task.isCancelled {
                let asked = ContinuousClock.now
                let users = Set(AudioActivityMonitor().activeAudioProcesses().filter(\.isRunningInput).map {
                    $0.bundleIdentifier ?? $0.localizedName ?? "pid \($0.pid)"
                }).sorted()
                if let line = line(users: users, known: known, answeredIn: .now - asked) { Log.info(line) }
                known = users
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// nil when there is nothing new to say.
    static func line(users: [String], known: [String]?, answeredIn: Duration) -> String? {
        let slow = answeredIn >= slowAnswer
        guard users != known || slow else { return nil }
        let names = users.isEmpty ? "none" : users.joined(separator: ", ")
        return "Mic also used by: \(names)" + (slow ? "; Core Audio answered in \(Int(answeredIn / .milliseconds(1))) ms" : "")
    }
}
