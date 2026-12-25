import AppKit
import ApplicationServices
import Foundation

/// The meeting's name out of the title of the window or tab a call runs in, or
/// nil when the title says nothing the app's name does not. Pure; unsure means
/// nil, since the app's name is a better title than a wrong one.
enum CallWindowTitle {
    /// `X | Microsoft Teams`, with the organisation and account in between when
    /// several are signed in, and `Meeting compact view | X | …` for the small
    /// window. `titles` are those of the windows that hold the call's mic button.
    static func teams(_ titles: [String]) -> String? {
        // The compact view repeats the call window's title behind a translated prefix,
        // so the shorter of the two needs no translation; on its own only en and ru are known.
        let all = titles.map { clean($0).components(separatedBy: " | ") }.sorted { $0.count < $1.count }
        return all.lazy.compactMap(teamsName).first
    }

    private static func teamsName(_ title: [String]) -> String? {
        var parts = title
        if parts.last?.lowercased() == "microsoft teams" { parts.removeLast() }
        if parts.count > 2, parts.last?.contains("@") == true { parts.removeLast(2) }
        if let first = parts.first?.lowercased() {
            if teamsCompactView.contains(first) { parts.removeFirst() }
            // The main window with the call's controls in it is titled after its section.
            if teamsSections.contains(first) { return nil }
        }
        return usable(parts.joined(separator: " | "))
    }

    private static let teamsCompactView: Set<String> = ["meeting compact view", "компактное представление собрания"]
    private static let teamsSections: Set<String> = [
        "activity", "chat", "calendar", "calls", "teams", "files",
        "действия", "чат", "календарь", "звонки", "команды", "файлы",
    ]

    /// Only `X - Zoom Meeting`: Zoom's chats, panels and main window
    /// (`Zoom - <kind of account>`) carry no such suffix. `suffixes` hold it in every language.
    static func zoom(_ titles: [String], suffixes: Set<String>) -> String? {
        let suffixes = Set(suffixes.map { $0.lowercased() })
        return titles.lazy.compactMap { title -> String? in
            guard let match = clean(title).wholeMatch(of: lastPart), suffixes.contains(match.2.lowercased()) else { return nil }
            return usable(String(match.1))
        }.first
    }

    /// `Meet - X` gives X; a title of the service's name and the room code alone gives nil.
    static func tab(_ title: String, service: WebMeetingService) -> String? {
        var name = clean(title)
        func isAffix(_ part: Substring) -> Bool { service.isOwnName(part.lowercased()) || isRoomCode(String(part)) }
        while true {
            if let match = name.wholeMatch(of: firstPart), isAffix(match.1) {
                name = String(match.2)
            } else if let match = name.wholeMatch(of: lastPart), isAffix(match.2) {
                name = String(match.1)
            } else {
                break
            }
        }
        return service.isOwnName(name.lowercased()) ? nil : usable(name)
    }

    private static var firstPart: Regex<(Substring, Substring, Substring)> { #/(.+?)\s+[-–—|]\s+(.+)/# }
    private static var lastPart: Regex<(Substring, Substring, Substring)> { #/(.+)\s+[-–—|]\s+(.+)/# }

    /// Without the invisible direction marks web apps put around names.
    private static func clean(_ title: String) -> String {
        title.filter { $0 != "\u{200E}" && $0 != "\u{200F}" }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func usable(_ name: String) -> String? {
        let isAddress = !name.contains(" ") && name.contains(#/^([a-z]+:\/\/|[a-z0-9.-]+\.[a-z]+\/)/#)
        guard !name.isEmpty, !isAddress, !isRoomCode(name), !generic.contains(name.lowercased()) else { return nil }
        return name
    }

    /// Meet's `abc-defg-hij`, or the nine digits and more of a Zoom or Telemost room.
    private static func isRoomCode(_ text: String) -> Bool {
        text.wholeMatch(of: #/[a-z]{3,4}-[a-z]{3,4}-[a-z]{3,4}/#) != nil
            || (text.filter(\.isNumber).count >= 9 && text.allSatisfy { $0.isNumber || $0 == " " || $0 == "-" })
    }

    private static let generic: Set<String> = [
        "meeting", "new meeting", "call", "waiting room", "join meeting", "untitled",
        "встреча", "новая встреча", "собрание", "конференция", "звонок", "видеовстреча", "зал ожидания", "без названия",
    ]
}

/// Reads the title of the window a detected call runs in, through grants
/// Vedivox already uses: Accessibility for the apps, Automation for the browsers.
/// Apps not listed give nil: Slack's and Telemost's titles are not known, and
/// a messenger's window is named after the other person, not after a meeting.
enum CallWindowReader {
    /// `browser` is set for a call in a tab. `seconds` caps the walk of Teams'
    /// tree, the one slow read here: a recording may be waiting for the answer.
    static func name(appId: String, browser: String?, within seconds: TimeInterval) -> String? {
        if let browser { return BrowserTabDetector().roomName(browserName: browser, serviceId: appId) }
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: appId).first
        else { return nil }
        switch appId {
        case ZoomMuteReader.bundleId:
            let titles = TeamsMuteReader.windows(pid: app.processIdentifier).compactMap { TeamsMuteReader.read($0)?.info.title }
            return CallWindowTitle.zoom(titles, suffixes: ZoomMenuTitles.load(appURL: app.bundleURL).meetingWindow)
        case TeamsMuteReader.bundleId:
            // A Teams that has just started shows its tree only after this, to the second look.
            TeamsMuteReader.exposeWebContent(pid: app.processIdentifier)
            let deadline = Date().addingTimeInterval(seconds)
            let calls = TeamsMuteReader.windows(pid: app.processIdentifier).filter { window in
                TeamsMuteRules.find(in: [window], limit: TeamsMuteReader.searchLimit) {
                    Date() < deadline ? TeamsMuteReader.read($0) : nil
                } != nil
            }
            return CallWindowTitle.teams(calls.compactMap { TeamsMuteReader.read($0)?.info.title })
        default:
            return nil
        }
    }
}
