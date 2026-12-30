import AppKit
import SwiftUI

extension Color {
    /// A token with a value per appearance, as 0xRRGGBB.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            NSColor(hex(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light))
        }))
    }
}

private func hex(_ value: UInt32) -> Color {
    Color(red: Double((value >> 16) & 0xff) / 255, green: Double((value >> 8) & 0xff) / 255, blue: Double(value & 0xff) / 255)
}

/// An OKLCH colour, converted with the same tested math as speaker colours.
private func oklch(_ l: Double, _ c: Double, _ h: Double) -> Color {
    let rgb = SpeakerHueMath.srgb(l: l, c: c, h: h)
    return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
}

// The values come from design/tokens.json through Tokens.swift (generated); what each means is in
// design/RULES.md. Here are the second names of the same values and the colours only Vedivox has.
extension Color {
    enum Vedivox {
        static let bgInput = bgCard

        /// Never readable text: disabled glyphs, placeholders, inactive marks. Two text greys only
        /// (`fg`, `fgSecondary`): a third, lighter one failed 4.5:1. Rank metadata by size instead.
        static let fgQuaternary = line

        /// The action fill: the main button, play, capsules. Its label is `accentFg`.
        static let accent = fg
        /// The action colour as text or a mark on a ground: text buttons, checked boxes, the active chunk.
        /// Text that opens something is `link`.
        static let accentText = fg
        /// Fill of multi-selected segments (with a `line` edge) and of the chunk under the playhead (without).
        static let selection = bgActive

        /// An error or a loss. Never a live recording, which is `recording`.
        static let danger = Color(light: 0x852535, dark: 0xf6a3af)
        static let dangerSoft = danger.opacity(0.1)
        static let warning = Color(light: 0x78440f, dark: 0xe7b369)
        static let warningSoft = warning.opacity(0.12)
        static let success = Color(light: 0x1c5e39, dark: 0x81d39f)
        static let scrim = Color.black.opacity(0.45)

        /// Drawings in Settings: the same in both themes.
        enum Picture {
            static let straw = oklch(0.90, 0.075, 90)
            static let dusk = oklch(0.78, 0.06, 268)
            static let night = oklch(0.55, 0.08, 268)
            static let rose = oklch(0.87, 0.05, 25)
            static let mint = oklch(0.88, 0.05, 165)
            static let wave = oklch(0.38, 0.06, 268)
            /// The word on the banner of Agents, in the colors of its drawing.
            static let paper = hex(0xf7efdc)
            static let ink = hex(0x1a2030)
            static let voices = [oklch(0.70, 0.12, 255), oklch(0.74, 0.10, 175), oklch(0.70, 0.13, 310)]

            /// The plates of the agents, and what is drawn on them.
            static let claude = hex(0xd97757)
            static let onClaude = hex(0xffffff)
            static let codex = hex(0xffffff)
            static let onCodex = hex(0x111111)

            /// The little app window of the theme pictures.
            static func ground(dark: Bool) -> Color { dark ? oklch(0.215, 0.012, 265) : oklch(0.99, 0.002, 120) }
            static func sidebar(dark: Bool) -> Color { dark ? oklch(0.17, 0.012, 265) : oklch(0.94, 0.008, 110) }
            static func text(dark: Bool) -> Color { dark ? oklch(0.45, 0.015, 265) : oklch(0.80, 0.01, 265) }
        }
    }

    // Per-speaker color from the persistent hue (0..<360), in OKLCH so every
    // hue reads at the same lightness: oklch(0.37 0.14 h) light — darker than
    // the bundle's 0.50, which fell under 4.5:1 on the muted grounds, and than
    // 0.40, which fell under it on the darker `bgActive` — and
    // oklch(0.80 0.11 h) dark. design/gen.py checks the contrast of every hue.
    static func speaker(hue: Double, scheme: ColorScheme) -> Color {
        scheme == .dark ? oklch(0.80, 0.11, hue) : oklch(0.37, 0.14, hue)
    }

    // Avatar / chip tint: oklch(0.95 0.04 h) light, oklch(0.30 0.06 h / 0.35) dark.
    static func speakerBg(hue: Double, scheme: ColorScheme) -> Color {
        scheme == .dark ? oklch(0.30, 0.06, hue).opacity(0.35) : oklch(0.95, 0.04, hue)
    }

    /// Transcript speaker-name color. UNKNOWN is not a persona — it renders
    /// muted instead of a stable hue (the djb2 fallback lands "UNKNOWN" on
    /// red, which reads as an alarm).
    static func speakerLabel(_ label: String?, key: String, scheme: ColorScheme) -> Color {
        if label == "UNKNOWN" { return Color.Vedivox.fgSecondary }
        return speaker(hue: SpeakerHue.for(key), scheme: scheme)
    }
}
