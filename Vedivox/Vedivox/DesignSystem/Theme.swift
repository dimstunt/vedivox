import AppKit
import SwiftUI

enum VedivoxTheme: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Same as the system"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// The one place the theme is applied: windows, popovers and AppKit
    /// menus all inherit NSApp.appearance, and `nil` (System) follows macOS.
    /// SwiftUI's .preferredColorScheme is not used — it forced only the window,
    /// so context menus resolved against the system appearance (white on
    /// white), and set back to nil it never released the window.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// Apply to the whole app; call at launch and on theme change.
    func applyToApp() {
        NSApp.appearance = nsAppearance
    }
}
