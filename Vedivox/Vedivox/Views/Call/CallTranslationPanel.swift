import AppKit
import SwiftUI

/// What the panel draws, set from the running `CallPrompter`.
@MainActor
@Observable
final class CallTranslationModel {
    var screen = CallPrompter.Screen()
}

/// Floating subtitles of a call: above every app and full screen, never taking
/// the focus from the call or the document being read. Dragged by any point,
/// and back in the same place next time.
@MainActor
final class CallTranslationPanelController {
    static let size = CGSize(width: 640, height: 240)
    private static let frameName = "CallTranslationPanel"

    private var panel: NSPanel?

    func show(_ model: CallTranslationModel) {
        hide()
        // A fresh panel every time, as with the dictation HUD: a cached one
        // sticks to the Space it was made on.
        let panel = SubtitlePanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: CallTranslationView(model: model))
        if !panel.setFrameUsingName(Self.frameName) || !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }),
           let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.frame.midX - Self.size.width / 2, y: screen.visibleFrame.minY + 96))
        }
        panel.setFrameAutosaveName(Self.frameName)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    private final class SubtitlePanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }
}

struct CallTranslationView: View {
    let model: CallTranslationModel

    var body: some View {
        VStack(alignment: .leading, spacing: VedivoxSpace.l) {
            switch model.screen.status {
            case .preparing(let text): note(text)
            case .unavailable(let reason): note(reason)
            case .listening:
                if model.screen.finished.isEmpty, model.screen.draft == nil {
                    note("Listening to the other side…")
                } else {
                    // The newest at the bottom; what does not fit goes off the top.
                    ForEach(model.screen.finished.suffix(4)) { phrase($0, isDraft: false) }
                    if let draft = model.screen.draft { phrase(draft, isDraft: true) }
                }
            }
        }
        .padding(VedivoxSpace.xl)
        .frame(width: CallTranslationPanelController.size.width, height: CallTranslationPanelController.size.height, alignment: .bottomLeading)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: VedivoxRadius.l))
        .overlay(RoundedRectangle(cornerRadius: VedivoxRadius.l).strokeBorder(Color.Vedivox.line))
    }

    private func phrase(_ phrase: CallPrompter.Phrase, isDraft: Bool) -> some View {
        VStack(alignment: .leading, spacing: VedivoxSpace.xxs) {
            Text(phrase.original)
                .vedivoxFont(.caption)
                .foregroundStyle(Color.Vedivox.fgSecondary)
            Text(phrase.translation ?? phrase.problem ?? "Not translated")
                .vedivoxFont(phrase.problem == nil ? .title : .body)
                // Grey until the pause: every new word may rewrite it.
                .foregroundStyle(isDraft || phrase.translation == nil ? Color.Vedivox.fgSecondary : Color.Vedivox.fg)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .vedivoxFont(.body)
            .foregroundStyle(Color.Vedivox.fgSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
