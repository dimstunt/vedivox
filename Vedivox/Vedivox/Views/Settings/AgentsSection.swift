import AppKit
import SwiftUI

/// Two different things: who may read the meetings, and whom Vedivox itself sends a transcript to.
struct AgentsSection: View {
    private let app = Bundle.main.bundleURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: VedivoxSpace.xl) {
                VoiceBars(heights: [20, 44, 70, 38, 56, 30, 62, 84, 46, 26, 40, 72, 52, 34, 18], barWidth: 6) {
                    Color.Vedivox.Picture.voices[$0 / 5]
                }
                Text("Agents")
                    .vedivoxFont(.hero)
                    .foregroundStyle(Color.Vedivox.Picture.onHero)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, VedivoxSpace.xxxl)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            .background(Color.Vedivox.Picture.hero, in: RoundedRectangle(cornerRadius: VedivoxRadius.m))

            Text("Ask Claude Code or another agent what was discussed, who said it and what you promised.")
                .vedivoxFont(.transcript)
                .foregroundStyle(Color.Vedivox.fg)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, VedivoxSpace.xl)

            SettingsGroup(
                title: "Agents that read your meetings",
                footer: "An agent sees the text of the meetings that it opens, and can also edit them, such as a title or a speaker\u{2019}s name. What it does with the text depends on that agent."
            ) {
                SettingsRow(label: "MCP server", caption: "Paste the configuration into the settings of your agent.") {
                    CopyButton(title: "Copy MCP configuration") { try AgentSetup.mcpConfiguration(app: app) }
                }
                SettingsRow(label: "The vedivox command", caption: "For agents without MCP, and for you in the terminal.") {
                    CopyButton(title: "Copy command") { AgentSetup.command(app: app) }
                }
                SettingsRow(
                    label: "Skills for Claude Code",
                    caption: "Ready instructions for search, summaries and help during a call. Paste the commands into a terminal."
                ) {
                    CopyButton(title: "Copy install commands") { AgentSetup.skillsInstall }
                }
            }

            NotesGroup()
        }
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
