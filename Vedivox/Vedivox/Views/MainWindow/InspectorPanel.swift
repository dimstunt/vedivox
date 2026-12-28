import SwiftUI

/// Right-side inspector consolidating Description and the Series picker
/// into a single collapsible panel.
struct InspectorPanel: View {
    @Bindable var viewModel: MeetingDetailViewModel
    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DescriptionInspectorSection(viewModel: viewModel)
                Divider()
                SeriesInspectorSection(viewModel: viewModel)
            }
            .padding(.vertical, VedivoxSpace.xs)
        }
    }
}

// MARK: - Section chrome

private struct InspectorSectionHeader: View {
    let title: String
    var trailing: AnyView?

    var body: some View {
        HStack(spacing: VedivoxSpace.s) {
            VedivoxSectionHeader(title: title)

            Spacer()

            if let trailing { trailing }
        }
        .padding(.bottom, VedivoxSpace.m)
    }
}

// MARK: - Description

private struct DescriptionInspectorSection: View {
    @Bindable var viewModel: MeetingDetailViewModel
    @AppStorage(NotesAgent.defaultsKey) private var notesAgent = NotesAgent.off.rawValue
    @State private var isEditing = false
    @State private var saveTask: Task<Void, Never>?
    /// The meeting `saveTask` will save into.
    @State private var saveTaskMeetingId: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InspectorSectionHeader(
                title: "Description",
                trailing: AnyView(
                    Button(isEditing ? "Done" : "Edit") { isEditing.toggle() }
                        .buttonStyle(.vedivoxLink)
                        .vedivoxFont(.caption)
                )
            )

            if isEditing {
                editor
            } else {
                preview
            }
            if NotesAgent(rawValue: notesAgent) ?? .off != .off, let meeting = viewModel.meeting {
                NotesStatusRow(meeting: meeting)
            }
        }
        .padding(.horizontal, VedivoxSpace.l)
        .padding(.vertical, VedivoxSpace.l)
    }

    private var editor: some View {
        TextEditor(text: $viewModel.descriptionText)
            .vedivoxFont(.tabular)
            .frame(minHeight: 120, maxHeight: 280)
            .scrollContentBackground(.hidden)
            .padding(VedivoxSpace.xs)
            .background(
                RoundedRectangle(cornerRadius: VedivoxRadius.s)
                    .fill(Color.Vedivox.bgInput)
            )
            .onChange(of: viewModel.descriptionText) { _, text in
                guard let id = viewModel.meeting?.id else { return }
                // A newer edit of the same meeting replaces the pending save.
                // A pending save of ANOTHER meeting is left to finish: this
                // view outlives the switch, and the switch used to cancel the
                // last half second of typing in the meeting just left.
                if saveTaskMeetingId == id { saveTask?.cancel() }
                // What a load put here is what is stored: nothing to save.
                guard text != (viewModel.meeting?.description ?? "") else { return }
                saveTaskMeetingId = id
                saveTask = Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { return }
                    await viewModel.updateDescription(text, meetingId: id)
                }
            }
    }

    @ViewBuilder
    private var preview: some View {
        if viewModel.descriptionText.isEmpty {
            Text("No description yet. Double-click to add one.")
                .vedivoxFont(.body)
                .foregroundStyle(Color.Vedivox.fgSecondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { isEditing = true }
        } else {
            DescriptionMarkdownView(
                source: viewModel.descriptionText,
                onSeek: { t in viewModel.seekAndPlay(to: t) },
                onCheckboxToggle: { idx in
                    let next = toggleMarkdownCheckbox(viewModel.descriptionText, at: idx)
                    guard next != viewModel.descriptionText else { return }
                    viewModel.descriptionText = next
                    if let id = viewModel.meeting?.id {
                        Task { await viewModel.updateDescription(next, meetingId: id) }
                    }
                }
            )
            .padding(VedivoxSpace.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: VedivoxRadius.s)
                    .fill(Color.Vedivox.bgInput)
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { isEditing = true }
        }
    }
}

/// Where the title and summary of this meeting stand, and the way to ask for
/// them, stop them or keep the meeting on this Mac.
private struct NotesStatusRow: View {
    let meeting: Meeting
    @Environment(AppState.self) private var appState
    @State private var state = NotesWriter.State()

    private var keptOut: Bool { state.neverSend || state.seriesNeverSend }

    var body: some View {
        VStack(alignment: .leading, spacing: VedivoxSpace.s) {
            if !keptOut { status }
            Toggle(
                state.seriesNeverSend ? "Never sent to an AI agent: its series is kept out" : "Never send this meeting to an AI agent",
                isOn: Binding(
                    get: { keptOut },
                    set: { value in
                        state.neverSend = value
                        Task {
                            await appState.setNeverSend(value, meetingId: meeting.id)
                            // What is stored, not what was asked for.
                            await loadState()
                        }
                    }
                )
            )
            .disabled(state.seriesNeverSend)
        }
        .vedivoxFont(.caption)
        .foregroundStyle(Color.Vedivox.fgSecondary)
        .padding(.top, VedivoxSpace.m)
        .task(id: "\(meeting.id) \(appState.transcriptVersion) \(meeting.seriesId ?? "") \(meeting.description ?? "")") {
            await loadState()
        }
    }

    private func loadState() async {
        state = await (try? NotesWriter().state(meetingId: meeting.id)) ?? NotesWriter.State()
    }

    @ViewBuilder
    private var status: some View {
        let queue = appState.notes
        let id = meeting.id
        if queue.running == id {
            line("Writing the title and summary…", "Cancel", spinner: true) { queue.cancel(id) }
        } else if queue.pending.contains(where: { $0.meetingId == id }) {
            if let stopped = queue.stopped {
                line("Not written: \(stopped.message()).", "Retry") { appState.writeNotes(id) }
            } else if queue.waiting.contains(id) {
                line("The summary waits until the question about other voices is settled.", "Cancel") { queue.cancel(id) }
            } else {
                line("Waiting to write the title and summary.", "Cancel") { queue.cancel(id) }
            }
        } else if let failure = queue.failures[id] {
            line("Not written: \(failure.message()).", "Retry") { appState.writeNotes(id) }
        } else if state.isGenerated {
            line("Written by an AI agent from the transcript; it can be wrong.", "Write Again") { appState.writeNotes(id) }
        } else if (meeting.description ?? "").isEmpty, !meeting.status.isInProgress, meeting.status != .error {
            Button("Write Title and Summary") { appState.writeNotes(id) }
                .buttonStyle(.vedivoxLink)
        }
    }

    private func line(
        _ text: String, _ button: String, spinner: Bool = false, action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: VedivoxSpace.s) {
            if spinner { ProgressView().controlSize(.mini) }
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(button, action: action).buttonStyle(.vedivoxLink)
        }
    }
}

// MARK: - Series

private struct SeriesInspectorSection: View {
    @Bindable var viewModel: MeetingDetailViewModel
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            InspectorSectionHeader(title: "Series")

            VedivoxPicker(selection: Binding(
                get: { viewModel.meeting?.seriesId },
                set: { newId in
                    guard let meetingId = viewModel.meeting?.id else { return }
                    Task {
                        try? await MeetingRepository().updateSeriesId(meetingId, seriesId: newId)
                        await viewModel.load(meetingId: meetingId)
                        await appState.loadMeetings()
                        await appState.loadSeries()
                    }
                }
            ), options: [(nil, "No series")] + appState.meetingSeries.map { (String?.some($0.id), $0.name) })
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, VedivoxSpace.l)
        .padding(.vertical, VedivoxSpace.l)
    }
}
