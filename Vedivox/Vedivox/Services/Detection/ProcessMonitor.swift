import AppKit
import Foundation

/// Which meeting apps and browsers are running right now.
@MainActor
final class ProcessMonitor {
    /// Bundle IDs of native meeting apps to watch, with the name a detected meeting gets.
    nonisolated static let targetApps: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.tinyspeck.slackmacgap": "Slack",
        "com.microsoft.teams2": "Microsoft Teams",
        // Qt app; its id comes from the Homebrew cask `yandextelemost` (telemost-support D1).
        "ru.yandex.desktop.telemost": "Yandex Telemost",
    ]

    /// Messengers, FaceTime and Phone, whose calls are detected too. A call is one thing they do among
    /// voice messages and videos, so it takes the mic and playback at once (`MeetingDetector.isInCall`).
    nonisolated static let messengerApps: [String: String] = [
        "ru.keepcoder.Telegram": "Telegram",
        // Telegram Desktop (Qt) and WhatsApp: ids from their Homebrew casks (#11).
        "com.tdesktop.Telegram": "Telegram",
        "net.whatsapp.WhatsApp": "WhatsApp",
        // The audio of a FaceTime call and of a Phone call runs in this system daemon, not
        // in either app (seen on live calls, macOS 26.7), so the two cannot be told apart.
        "com.apple.avconferenced": "FaceTime or Phone",
    ]

    /// Every app a call is detected in.
    nonisolated static let callApps = targetApps.merging(messengerApps) { name, _ in name }

    /// Bundle IDs of browsers whose tabs are checked for web calls (Meet, Telemost).
    nonisolated static let browserApps = Set(BrowserTabDetector.browsers.map(\.bundleId))

    /// Read from the live process list on every poll rather than kept from launch/terminate
    /// notifications: after a crash and relaunch the old instance's terminate can arrive after
    /// the new one's launch, and a set keyed by bundle ID then drops an app that is running.
    var runningTargetApps: Set<String> { Self.running(among: Set(Self.callApps.keys)) }
    var runningBrowsers: Set<String> { Self.running(among: Self.browserApps) }

    private static func running(among ids: Set<String>) -> Set<String> {
        // No isTerminated filter: it costs ms per app on the main thread and changes on the same run loop turn as the list.
        Set(NSWorkspace.shared.runningApplications.lazy.compactMap(\.bundleIdentifier).filter(ids.contains))
    }
}
