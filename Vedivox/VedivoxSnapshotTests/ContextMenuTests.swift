import AppKit
import SwiftUI
import XCTest

/// What the right-click menus offer. `menu(for:)` builds a menu without
/// showing it: a shown one would land on the user's screen.
@MainActor
final class ContextMenuTests: XCTestCase {

    private static var kept: [NSView] = []

    func testDictationMenuFollowsTheCard() throws {
        func titles(audio: String?) throws -> [String] {
            let dictation = Dictation(id: "sample", createdAt: .now, text: "Sample", durationSeconds: 12, targetApp: nil,
                                      inserted: true, audioFileName: audio, awaitingTranscription: false)
            return try enabled(menu(of: DictationRow(dictation: dictation), at: CGPoint(x: 300, y: 8)))
        }
        XCTAssertEqual(try titles(audio: "sample.wav"), ["Copy Text", "Re-transcribe", "Delete"])
        XCTAssertEqual(try titles(audio: nil), ["Copy Text", "Delete"])
    }

    /// Edit speakers: the menu is the whole line's, and on a selected line it says how many it acts on.
    func testEditSpeakersLineMenu() throws {
        func row(selected: Int, canMark: Bool) -> some View {
            TranscriptSegmentRow(
                segment: TranscriptSegment(meetingId: "sample", speakerLabel: "Nora", source: .system, startTime: 0, endTime: 9, text: "Hi"),
                isActive: false, onTextUpdate: { _ in }, onTimecodeTap: { _ in }, onEditStart: {}, onSpeakerRename: { _, _ in },
                onMarkAsMe: canMark ? {} : nil, onMarkSelectedAsMe: canMark ? {} : nil, onExclude: {}, onInclude: {}, onSplitHere: {},
                isSelected: selected > 0, selectedCount: selected
            )
        }
        // Right of the words, on the text's line.
        let point = CGPoint(x: 420, y: 36)
        let line = try menu(of: row(selected: 0, canMark: false), at: point)
        XCTAssertEqual(enabled(line), ["Rename Speaker…", "Exclude from Transcript", "Copy Text", "Copy Timecode",
                                       "Copy Link to Moment", "Jump Here", "Split Here"])
        XCTAssertEqual(line.item(withTitle: "Mark as Me")?.isEnabled, false)
        let selection = try enabled(menu(of: row(selected: 3, canMark: true), at: point))
        XCTAssertEqual(Array(selection.prefix(4)), ["Rename Speaker…", "Mark as Me (3)", "Exclude from Transcript (3)",
                                                    "Restore to Transcript (3)"])
    }

    /// Reprocess waits while the meeting is recorded or processed, like the header's button.
    func testSidebarMeetingMenuReprocess() async throws {
        let state = try await ScreenSnapshotTests.state()
        for (status, offered) in [(MeetingStatus.done, true), (.error, true), (.recording, false), (.transcribing, false)] {
            let meeting = Meeting(id: "sample", title: "Sample", startTime: .now, language: "en", status: status)
            let row = SidebarMeetingRow(meeting: meeting, seriesName: nil, active: false, onSelect: {}).environment(state)
            let item = try menu(of: row, at: CGPoint(x: 100, y: 20)).item(withTitle: "Reprocess…")
            XCTAssertEqual(item?.isEnabled, offered, status.rawValue)
        }
    }

    private func enabled(_ menu: NSMenu) -> [String] {
        menu.items.filter { !$0.isSeparatorItem && $0.isEnabled }.map(\.title)
    }

    private func menu(of view: some View, at point: CGPoint) throws -> NSMenu {
        let hosting = NSHostingView(rootView: view.frame(width: 520))
        hosting.frame = CGRect(origin: .zero, size: hosting.fittingSize)
        // Never ordered in, as in ScreenSnapshotTests; the views outlive the test for the same reason as there.
        let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = hosting
        defer {
            Self.kept.append(hosting)
            window.contentView = nil
        }
        hosting.layoutSubtreeIfNeeded()
        let location = hosting.convert(point, to: nil)
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
        var target = hosting.hitTest(hosting.superview?.convert(location, from: nil) ?? location)
        while let current = target {
            if let menu = current.menu(for: event) {
                menu.delegate?.menuNeedsUpdate?(menu)
                menu.update()
                return menu
            }
            target = current.superview
        }
        XCTFail("no menu at \(point)")
        return NSMenu()
    }
}
