import Foundation

/// Info about a detected meeting, passed to the UI layer.
struct DetectedMeetingInfo: Sendable {
    let appBundleId: String
    let appName: String
    /// The series is resolved only when a recording starts: resolving it on
    /// detection left an empty series for every call that was not recorded.
    let calendarEvent: CalendarService.CalendarEvent?
    /// The meeting's name from the call's window or tab; looked for only without a calendar event.
    var windowTitle: String?
    var detectedAt = Date()

    var displayName: String {
        calendarEvent?.title ?? windowTitle ?? appName
    }
}

/// Orchestrates meeting detection from process, audio, and browser signals.
///
/// Polls every 5 seconds (every second around a native-app call, see
/// ``pollInterval(now:)``), combining signals from ``AudioActivityMonitor``,
/// ``ProcessMonitor``, and ``BrowserTabDetector``. When a meeting app (or
/// a Meet or Telemost tab in a browser) is both running and actively using audio, fires
/// ``onMeetingDetected``. After `silenceThreshold` of silence (a setting,
/// ``MeetingAutomation/endThreshold``), fires ``onMeetingEnded``.
actor MeetingDetector {
    private let audioMonitor = AudioActivityMonitor()
    private let browserDetector = BrowserTabDetector()
    private var scriptHealth = BrowserScriptHealth()
    private let calendarService: CalendarService

    private var pollTask: Task<Void, Never>?
    private var micWatch: Task<Void, Never>?
    /// A poll is running, and one more was asked for meanwhile.
    private var isPolling = false
    private var pollAgain = false
    private var currentDetection: DetectedMeetingInfo?
    private var silenceSince: Date?
    private var silenceThreshold = MeetingAutomation.defaultEndThreshold
    private var lastEndedAt: Date?
    /// When to look at the window once more: at detection it can still be the join screen.
    private var titleRetryAt: Date?

    /// When to look again after a look that gave no name. Zoom shows the topic only
    /// while its top bar does, so it is asked on every poll for five minutes.
    static func titleRetry(appId: String, detectedAt: Date, now: Date) -> Date? {
        let since = now.timeIntervalSince(detectedAt)
        if appId == ZoomMuteReader.bundleId { return since < 300 ? now : nil }
        return since < 30 ? detectedAt.addingTimeInterval(30) : nil
    }

    /// Callbacks fired on MainActor when detection state changes.
    private var onMeetingDetected: (@MainActor @Sendable (DetectedMeetingInfo) -> Void)?
    private var onMeetingTitled: (@MainActor @Sendable (DetectedMeetingInfo) -> Void)?
    private var onMeetingEnded: (@MainActor @Sendable () -> Void)?

    /// All known meeting app bundle IDs.
    static let allTargetAppIds = Set(ProcessMonitor.callApps.keys)

    /// Whether the app is in a call now, given the apps that run the mic and the
    /// apps that play. A meeting app needs the mic: playback alone is a video.
    /// A messenger needs both: the mic alone is a voice message being recorded.
    static func isInCall(_ bundleId: String, input: Set<String>, output: Set<String>) -> Bool {
        input.contains(bundleId) && (ProcessMonitor.messengerApps[bundleId] == nil || output.contains(bundleId))
    }

    static let googleMeetId = WebMeetingService.googleMeet.id

    /// Browsers worth asking about a call tab: none while every tab-detected
    /// service is switched off in Settings, otherwise the ones playing audio.
    static func meetCandidateBrowsers(
        activeBundleIds: Set<String>,
        runningBrowsers: Set<String>,
        enabledApps: Set<String>
    ) -> Set<String> {
        guard WebMeetingService.all.contains(where: { enabledApps.contains($0.id) }) else { return [] }
        return activeBundleIds.intersection(runningBrowsers)
    }

    private static let targetAppNames = ProcessMonitor.callApps

    private static let browserApps = ProcessMonitor.browserApps

    /// Every service id a Settings toggle can enable: the apps and the tab-detected services.
    static let allServiceIds = allTargetAppIds.union(WebMeetingService.all.map(\.id))

    /// Configuration (set from user settings).
    var enabledApps: Set<String> = MeetingDetector.allServiceIds
    var watchedCalendarIDs: [String] = []
    var isEnabled: Bool = true

    init(calendarService: CalendarService) {
        self.calendarService = calendarService
    }

    /// Update detection configuration from user settings.
    func updateConfig(enabledApps: Set<String>, watchedCalendarIDs: [String], endThreshold: TimeInterval) {
        self.enabledApps = enabledApps
        self.watchedCalendarIDs = watchedCalendarIDs
        self.silenceThreshold = endThreshold
    }

    func setCallbacks(
        onDetected: @escaping @MainActor @Sendable (DetectedMeetingInfo) -> Void,
        onTitled: @escaping @MainActor @Sendable (DetectedMeetingInfo) -> Void,
        onEnded: @escaping @MainActor @Sendable () -> Void
    ) {
        self.onMeetingDetected = onDetected
        self.onMeetingTitled = onTitled
        self.onMeetingEnded = onEnded
    }

    func start(processMonitor: ProcessMonitor) {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let interval = await self?.pollInterval(now: Date()) else { return }
                try? await Task.sleep(for: .seconds(interval))
                guard let self else { return }
                await self.pollOnce(processMonitor)
            }
        }
        // The moment a mic is taken, look without waiting for the tick. The process
        // flags settle a moment after the device starts, a messenger's playback later
        // still: three looks over two seconds, fewer once the call is seen.
        micWatch = Task { [weak self] in
            for await _ in MicUseChanges.stream() {
                Log.debug("Meeting detection: a mic changed hands, looking now")
                for delay in [300, 700, 1000] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard let self, !Task.isCancelled else { return }
                    await self.pollOnce(processMonitor)
                    if await self.isDetecting { break }
                }
            }
        }
    }

    private var isDetecting: Bool { currentDetection != nil }

    /// One poll at a time: the tick and the mic signal can ask together, and two
    /// polls interleaved at an await would both announce the same meeting.
    private func pollOnce(_ processMonitor: ProcessMonitor) async {
        guard !isPolling else {
            pollAgain = true
            return
        }
        isPolling = true
        defer { isPolling = false }
        repeat {
            pollAgain = false
            await poll(processMonitor: processMonitor)
        } while pollAgain && !Task.isCancelled
    }

    /// 1 s during a native-app call and for a minute after its end, so a short
    /// auto stop is not 5 s late and a call that comes back is seen at once.
    /// Browser calls stay at 5 s: each poll asks every tab over Apple Events.
    private func pollInterval(now: Date) -> Int {
        if let currentDetection { return Self.allTargetAppIds.contains(currentDetection.appBundleId) ? 1 : 5 }
        if let lastEndedAt, now.timeIntervalSince(lastEndedAt) < 60 { return 1 }
        return 5
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        micWatch?.cancel()
        micWatch = nil
        currentDetection = nil
        silenceSince = nil
    }

    // MARK: - Polling

    private func poll(processMonitor: ProcessMonitor) async {
        guard isEnabled else { return }

        let activeAudio = audioMonitor.activeAudioProcesses()

        // Build sets of active bundle IDs, normalized from helpers to parent apps.
        // For native meeting apps we require microphone (input) activity to avoid
        // false positives from video/audio playback inside Slack/Zoom.
        var activeBundleIds = Set<String>()
        var activeInputBundleIds = Set<String>()
        var activeOutputBundleIds = Set<String>()
        for info in activeAudio {
            guard let bid = info.bundleIdentifier else { continue }
            let normalized = Self.normalizeHelperBundleId(bid)
            activeBundleIds.insert(normalized)
            if info.isRunningInput {
                activeInputBundleIds.insert(normalized)
            }
            if info.isRunningOutput {
                activeOutputBundleIds.insert(normalized)
            }
        }

        // Read MainActor-isolated properties.
        let runningTargets = await processMonitor.runningTargetApps
        let runningBrowsers = await processMonitor.runningBrowsers

        // Check native meeting apps (Zoom, Slack, etc.)
        // Require input (microphone) activity — output-only means video playback, not a call.
        var detectedApp: (bundleId: String, name: String, browser: String?)?
        for bid in runningTargets {
            guard enabledApps.contains(bid),
                  Self.isInCall(bid, input: activeInputBundleIds, output: activeOutputBundleIds) else { continue }
            detectedApp = (bid, Self.targetAppNames[bid] ?? bid, nil)
            break
        }

        // Check Meet and Telemost in a browser (browser audio + tab URL confirmation).
        if detectedApp == nil {
            let pollStart = Date()
            let audioBrowsers = Self.meetCandidateBrowsers(
                activeBundleIds: activeBundleIds,
                runningBrowsers: runningBrowsers,
                enabledApps: enabledApps
            ).filter { scriptHealth.shouldAsk($0, now: pollStart) }
            if !audioBrowsers.isEmpty {
                let detector = browserDetector
                let browsers = audioBrowsers
                let enabled = enabledApps
                let scan = await Task.detached {
                    detector.detect(runningBrowsers: browsers, enabledIds: enabled)
                }.value
                for answer in scan.asked {
                    let line = scriptHealth.record(
                        bundleId: answer.bundleId, name: answer.name, error: answer.error, now: Date()
                    )
                    guard let line else { continue }
                    if answer.error == nil {
                        Log.info(line)
                    } else {
                        Log.error(line)
                    }
                }
                if let found = scan.meeting {
                    detectedApp = (found.service.id, found.service.name, found.browserName)
                }
            }
        }

        if let app = detectedApp {
            silenceSince = nil
            if currentDetection == nil {
                // New meeting detected -- resolve calendar event.
                let calEvent = await calendarService.matchCurrentEvent(
                    watchedCalendarIDs: watchedCalendarIDs
                )
                // Short: an auto start waits for this.
                let title = calEvent == nil
                    ? await Self.windowTitle(app.bundleId, browser: app.browser, within: 0.5) : nil
                // stop() may have run during any await above: a cancelled sleep still lets
                // one poll through, and the actor is reentrant at each await.
                guard !Task.isCancelled else { return }
                let detection = DetectedMeetingInfo(
                    appBundleId: app.bundleId,
                    appName: app.name,
                    calendarEvent: calEvent,
                    windowTitle: title
                )
                currentDetection = detection
                titleRetryAt = calEvent == nil && title == nil
                    ? Self.titleRetry(appId: app.bundleId, detectedAt: detection.detectedAt, now: Date()) : nil
                Log.info("Meeting detected: \(app.bundleId) (\(calEvent?.title ?? "no calendar event\(title == nil ? "" : ", named by its window")"))")
                if let callback = onMeetingDetected {
                    await callback(detection)
                }
            } else if let retryAt = titleRetryAt, Date() >= retryAt, currentDetection?.appBundleId == app.bundleId {
                let title = await Self.windowTitle(app.bundleId, browser: app.browser, within: 3)
                guard !Task.isCancelled, var detection = currentDetection else { return }
                titleRetryAt = title == nil ? Self.titleRetry(appId: app.bundleId, detectedAt: detection.detectedAt, now: Date()) : nil
                guard let title else { return }
                detection.windowTitle = title
                currentDetection = detection
                Log.info("Meeting named by its window on a later look: \(app.bundleId)")
                await onMeetingTitled?(detection)
            }
        } else if currentDetection != nil {
            // Meeting app went silent -- start or check silence timer.
            if silenceSince == nil {
                silenceSince = Date()
            } else if let since = silenceSince,
                      Date().timeIntervalSince(since) >= silenceThreshold {
                Log.info("Meeting ended: \(currentDetection?.appBundleId ?? "?") quiet for \(Int(silenceThreshold)) s")
                lastEndedAt = Self.allTargetAppIds.contains(currentDetection?.appBundleId ?? "") ? Date() : nil
                currentDetection = nil
                silenceSince = nil
                if let callback = onMeetingEnded {
                    await callback()
                }
            }
        }
    }

    private static func windowTitle(_ appId: String, browser: String?, within seconds: TimeInterval) async -> String? {
        await Task.detached { CallWindowReader.name(appId: appId, browser: browser, within: seconds) }.value
    }

    /// All known app bundle IDs for normalization (union of targets + browsers).
    private static let allKnownApps: Set<String> = {
        var apps = browserApps
        for bid in allTargetAppIds { apps.insert(bid) }
        return apps
    }()

    /// Maps helper-process bundle IDs back to their parent app.
    /// e.g. "com.tinyspeck.slackmacgap.helper" → "com.tinyspeck.slackmacgap"
    ///       "company.thebrowser.browser.helper" → "company.thebrowser.Browser"
    static func normalizeHelperBundleId(_ bundleId: String) -> String {
        // Note: com.apple.WebKit.GPU is shared by many apps (DeepL, Raycast, etc.)
        // so we cannot map it to Safari — it would cause false positives.

        // Native meeting apps: any sub-bundle maps to the app — Teams' helper
        // ids are not the suffixes below (e.g. com.microsoft.teams2.<x>).
        let lowered = bundleId.lowercased()
        for knownBid in allTargetAppIds where lowered.hasPrefix(knownBid.lowercased() + ".") {
            return knownBid
        }

        // Common suffixes for app helper processes
        let helperSuffixes = [".helper", ".GPU", ".Renderer", ".Plugin"]
        for suffix in helperSuffixes {
            if bundleId.hasSuffix(suffix) {
                let base = String(bundleId.dropLast(suffix.count))
                for knownBid in allKnownApps {
                    if base.caseInsensitiveCompare(knownBid) == .orderedSame {
                        return knownBid
                    }
                }
            }
        }
        return bundleId
    }

}
