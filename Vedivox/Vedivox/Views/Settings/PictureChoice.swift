import SwiftUI

/// A choice that is easier to see than to read: a picture, a title and one line for each option.
/// The chosen one has a ring around its picture and a semibold title.
struct PictureChoice<Value: Hashable, Picture: View>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    var caption: (Value) -> String? = { _ in nil }
    @ViewBuilder let picture: (Value) -> Picture

    var body: some View {
        HStack(alignment: .top, spacing: VedivoxSpace.l) {
            ForEach(options, id: \.self) { option in
                let isChosen = option == selection
                Button { selection = option } label: {
                    VStack(spacing: VedivoxSpace.xxs) {
                        picture(option)
                            .frame(width: 150, height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: VedivoxRadius.m))
                            .padding(5)
                            .overlay {
                                if isChosen {
                                    RoundedRectangle(cornerRadius: VedivoxRadius.m + 5).strokeBorder(Color.Vedivox.fg, lineWidth: 2)
                                }
                            }
                            .padding(.bottom, VedivoxSpace.xxs)
                        Text(title(option))
                            .vedivoxFont(isChosen ? .bodyStrong : .body)
                        if let caption = caption(option) {
                            Text(caption)
                                .vedivoxFont(.caption)
                                .foregroundStyle(Color.Vedivox.fgSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .frame(width: 170)
                    .padding(VedivoxSpace.s)
                }
                .buttonStyle(.vedivoxRow(active: false))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, VedivoxSpace.l)
    }
}

/// Bars of a sound wave.
struct VoiceBars: View {
    let heights: [CGFloat]
    var barWidth: CGFloat = 5
    var color: (Int) -> Color = { _ in Color.Vedivox.Picture.wave }

    var body: some View {
        HStack(spacing: VedivoxSpace.xs) {
            ForEach(heights.indices, id: \.self) { index in
                Capsule().fill(color(index)).frame(width: barWidth, height: heights[index])
            }
        }
        .accessibilityHidden(true)
    }
}

/// What happens to the sound: a gap in it, silence, or no change.
struct BackgroundAudioPicture: View {
    let choice: DictationBackgroundAudio

    var body: some View {
        switch choice {
        case .pause: picture([18, 34, 8, 8, 8, 8, 34, 18], on: Color.Vedivox.Picture.mint)
        case .mute: picture([8, 8, 8, 8, 8, 8, 8, 8], on: Color.Vedivox.Picture.dusk)
        case .off: picture([18, 34, 50, 28, 44, 24, 36, 18], on: Color.Vedivox.Picture.rose)
        }
    }

    private func picture(_ heights: [CGFloat], on ground: Color) -> some View {
        ZStack {
            ground
            VoiceBars(heights: heights)
        }
    }
}

/// A little Vedivox window in the theme; for the system's one, half in each.
struct ThemePicture: View {
    let theme: VedivoxTheme

    var body: some View {
        switch theme {
        case .light: scene(dark: false, on: Color.Vedivox.Picture.straw)
        case .dark: scene(dark: true, on: Color.Vedivox.Picture.dusk)
        case .system:
            ZStack {
                scene(dark: false, on: Color.Vedivox.Picture.straw)
                scene(dark: true, on: Color.Vedivox.Picture.night).clipShape(RightHalf())
            }
        }
    }

    private func scene(dark: Bool, on ground: Color) -> some View {
        ZStack(alignment: .bottom) {
            ground
            HStack(spacing: 0) {
                Color.Vedivox.Picture.sidebar(dark: dark).frame(width: 28)
                VStack(spacing: 0) {
                    ForEach(0 ..< 3) { Color.Vedivox.Picture.voices[$0] }
                }
                .frame(width: 4)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach([64, 48, 70, 40, 58] as [CGFloat], id: \.self) { width in
                        Capsule().fill(Color.Vedivox.Picture.text(dark: dark)).frame(width: width, height: 4)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.Vedivox.Picture.ground(dark: dark))
            }
            .frame(width: 122, height: 76)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: VedivoxRadius.s, topTrailingRadius: VedivoxRadius.s))
        }
    }

    /// Right of a slanted line through the middle.
    private struct RightHalf: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.width * 0.56, y: 0))
                path.addLine(to: CGPoint(x: rect.maxX, y: 0))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.width * 0.44, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}
