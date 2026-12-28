import SwiftUI

/// The one inline banner (design system: Banner). Warning tone for something
/// the user must fix, neutral for progress and information. `detail` sits
/// under the header row (the drift pair list); with `collapsed` the header
/// becomes a toggle for it and shows a chevron.
struct VedivoxBanner<Leading: View, Trailing: View, Detail: View>: View {
    enum Tone { case warning, neutral }

    let tone: Tone
    let title: String
    var message: String?
    var collapsed: Binding<Bool>?
    let leading: Leading
    let trailing: Trailing
    let detail: Detail

    init(
        _ tone: Tone,
        title: String,
        message: String? = nil,
        collapsed: Binding<Bool>? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() },
        @ViewBuilder detail: () -> Detail = { EmptyView() }
    ) {
        self.tone = tone
        self.title = title
        self.message = message
        self.collapsed = collapsed
        self.leading = leading()
        self.trailing = trailing()
        self.detail = detail()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: VedivoxSpace.m) {
            header
            if collapsed?.wrappedValue != true {
                detail
            }
        }
        .padding(VedivoxSpace.l)
        .background(tone == .warning ? Color.Vedivox.warningSoft : Color.Vedivox.bgCard, in: RoundedRectangle(cornerRadius: VedivoxRadius.m))
        .overlay(RoundedRectangle(cornerRadius: VedivoxRadius.m).strokeBorder(Color.Vedivox.lineSoft))
    }

    @ViewBuilder private var header: some View {
        let row = HStack(spacing: VedivoxSpace.l) {
            leading
                .foregroundStyle(tone == .warning ? Color.Vedivox.warning : Color.Vedivox.fgSecondary)
            VStack(alignment: .leading, spacing: VedivoxSpace.xxs) {
                Text(title)
                    .vedivoxFont(.bodyStrong)
                    .foregroundStyle(Color.Vedivox.fg)
                if let message {
                    Text(message)
                        .vedivoxFont(.caption)
                        .foregroundStyle(Color.Vedivox.fgSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            trailing
            if let collapsed {
                Image(systemName: collapsed.wrappedValue ? "chevron.right" : "chevron.down")
                    .vedivoxFont(.caption)
                    .foregroundStyle(Color.Vedivox.fgSecondary)
            }
        }
        if let collapsed {
            row.contentShape(Rectangle()).onTapGesture { collapsed.wrappedValue.toggle() }
        } else {
            row
        }
    }
}

/// A capsule with a number (design system: CountBadge). Hidden at zero.
struct VedivoxCountBadge: View {
    let count: Int
    var warning = false

    var body: some View {
        if count > 0 {
            Text("\(count)")
                .vedivoxFont(.timecode)
                .foregroundStyle(warning ? Color.Vedivox.fg : Color.Vedivox.fgSecondary)
                .padding(.horizontal, VedivoxSpace.s)
                .padding(.vertical, VedivoxSpace.xxs)
                .background(warning ? Color.Vedivox.warningSoft : Color.Vedivox.bgCard, in: Capsule())
        }
    }
}

/// The uppercase label above a group (design system: SectionHeader).
/// Pass the text in Title Case; the style uppercases it.
struct VedivoxSectionHeader: View {
    let title: String
    var count: Int?

    var body: some View {
        HStack(spacing: VedivoxSpace.s) {
            Text(title)
                .vedivoxFont(.overline)
                .tracking(0.44) // 0.04em at 11pt
                .textCase(.uppercase)
                .foregroundStyle(Color.Vedivox.fgSecondary)
            if let count { VedivoxCountBadge(count: count) }
        }
    }
}

/// A field (design system: TextField): `bgInput`, a 1 pt `line` edge and the shared
/// focus ring — never the system blue one. Goes on a text field or on a row around one,
/// such as a search field with its icon.
private struct VedivoxFieldModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: VedivoxRadius.s)
        content
            .textFieldStyle(.plain)
            .focused($focused)
            .padding(.horizontal, VedivoxSpace.m)
            .padding(.vertical, 5)
            .frame(minHeight: VedivoxSize.control)
            .background(isEnabled ? Color.Vedivox.bgInput : Color.Vedivox.lineSoft, in: shape)
            .overlay(shape.strokeBorder(Color.Vedivox.line))
            .vedivoxFocusRing(focused, shape)
    }
}

extension View {
    func vedivoxField() -> some View { modifier(VedivoxFieldModifier()) }

    /// Window ground in `bg` instead of the system material, which macOS
    /// tints with the wallpaper around the floating sidebar and under the
    /// toolbar. Before macOS 15 the window background is already opaque.
    @ViewBuilder func vedivoxWindowBackground() -> some View {
        if #available(macOS 15.0, *) {
            containerBackground(Color.Vedivox.bg, for: .window)
        } else {
            self
        }
    }

    /// No system grey band under the toolbar: the content's own ground shows
    /// through. Hidden, not painted — a painted toolbar background covers the
    /// sidebar's top and cuts it off under the traffic lights.
    @ViewBuilder func vedivoxToolbarBackgroundHidden() -> some View {
        if #available(macOS 15.0, *) {
            toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            self
        }
    }
}
