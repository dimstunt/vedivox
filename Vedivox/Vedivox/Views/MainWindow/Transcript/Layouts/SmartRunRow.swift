import AppKit
import SwiftUI

/// Run-level row for Smart transcript layout.
/// Header: speaker name (clickable for rename) + from–to range.
/// Body: prose with inline `[MM:SS]` anchors — one per ≥15 s display chunk, not per segment.
/// Supports search-highlight, seek-on-anchor-tap (via vediseek:// URL), run-level context menu.
struct SmartRunRow: View {
    let run: SegmentRun
    let activeSegmentId: Int64?
    let searchText: String
    let onSeek: (TimeInterval) -> Void
    let onRenameSpeaker: (String, String?) -> Void // displayName, speakerId?
    let onMarkAsMe: () -> Void
    let onSplitHere: () -> Void
    /// «Не в транскрипт» / «Вернуть в транскрипт» for the whole run.
    let onExclude: () -> Void
    let onInclude: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var showSpeakerRename = false

    /// Index of the display chunk that contains the currently-playing segment, if any.
    private func activeChunkIndex(in chunks: [DisplayChunk]) -> Int? {
        guard let aid = activeSegmentId else { return nil }
        return chunks.firstIndex { chunk in
            chunk.segments.contains { $0.id == aid }
        }
    }

    var body: some View {
        let speaker = Color.speakerLabel(run.speakerLabel, key: run.speakerId ?? run.speakerLabel ?? "", scheme: scheme)
        HStack(alignment: .top, spacing: VedivoxSpace.l) {
            Button {
                onSeek(run.startTime)
            } label: {
                Text(TranscriptSegment.windowTimeRange(run.startTime, run.endTime))
                    .vedivoxFont(.timecode)
                    .foregroundStyle(Color.Vedivox.fgSecondary)
                    .padding(.vertical, VedivoxSpace.xxs)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .transcriptTime()

            VStack(alignment: .leading, spacing: 0) {
                Button {
                    showSpeakerRename = true
                } label: {
                    Text(run.speakerLabel.map(Speaker.windowLabel) ?? "Speaker")
                        .vedivoxFont(.overline)
                        .foregroundStyle(speaker)
                        .padding(.vertical, VedivoxSpace.xxs)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    if hovering { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                }
                .popover(isPresented: $showSpeakerRename) {
                    SpeakerRenamePopover(
                        currentLabel: run.speakerLabel ?? "Speaker",
                        onRename: { name, speakerId in
                            showSpeakerRename = false
                            onRenameSpeaker(name, speakerId)
                        },
                        onDismiss: { showSpeakerRename = false },
                        onMarkAsMe: {
                            showSpeakerRename = false
                            onMarkAsMe()
                        }
                    )
                }

                Text(inlineBody)
                    .vedivoxFont(.body)
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .foregroundStyle(Color.Vedivox.fg)
                    .tint(Color.Vedivox.fgSecondary)
                    .environment(\.openURL, OpenURLAction { url in
                        if url.scheme == "vediseek",
                           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                           let value = comps.queryItems?.first(where: { $0.name == "t" })?.value,
                           let t = Double(value) {
                            if NSEvent.modifierFlags.contains(.command) {
                                copyChunkText(startingAt: t)
                            } else {
                                onSeek(t)
                            }
                            return .handled
                        }
                        return .systemAction
                    })
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contextMenu { runContextMenu }
            }
        }
        .speakerStrip(speaker)
        // The run menu on the whole row: the Text has textSelection enabled, so
        // AppKit's text menu swallows right clicks on the words themselves.
        .contentShape(Rectangle())
        .contextMenu { runContextMenu }
        .transcriptColumn()
    }

    private var runContextMenu: some View {
        TranscriptLineMenu(
            isExcluded: run.isExcluded,
            onRename: { showSpeakerRename = true },
            onMarkAsMe: onMarkAsMe,
            onExclude: onExclude,
            onInclude: onInclude,
            onCopyText: copyRunText,
            timecode: formatTime(run.startTime),
            link: run.segments.first.map { "vedivox://meeting/\($0.meetingId)?t=\(Int(run.startTime))" },
            onJump: { onSeek(run.startTime) },
            onSplitHere: onSplitHere
        )
    }

    /// ⌘-click: the chunk's plain text, no timecode.
    private func copyChunkText(startingAt time: TimeInterval) {
        guard let chunk = run.displayChunks(minDuration: 15).first(where: { $0.startTime == time }) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(chunk.joinedText, forType: .string)
    }

    /// `[MM:SS] text  [MM:SS] text  …` — chunked (≥15 s) inline timecodes.
    /// The whole chunk (chip + text + trailing separator) is linked to `vediseek://seek?t=<chunkStart>`,
    /// so clicking anywhere inside a chunk seeks to its start and ⌘-click copies its text. The price:
    /// a link is one unit for text selection, so single words cannot be selected — dropping the
    /// links while ⌥ is held selected only within one line.
    private var inlineBody: AttributedString {
        var result = AttributedString()
        let chunks = run.displayChunks(minDuration: 15)
        let activeIdx = activeChunkIndex(in: chunks)

        for (i, chunk) in chunks.enumerated() {
            let isActiveChunk = (i == activeIdx)
            let url = URL(string: "vediseek://seek?t=\(chunk.startTime)")

            // First chunk's anchor is the clickable gutter time range; skip the inline chip.
            if i > 0 {
                var chip = AttributedString("[\(formatTime(chunk.startTime))] ")
                chip.foregroundColor = isActiveChunk ? Color.Vedivox.accentText : Color.Vedivox.fgSecondary
                chip.font = .caption2.monospacedDigit()
                chip.underlineStyle = nil
                chip.link = url
                result.append(chip)
            }

            var text = highlighted(chunk.joinedText)
            text.foregroundColor = Color.Vedivox.fg
            text.underlineStyle = nil
            if isActiveChunk {
                text.backgroundColor = Color.Vedivox.selection
            }
            text.link = url
            result.append(text)

            if i < chunks.count - 1 {
                var sep = AttributedString(" ")
                sep.link = url
                result.append(sep)
            }
        }
        return result
    }

    /// Build an AttributedString with search matches highlighted; returns plain text when search is empty.
    private func highlighted(_ text: String) -> AttributedString {
        var attr = AttributedString(text)
        let search = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else { return attr }

        let lowerText = text.lowercased()
        let lowerSearch = search.lowercased()
        var cursor = lowerText.startIndex
        while let range = lowerText.range(of: lowerSearch, range: cursor ..< lowerText.endIndex) {
            if let aStart = AttributedString.Index(range.lowerBound, within: attr),
               let aEnd = AttributedString.Index(range.upperBound, within: attr) {
                attr[aStart ..< aEnd].backgroundColor = Color.Vedivox.highlight
                attr[aStart ..< aEnd].foregroundColor = Color.Vedivox.fg
            }
            cursor = range.upperBound
        }
        return attr
    }

    private func copyRunText() {
        let text = run.segments.map { seg in
            "[\(formatTime(seg.startTime))] \(seg.text)"
        }.joined(separator: " ")
        let header = "\(run.speakerLabel ?? "Speaker") \(formatTime(run.startTime))—\(formatTime(run.endTime)):\n"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(header + text, forType: .string)
    }

    private func formatTime(_ seconds: TimeInterval) -> String { TranscriptSegment.windowTime(seconds) }
}

/// The right-click menu of a line, in reading and in Edit speakers.
struct TranscriptLineMenu: View {
    let isExcluded: Bool
    /// Above zero when the clicked line is one of the selected: Mark as Me,
    /// Exclude and Restore then act on them all, as in the bar above the list.
    var selectedCount = 0
    let onRename: () -> Void
    let onMarkAsMe: (() -> Void)?
    let onExclude: () -> Void
    let onInclude: () -> Void
    let onCopyText: () -> Void
    let timecode: String
    let link: String?
    let onJump: () -> Void
    let onSplitHere: () -> Void

    private var count: String { selectedCount > 0 ? " (\(selectedCount))" : "" }

    var body: some View {
        Button(action: onRename) {
            Label("Rename Speaker…", systemImage: "person.text.rectangle")
        }
        Button { onMarkAsMe?() } label: {
            Label("Mark as Me\(count)", systemImage: "person.circle.fill")
        }
        .disabled(onMarkAsMe == nil)
        Divider()
        if selectedCount > 0 || !isExcluded {
            Button(action: onExclude) {
                Label("Exclude from Transcript\(count)", systemImage: "eye.slash")
            }
        }
        if selectedCount > 0 || isExcluded {
            Button(action: onInclude) {
                Label("Restore to Transcript\(count)", systemImage: "eye")
            }
        }
        Divider()
        Button(action: onCopyText) {
            Label("Copy Text", systemImage: "doc.on.doc")
        }
        Button { copy(timecode) } label: {
            Label("Copy Timecode", systemImage: "clock")
        }
        if let link {
            Button { copy(link) } label: {
                Label("Copy Link to Moment", systemImage: "link")
            }
        }
        Divider()
        Button(action: onJump) {
            Label("Jump Here", systemImage: "play.circle")
        }
        Button(action: onSplitHere) {
            Label("Split Here", systemImage: "scissors")
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// What a run of the transcript looks like, shared with the live text of a
/// recording: its hand-made copy of this layout had lost both (design D9 of
/// `live-transcript` promises the same layout).
extension View {
    /// The time beside the strip, wide enough for "1:02:03—1:02:45".
    func transcriptTime() -> some View {
        frame(width: 104, alignment: .leading)
    }

    /// The strip of time (design/RULES.md): the colour of who speaks, down the
    /// whole left edge. The rows stand with no spacing, so it runs on from one
    /// to the next. A background, so it takes the row's height without measuring it.
    func speakerStrip(_ color: Color) -> some View {
        padding(.vertical, VedivoxSpace.m)
            .padding(.leading, VedivoxSize.strip + VedivoxSpace.l)
            .padding(.trailing, VedivoxSpace.l)
            .background(alignment: .leading) { color.frame(width: VedivoxSize.strip) }
    }

    /// The reading column: no wider than 820 pt, centred in the pane.
    func transcriptColumn() -> some View {
        frame(maxWidth: 820)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}
