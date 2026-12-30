import SwiftUI

/// The states of every button, one table for all the styles below (design/RULES.md, «Components»):
/// rest, hover, press, keyboard focus, disabled.
private struct ButtonStates<S: InsettableShape>: ViewModifier {
    enum Look {
        /// Hover and press move the fill 15% and 30% towards `wash`.
        case filled(Color, label: Color, wash: Color)
        case outlined
        /// No edge at rest: a toolbar button or a list row.
        case plain(selected: Bool)
        case segment(selected: Bool)
    }

    let look: Look
    let shape: S
    let pressed: Bool
    /// Disabled because its own action is running, and the label says so: keeps its look.
    var showsProgress = false

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @Environment(\.vedivoxHovered) private var forcedHover
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(label)
            .background { shape.fill(fill).overlay(shape.fill(wash)) }
            .overlay { if hasEdge { shape.strokeBorder(Color.Vedivox.line) } }
            .vedivoxFocusRing(isFocused, shape)
            // Only when the ring above is drawn: a focused button never goes without one.
            .focusEffectDisabled(isFocused)
            .contentShape(shape)
            .onHover { hovering = $0 }
    }

    private var isDimmed: Bool { !isEnabled && !showsProgress }
    private var isHovered: Bool { isEnabled && (hovering || forcedHover) }

    private var label: Color {
        switch look {
        case .filled(_, let label, _): isDimmed ? Color.Vedivox.fgSecondary : label
        case .outlined: isDimmed ? Color.Vedivox.fgSecondary : Color.Vedivox.fg
        // Disabled but selected stays readable: it says what the value is.
        case .plain(selected: true), .segment(selected: true): Color.Vedivox.fg
        case .plain, .segment: isDimmed ? Color.Vedivox.fgQuaternary : Color.Vedivox.fg
        }
    }

    private var fill: Color {
        switch look {
        case .filled(let fill, _, _): return isDimmed ? Color.Vedivox.lineSoft : fill
        case .outlined where isDimmed: return Color.Vedivox.lineSoft
        case .plain(selected: true): return Color.Vedivox.bgActive
        case .segment(selected: true): return Color.Vedivox.bgCard
        default: return pressed ? Color.Vedivox.bgActive : isHovered ? Color.Vedivox.bgHover : .clear
        }
    }

    private var wash: Color {
        guard case .filled(_, _, let wash) = look, !isDimmed else { return .clear }
        return wash.opacity(pressed ? 0.3 : isHovered ? 0.15 : 0)
    }

    private var hasEdge: Bool {
        switch look {
        case .outlined: !isDimmed
        case .segment(let selected): selected
        case .filled, .plain: false
        }
    }
}

extension View {
    /// Keyboard focus, the same for all controls: a 2 pt ring 1 pt away from the edge.
    func vedivoxFocusRing(_ isFocused: Bool, _ shape: some InsettableShape) -> some View {
        overlay {
            if isFocused {
                shape.inset(by: -3).strokeBorder(Color.Vedivox.focus, lineWidth: 2)
            }
        }
    }

    fileprivate func buttonLabel(horizontal: CGFloat = 10) -> some View {
        vedivoxFont(.label)
            .padding(.horizontal, horizontal)
            .padding(.vertical, 5)
            .frame(minHeight: VedivoxSize.control)
    }
}

private let controlShape = RoundedRectangle(cornerRadius: VedivoxRadius.s)

/// An ordinary button: an edge and no fill.
struct VedivoxGhostButtonStyle: ButtonStyle {
    /// Disabled because its own action is running, and the label says so: not dimmed.
    var showsProgress = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .buttonLabel()
            .modifier(ButtonStates(look: .outlined, shape: controlShape, pressed: configuration.isPressed, showsProgress: showsProgress))
    }
}

extension ButtonStyle where Self == VedivoxGhostButtonStyle {
    static var vedivoxGhost: VedivoxGhostButtonStyle { VedivoxGhostButtonStyle() }
}

/// A large button with a picture and a state in it. A `marked` one has an ink edge.
struct VedivoxTileButtonStyle: ButtonStyle {
    var marked = false
    /// Disabled because its own action is running, and the label says so: not dimmed.
    var showsProgress = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: VedivoxRadius.m)
        configuration.label
            .modifier(ButtonStates(look: .outlined, shape: shape, pressed: configuration.isPressed, showsProgress: showsProgress))
            .overlay { if marked { shape.strokeBorder(Color.Vedivox.fg, lineWidth: 2) } }
    }
}

/// The main button, one for each area: an ink fill. Replaces `.borderedProminent`,
/// which paints the macOS system accent.
struct VedivoxProminentButtonStyle: ButtonStyle {
    var fill = Color.Vedivox.accent
    var label = Color.Vedivox.accentFg
    var wash = Color.Vedivox.bg

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .buttonLabel()
            .modifier(ButtonStates(look: .filled(fill, label: label, wash: wash), shape: controlShape, pressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == VedivoxProminentButtonStyle {
    static var vedivoxProminent: VedivoxProminentButtonStyle { VedivoxProminentButtonStyle() }
    /// Stop in the sidebar recording block only: solid red means a recording
    /// is live. Start is `.vedivoxProminent`.
    static var vedivoxRecord: VedivoxProminentButtonStyle {
        VedivoxProminentButtonStyle(fill: Color.Vedivox.recording, label: Color.Vedivox.onRecording, wash: Color.Vedivox.fg)
    }
}

/// A button of a toolbar: no edge. `active` is one that is switched on.
struct VedivoxToolbarButtonStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .buttonLabel(horizontal: VedivoxSpace.s)
            .modifier(ButtonStates(look: .plain(selected: active), shape: controlShape, pressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == VedivoxToolbarButtonStyle {
    static func vedivoxToolbar(active: Bool) -> VedivoxToolbarButtonStyle { VedivoxToolbarButtonStyle(active: active) }
}

/// Icon-only toolbar button: an SF Symbol inside a 20×20 hit box.
/// Replaces `.borderless`.
struct VedivoxIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 20, height: 20)
            .modifier(ButtonStates(look: .plain(selected: false), shape: controlShape, pressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == VedivoxIconButtonStyle {
    static var vedivoxIcon: VedivoxIconButtonStyle { VedivoxIconButtonStyle() }
}

/// The player's Play / Pause: the main button as a circle.
struct VedivoxPlayButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: VedivoxSize.control, height: VedivoxSize.control)
            .modifier(ButtonStates(
                look: .filled(Color.Vedivox.accent, label: Color.Vedivox.accentFg, wash: Color.Vedivox.bg),
                shape: Circle(), pressed: configuration.isPressed
            ))
    }
}

extension ButtonStyle where Self == VedivoxPlayButtonStyle {
    static var vedivoxPlay: VedivoxPlayButtonStyle { VedivoxPlayButtonStyle() }
}

/// Selectable list row: no fill at rest. The label brings its own padding and sets the title of an
/// `active` row in semibold.
struct VedivoxRowButtonStyle: ButtonStyle {
    let active: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(ButtonStates(look: .plain(selected: active), shape: controlShape, pressed: configuration.isPressed))
    }
}

extension EnvironmentValues {
    /// Draws the buttons as if under the pointer: snapshots render offscreen, with no pointer to hover.
    @Entry var vedivoxHovered = false
}

extension ButtonStyle where Self == VedivoxRowButtonStyle {
    static func vedivoxRow(active: Bool) -> VedivoxRowButtonStyle { VedivoxRowButtonStyle(active: active) }
}

/// One of a few choices, all in sight (design system: segments). Replaces `.pickerStyle(.segmented)`,
/// which paints the macOS system look.
struct VedivoxSegments<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    var help: (Value) -> String = { _ in "" }

    var body: some View {
        HStack(spacing: VedivoxSpace.xxs) {
            ForEach(options, id: \.0) { value, title in
                Button { selection = value } label: {
                    Text(title).fixedSize()
                }
                .buttonStyle(SegmentButtonStyle(selected: value == selection))
                .accessibilityAddTraits(value == selection ? .isSelected : [])
                .help(help(value))
            }
        }
        .padding(VedivoxSpace.xxs)
        .background(Color.Vedivox.bgSidebar, in: RoundedRectangle(cornerRadius: VedivoxRadius.m))
        .overlay(RoundedRectangle(cornerRadius: VedivoxRadius.m).strokeBorder(Color.Vedivox.lineSoft))
    }
}

private struct SegmentButtonStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .vedivoxFont(.label)
            .padding(.horizontal, VedivoxSpace.m)
            .padding(.vertical, VedivoxSpace.xs)
            .modifier(ButtonStates(look: .segment(selected: selected), shape: controlShape, pressed: configuration.isPressed))
    }
}

/// One capsule floating over content: the transcript's Follow pill.
struct VedivoxFloatingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .vedivoxFont(.label)
            .padding(.horizontal, VedivoxSpace.l)
            .padding(.vertical, VedivoxSpace.m)
            .modifier(ButtonStates(
                look: .filled(Color.Vedivox.accent, label: Color.Vedivox.accentFg, wash: Color.Vedivox.bg),
                shape: Capsule(), pressed: configuration.isPressed
            ))
            .background(Capsule().fill(Color.Vedivox.bg).shadow(color: .black.opacity(0.28), radius: 8, y: 2)) // shadow-float
    }
}

extension ButtonStyle where Self == VedivoxFloatingButtonStyle {
    static var vedivoxFloating: VedivoxFloatingButtonStyle { VedivoxFloatingButtonStyle() }
}

/// A round icon button floating over a list: the sidebar's Reveal in Sidebar.
/// Quiet next to `vedivoxFloating` — it is always there while a meeting is open.
struct VedivoxFloatingIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: VedivoxSize.control, height: VedivoxSize.control)
            .modifier(ButtonStates(look: .outlined, shape: Circle(), pressed: configuration.isPressed))
            .background(Circle().fill(Color.Vedivox.bgCard).shadow(color: .black.opacity(0.18), radius: 4, y: 1)) // shadow-float, softer
    }
}

extension ButtonStyle where Self == VedivoxFloatingIconButtonStyle {
    static var vedivoxFloatingIcon: VedivoxFloatingIconButtonStyle { VedivoxFloatingIconButtonStyle() }
}

/// An action inside text. Exists because macOS's `.buttonStyle(.link)` paints
/// `NSColor.linkColor` (system blue) and ignores the environment tint.
struct VedivoxLinkButtonStyle: ButtonStyle {
    var color = Color.Vedivox.accentText
    var hoverColor = Color.Vedivox.accentText

    func makeBody(configuration: Configuration) -> some View {
        LinkBody(configuration: configuration, color: color, hoverColor: hoverColor)
    }

    private struct LinkBody: View {
        let configuration: Configuration
        let color: Color
        let hoverColor: Color
        @State private var hovering = false

        var body: some View {
            configuration.label
                .foregroundStyle(hovering ? hoverColor : color)
                .underline(hovering)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

extension ButtonStyle where Self == VedivoxLinkButtonStyle {
    static var vedivoxLink: VedivoxLinkButtonStyle { VedivoxLinkButtonStyle() }
    /// The time beside a line of the transcript: quiet until the pointer is on it.
    static func vedivoxTime(active: Bool = false) -> VedivoxLinkButtonStyle {
        VedivoxLinkButtonStyle(color: active ? Color.Vedivox.fg : Color.Vedivox.fgSecondary, hoverColor: Color.Vedivox.link)
    }
}
