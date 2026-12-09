import Foundation
import Sparkle

/// Sparkle's standard updater: the daily check, the update window with the
/// release notes, download, install and relaunch. The feed address and the
/// public key are in Info.plist (`SUFeedURL`, `SUPublicEDKey`).
///
/// The one request is an anonymous GET of the feed; Sparkle sends no system
/// profile unless asked to (`SUEnableSystemProfiling`, off).
@MainActor
@Observable
final class SoftwareUpdater: NSObject, SPUUpdaterDelegate {
    /// The old notifier's defaults: its switch is carried over once, the rest dropped.
    private static let legacyKeys = (enabled: "checkForUpdates", lastCheck: "updateLastCheck", latest: "updateLatestRelease")

    /// False while a check or a background download runs; the menu item and Check Now follow it.
    private(set) var canCheck = false
    /// The daily check; Sparkle keeps the value in its own defaults.
    var checksAutomatically = true {
        didSet { controller.updater.automaticallyChecksForUpdates = checksAutomatically }
    }

    var lastCheck: Date? { controller.updater.lastUpdateCheckDate }

    /// True while relaunching would cut something short: a recording, its
    /// processing, a dictation. Set by AppState.
    @ObservationIgnored var isBusy: () -> Bool = { false }
    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    @ObservationIgnored private var observation: NSKeyValueObservation?

    override init() {
        super.init()
        // Not started here: the snapshot tests build AppState without an app around it.
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
    }

    func start() {
        let updater = controller.updater
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.legacyKeys.enabled) as? Bool == false {
            updater.automaticallyChecksForUpdates = false
        }
        [Self.legacyKeys.enabled, Self.legacyKeys.lastCheck, Self.legacyKeys.latest].forEach(defaults.removeObject)
        controller.startUpdater()
        checksAutomatically = updater.automaticallyChecksForUpdates
        observation = updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheck = can }
        }
    }

    /// Shows Sparkle's progress, then the update or "You're up to date".
    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    // MARK: - SPUUpdaterDelegate

    /// "Install and Relaunch" during a recording or a dictation waits for it
    /// to end, instead of quitting through it.
    nonisolated func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        // Sparkle calls the delegate and takes the block back on the main thread; the Task stays there too.
        nonisolated(unsafe) let installHandler = installHandler
        return MainActor.assumeIsolated {
            guard isBusy() else { return false }
            Log.info("Update \(item.displayVersionString): relaunch waits for the recording or dictation to end")
            Task { [weak self] in
                while self?.isBusy() == true { try? await Task.sleep(for: .seconds(5)) }
                Log.info("Update: relaunching to install")
                installHandler()
            }
            return true
        }
    }
}
