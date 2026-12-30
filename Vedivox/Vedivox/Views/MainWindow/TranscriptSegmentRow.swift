import SwiftUI

struct TranscriptSegmentRow: View {
    let segment: TranscriptSegment
    let isActive: Bool
    let onTextUpdate: (String) -> Void
    let onTimecodeTap: (Double) -> Void
    let onEditStart: () -> Void
    var searchText: String = ""
    let onSpeakerRename: (String, String?) -> Void // (displayName, speakerId?)
    var onSpeakerReassign: ((String, String) -> Void)? // (speakerId, speakerName)
    var onSpeakerReassignNew: ((String) -> Void)?
    var onMarkAsMe: (() -> Void)?
    /// The menu's Mark as Me on a selected line; the popover's keeps to this line's speaker.
    var onMarkSelectedAsMe: (() -> Void)?
    let onExclude: () -> Void
    let onInclude: () -> Void
    let onSplitHere: () -> Void
    var isSelected: Bool = false
    var selectedCount = 0
    var onSelect: ((NSEvent.ModifierFlags) -> Void)?

    @Environment(\.colorScheme) private var scheme
    @State private var isEditing = false
    @State private var editText = ""
    @State private var showSpeakerRename = false

    var body: some View {
        HStack(alignment: .top, spacing: VedivoxSpace.l) {
            Button {
                onTimecodeTap(segment.startTime)
            } label: {
                Text(TranscriptSegment.windowTimeRange(segment.startTime, segment.endTime))
                    .vedivoxFont(.timecode)
                    .fontWeight(isActive ? .semibold : nil)
                    .foregroundStyle(isActive ? Color.Vedivox.fg : Color.Vedivox.fgSecondary)
                    .padding(.vertical, VedivoxSpace.xxs)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                if hovering { NSCursor.pointingHand.push() }
                else { NSCursor.pop() }
            }
            .transcriptTime()

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: VedivoxSpace.m) {
                    Button {
                        showSpeakerRename = true
                    } label: {
                        Text(segment.speakerLabel.map(Speaker.windowLabel) ?? "Speaker")
                            .vedivoxFont(.overline)
                            .foregroundStyle(speakerColor)
                            .padding(.vertical, VedivoxSpace.xxs)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        if hovering { NSCursor.pointingHand.push() }
                        else { NSCursor.pop() }
                    }
                    .popover(isPresented: $showSpeakerRename) {
                        SpeakerRenamePopover(
                            currentLabel: segment.speakerLabel ?? "Speaker",
                            onRename: { name, speakerId in
                                showSpeakerRename = false
                                onSpeakerRename(name, speakerId)
                            },
                            onDismiss: { showSpeakerRename = false },
                            onReassign: onSpeakerReassign.map { callback in
                                { speakerId, speakerName in
                                    showSpeakerRename = false
                                    callback(speakerId, speakerName)
                                }
                            },
                            onReassignNew: onSpeakerReassignNew.map { callback in
                                { name in
                                    showSpeakerRename = false
                                    callback(name)
                                }
                            },
                            onMarkAsMe: onMarkAsMe.map { callback in
                                {
                                    showSpeakerRename = false
                                    callback()
                                }
                            }
                        )
                    }
                    if segment.isEdited {
                        Text("edited")
                            .vedivoxFont(.caption)
                            .foregroundStyle(Color.Vedivox.fgSecondary)
                    }
                    Spacer()
                    Button {
                        editText = segment.text
                        isEditing = true
                        onEditStart()
                    } label: {
                        Circle()
                            .fill(segment.confidence.map { confidenceColor($0) } ?? Color.Vedivox.fgQuaternary)
                            .frame(width: VedivoxSize.dot, height: VedivoxSize.dot)
                    }
                    .buttonStyle(.plain)
                    .help(segment.confidence.map { "Confidence: \(Int($0 * 100))% — click to edit" } ?? "Click to edit")
                }

                if isEditing {
                    TextField("Segment text", text: $editText, axis: .vertical)
                        .textFieldStyle(.plain)
                        .vedivoxFont(.body)
                        .onSubmit {
                            if editText != segment.text {
                                onTextUpdate(editText)
                            }
                            isEditing = false
                        }
                        .onExitCommand {
                            isEditing = false
                        }
                } else if searchText.isEmpty {
                    Text(segment.text)
                        .vedivoxFont(.body)
                        .lineSpacing(2)
                        .textSelection(.enabled)
                } else {
                    Text(highlightedText(segment.text, search: searchText))
                        .vedivoxFont(.body)
                        .lineSpacing(2)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .speakerStrip(speakerColor)
        .background(backgroundFill)
        .overlay { if isSelected { Rectangle().strokeBorder(Color.Vedivox.line) } }
        .transcriptColumn()
        .contentShape(Rectangle())
        .contextMenu {
            TranscriptLineMenu(
                isExcluded: segment.isExcluded,
                selectedCount: isSelected ? selectedCount : 0,
                onRename: { showSpeakerRename = true },
                onMarkAsMe: isSelected ? onMarkSelectedAsMe : onMarkAsMe,
                onExclude: onExclude,
                onInclude: onInclude,
                onCopyText: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(segment.text, forType: .string)
                },
                timecode: segment.formattedTimeRange,
                link: "vedivox://meeting/\(segment.meetingId)?t=\(Int(segment.startTime))",
                onJump: { onTimecodeTap(segment.startTime) },
                onSplitHere: onSplitHere
            )
        }
        .onTapGesture {
            let flags = NSApp.currentEvent?.modifierFlags ?? []
            if flags.contains(.command) || flags.contains(.shift) {
                onSelect?(flags)
            }
        }
    }

    private var backgroundFill: Color {
        if isSelected {
            return Color.Vedivox.selection
        }
        if isEditing {
            return Color.Vedivox.bgHover
        }
        if isActive {
            return Color.Vedivox.bgActive
        }
        return .clear
    }

    private var speakerColor: Color {
        guard segment.speakerLabel != nil else { return Color.Vedivox.fg }
        let key = segment.speakerId ?? segment.speakerLabel ?? ""
        return Color.speakerLabel(segment.speakerLabel, key: key, scheme: scheme)
    }

    private func highlightedText(_ text: String, search: String) -> AttributedString {
        var attributed = AttributedString(text)
        guard !search.isEmpty else { return attributed }

        // Searched in `text` itself: indices of a lowercased copy are not
        // indices of the original (İ, ẞ and others change length), and the
        // force-unwrapped conversion crashed the row on such a transcript.
        var searchStart = text.startIndex
        while let range = text.range(of: search, options: .caseInsensitive, range: searchStart ..< text.endIndex),
              !range.isEmpty {
            if let attrStart = AttributedString.Index(range.lowerBound, within: attributed),
               let attrEnd = AttributedString.Index(range.upperBound, within: attributed) {
                attributed[attrStart ..< attrEnd].backgroundColor = Color.Vedivox.highlight
                attributed[attrStart ..< attrEnd].foregroundColor = Color.Vedivox.fg
            }
            searchStart = range.upperBound
        }
        return attributed
    }

    private func confidenceColor(_ confidence: Double) -> Color {
        if confidence >= 0.9 { return Color.Vedivox.success }
        if confidence >= 0.7 { return Color.Vedivox.warning }
        return Color.Vedivox.danger
    }
}
