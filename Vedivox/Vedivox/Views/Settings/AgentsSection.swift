import AppKit
import SwiftUI

/// Two different things: who may read the meetings, and whom Vedivox itself sends a transcript to.
struct AgentsSection: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Agents")
                .vedivoxFont(.hero)
                .foregroundStyle(Color.Vedivox.Picture.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.vertical, 7)
                .padding(.horizontal, VedivoxSpace.l)
                .background(Color.Vedivox.Picture.paper, in: RoundedRectangle(cornerRadius: 2))
                .padding(VedivoxSpace.xxl)
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                // 720 pt wide, and the column is never wider: a narrow one cuts it on the left.
                .background(alignment: .trailing) { Image(decorative: "AgentsHares", bundle: Bundle(for: AppState.self)) }
                .clipShape(RoundedRectangle(cornerRadius: VedivoxRadius.m))

            // Above the tiles: what an agent sees and can do is to be read before the click.
            Text("Ask Claude Code or another agent what was discussed, who said it and what you promised. An agent sees the text of the meetings that it opens, and can also edit them, such as a title or a speaker\u{2019}s name. What it does with the text depends on that agent.")
                .lineSpacing(3)
                .vedivoxFont(.transcript)
                .foregroundStyle(Color.Vedivox.fg)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, VedivoxSpace.xl)

            ConnectGroup(agents: appState.agents)
            CommandLineGroup(agents: appState.agents)
            NotesGroup()
        }
        .task { await appState.agents.refresh() }
    }
}

/// A tile for each agent Vedivox can set up itself; under them what came of the last click, and the
/// configuration for the rest.
private struct ConnectGroup: View {
    let agents: AgentConnections
    /// The added agent the user clicked: the line under the tiles offers to remove it.
    @State private var chosen: Agent?

    var body: some View {
        SettingsGroup(title: "Connect an agent") {
            VStack(alignment: .leading, spacing: VedivoxSpace.l) {
                HStack(spacing: VedivoxSpace.l) {
                    ForEach(Agent.allCases, id: \.self) { agent in
                        AgentTile(
                            agent: agent, icon: agents.icons[agent], state: agents.states[agent],
                            isBusy: agents.busy.contains(agent), isBlocked: agents.blocker != nil
                        ) {
                            if agents.states[agent] == .added {
                                chosen = chosen == agent ? nil : agent
                            } else {
                                chosen = nil
                                Task { await agents.add(agent) }
                            }
                        }
                    }
                }
                HStack(spacing: VedivoxSpace.m) {
                    if let chosen {
                        Text("\(chosen.name) can read your meetings.").vedivoxFont(.body)
                    } else if let outcome {
                        OutcomeText(outcome: outcome)
                    }
                    Spacer(minLength: 0)
                    // A click on a half-done tile goes on with it, so Remove is there without one.
                    if let agent = chosen ?? half {
                        Button("Remove from \(agent.name)") {
                            chosen = nil
                            Task { await agents.remove(agent) }
                        }
                        .fixedSize()
                    }
                    CopyButton(title: "Copy MCP configuration") { try AgentSetup.mcpConfiguration(app: Bundle.main.bundleURL) }
                        .buttonStyle(.vedivoxToolbar(active: false))
                        .fixedSize()
                        .help("For all other agents: paste it into their settings")
                        .disabled(agents.blocker != nil)
                }
                .foregroundStyle(Color.Vedivox.fg)
            }
            .padding(.vertical, VedivoxSpace.l)
        }
    }

    private var half: Agent? { agents.states.first { $0.value == .partial && !agents.busy.contains($0.key) }?.key }

    private var outcome: Result<String, AgentFailure>? {
        if let blocker = agents.blocker { return .failure(AgentFailure(message: blocker)) }
        return agents.result ?? half.map {
            .failure(AgentFailure(message: "\($0.name) can read your meetings, but the Vedivox skills are not installed."))
        }
    }
}

private struct AgentTile: View {
    let agent: Agent
    let icon: NSImage?
    let state: AgentConnection.State?
    let isBusy: Bool
    let isBlocked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: VedivoxSpace.s) {
                mark
                Text(agent.name).vedivoxFont(.bodyStrong)
                Text(status)
                    .vedivoxFont(.label)
                    .foregroundStyle(isAdded ? Color.Vedivox.accentFg : isDisabled ? Color.Vedivox.fgSecondary : Color.Vedivox.fg)
                    .padding(.horizontal, 10)
                    .padding(.vertical, VedivoxSpace.xxs)
                    .background(isAdded ? Color.Vedivox.fg : isDisabled ? Color.clear : Color.Vedivox.bgActive, in: Capsule())
            }
            .padding(.vertical, VedivoxSpace.l)
            .frame(maxWidth: .infinity, minHeight: 142)
            .overlay(alignment: .topTrailing) {
                if isAdded {
                    Image(systemName: "checkmark.circle.fill")
                        .vedivoxFont(.title)
                        .foregroundStyle(Color.Vedivox.fg)
                        .padding(VedivoxSpace.m)
                }
            }
        }
        .buttonStyle(VedivoxTileButtonStyle(marked: isAdded, showsProgress: showsProgress))
        .disabled(isDisabled || showsProgress)
        .accessibilityLabel(agent.name)
        .accessibilityValue(status)
        .accessibilityHint(isAdded ? "Offers to remove Vedivox from this agent" : "Adds Vedivox to this agent")
        .accessibilityIdentifier("settings.agent.\(agent)")
    }

    private var isAdded: Bool { state == .added && !isBusy }
    private var showsProgress: Bool { isBusy || state == nil }
    private var isDisabled: Bool { !showsProgress && (state == .missing || (isBlocked && state != .added)) }

    @ViewBuilder
    private var mark: some View {
        if let icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 52, height: 52)
                // An app icon has a clear margin: the plate in it is as large as the one below.
                .padding(-4)
                .saturation(isDisabled ? 0 : 1)
                .opacity(isDisabled ? 0.45 : 1)
        } else {
            plate
        }
    }

    /// Without the app: a symbol on a plate in the color of the agent, not its logo.
    private var plate: some View {
        let plate = RoundedRectangle(cornerRadius: 10)
        let (ground, ink) = isDisabled ? (Color.Vedivox.bgActive, Color.Vedivox.fgSecondary)
            : agent == .codex ? (Color.Vedivox.Picture.codex, Color.Vedivox.Picture.onCodex)
            : (Color.Vedivox.Picture.claude, Color.Vedivox.Picture.onClaude)
        return Image(systemName: symbol)
            .vedivoxFont(.header)
            .foregroundStyle(ink)
            .frame(width: 44, height: 44)
            .background(ground, in: plate)
            .overlay { if agent == .codex, !isDisabled { plate.strokeBorder(Color.Vedivox.lineSoft) } }
    }

    private var symbol: String {
        switch agent {
        case .claudeCode: "terminal"
        case .claude: "bubble.left.fill"
        case .codex: "chevron.left.forwardslash.chevron.right"
        }
    }

    private var status: String {
        if isBusy { return state == .added ? "Removing…" : state == .partial ? "One moment…" : "Adding…" }
        return switch state {
        case nil: "Checking…"
        case .missing: "Not on this Mac"
        case .absent: "Add"
        case .outdated: "Update"
        case .added: "Added"
        case .partial: "Try again"
        case .taken: "Name in use"
        case .unknown: "No answer"
        }
    }
}

private struct CommandLineGroup: View {
    let agents: AgentConnections

    var body: some View {
        SettingsGroup(title: "Command line") {
            VStack(alignment: .leading, spacing: 0) {
                SettingsRow(label: "The vedivox command", caption: "For agents without MCP, and for you in the terminal.") {
                    Button(title) { Task { await agents.installCommand() } }
                        .buttonStyle(VedivoxGhostButtonStyle(showsProgress: agents.isInstallingCommand))
                        .disabled(agents.isInstallingCommand || agents.command == nil || agents.command == .added || agents.blocker != nil)
                }
                if let result = agents.commandResult { OutcomeText(outcome: result).padding(.bottom, VedivoxSpace.l) }
            }
        }
    }

    private var title: String {
        if agents.isInstallingCommand { return "Installing…" }
        return switch agents.command {
        case .added: "Installed"
        case .outdated: "Update"
        default: "Install"
        }
    }
}

/// What an action came to, under it. An error has an icon, not a color (design/RULES.md).
private struct OutcomeText: View {
    let outcome: Result<String, AgentFailure>

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: VedivoxSpace.s) {
            if case .failure = outcome {
                Image(systemName: "exclamationmark.triangle").accessibilityLabel("Error")
            }
            Text(outcome.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .vedivoxFont(.body)
        .foregroundStyle(Color.Vedivox.fg)
    }
}

/// Puts a text on the clipboard and says so in its own place for two seconds.
private struct CopyButton: View {
    let title: String
    let text: () throws -> String
    @State private var copies = 0
    @State private var copied = false

    var body: some View {
        Button(action: copy) {
            // Keeps its size.
            Text(title).opacity(copied ? 0 : 1)
                .overlay { if copied { Label("Copied", systemImage: "checkmark") } }
        }
        .accessibilityLabel(copied ? "Copied" : title)
        .task(id: copies) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }

    private func copy() {
        do {
            let string = try text()
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(string, forType: .string) else { return }
            copied = true
            copies += 1
            AccessibilityNotification.Announcement("Copied").post()
        } catch {
            Log.error("\(title) failed: \(error)")
        }
    }
}

/// Title and summary through the user's own agent. Nothing is sent before the
/// consent alert is accepted.
private struct NotesGroup: View {
    @Environment(AppState.self) private var appState
    @AppStorage(NotesAgent.defaultsKey) private var agent = NotesAgent.off
    @AppStorage(CodexAgent.pathKey) private var chosenPath = ""
    @State private var asksConsent = false
    @State private var checking = false
    @State private var checkResult: String?

    var body: some View {
        SettingsGroup(title: "Summaries that Vedivox asks for") {
            SettingsRow(
                label: "Title and summary after each new meeting",
                caption: agent == .off
                    ? "The Codex command line you have installed can write a title, a summary, decisions and action items. Off: nothing leaves this Mac."
                    : "Codex sends the transcript of each new meeting, speakers' names included, to OpenAI. Keep a meeting out in its Description panel, a series in Series Settings. Your own text is never replaced."
            ) {
                VedivoxPicker(selection: Binding(
                    get: { agent },
                    set: { value in
                        if value == .off {
                            agent = .off
                            appState.notes.clear()
                        } else if agent == .off {
                            asksConsent = true
                        }
                    }
                ), options: [(NotesAgent.off, "Off"), (NotesAgent.codex, "Codex")])
                    .frame(width: 220)
            }
            if agent == .codex {
                let found = CodexAgent.locate(chosen: chosenPath)
                SettingsRow(label: "Codex command", caption: found?.path ?? NotesFailure.notInstalled.message) {
                    HStack(spacing: VedivoxSpace.s) {
                        if !chosenPath.isEmpty {
                            Button("Find Automatically") { chosenPath = "" }
                        }
                        Button("Choose…") { choose() }
                    }
                }
                SettingsRow(label: "Check", caption: checkResult ?? "Asks Codex about a made-up meeting") {
                    Button(checking ? "Checking…" : "Check") { Task { await check() } }
                        .disabled(checking || found == nil)
                }
            }
        }
        .alert("Send transcripts to OpenAI?", isPresented: $asksConsent) {
            Button("Send Every New Meeting") { agent = .codex }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("""
                After each new meeting Vedivox runs your Codex and gives it the transcript. OpenAI receives the text of the \
                meeting together with the speakers' names, under your account. It counts toward your plan's limits and \
                is kept as your account's data settings say. It is also what the other people said: make sure you may \
                share it.

                Not sent: audio, voice profiles, calendar, titles, hidden lines, and anything marked “Never send”. \
                Lines you hide later have already been sent.
                """)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = "Choose the codex command"
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        chosenPath = url.path
        checkResult = nil
    }

    private func check() async {
        guard let codex = CodexAgent.locate(chosen: chosenPath) else { return }
        checking = true
        defer { checking = false }
        let prompt = NotesPrompt(meeting: Meeting(title: "", durationSeconds: 60), segments: [
            TranscriptSegment(id: 1, meetingId: "", speakerLabel: "A", source: .mic, startTime: 0, endTime: 5,
                              text: "Shall we have the chess club picnic on Saturday? I will bring the boards."),
            TranscriptSegment(id: 2, meetingId: "", speakerLabel: "B", source: .system, startTime: 5, endTime: 9,
                              text: "Yes, Saturday at noon. I will bring lemonade."),
        ])
        do {
            let reply = try NotesReply(json: await CodexAgent.ask(prompt, executable: codex), prompt: prompt, meetingId: "")
            checkResult = "Works. Codex answered: \(reply.title)"
            // Whatever stopped the queue is gone.
            appState.notes.resume()
            appState.runNotes()
        } catch {
            checkResult = (error as? NotesFailure ?? .badAnswer).message
        }
    }
}
