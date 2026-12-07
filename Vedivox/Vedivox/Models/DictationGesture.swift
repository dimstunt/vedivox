import Foundation

/// What a press and a release of a dictation key do: the toggle (press, speak,
/// press again), hold to dictate (speak while holding, release to insert), and
/// both on one key.
///
/// Pure, so the decisions are testable without a keyboard: `DictationController`
/// feeds it presses and releases with their times and does what it returns.
struct DictationGesture {
    /// The part a key plays. A key bound to both Dictation and Hold to Dictate
    /// is `dual`: recording starts on the press, a quick tap then keeps it
    /// going like the toggle, a longer hold ends it on release.
    enum Role: Equatable, Sendable {
        case toggle, hold, dual
    }

    enum Action: Equatable, Sendable {
        case none
        /// Whatever the toggle hotkey does — start, or finish and insert.
        case toggle
        case start
        /// Finish and insert.
        case finish
        /// Drop the recording, insert nothing.
        case cancel
    }

    /// A press of a dual key shorter than this is a tap.
    static let tapLimit: TimeInterval = 0.3

    private var pressedAt: TimeInterval?
    private var role: Role = .toggle
    /// This press started the dictation, so its release may end it.
    private var started = false
    /// Another key went down while this one was held (fn+F1, fn+←): fn was
    /// used as a modifier, not as the dictation key.
    private var interrupted = false

    /// `dictating`: a dictation is already starting, recording or being recognized.
    mutating func press(_ role: Role, at time: TimeInterval, dictating: Bool) -> Action {
        guard pressedAt == nil else { return .none } // auto-repeat, or a second key mid-hold
        pressedAt = time
        self.role = role
        interrupted = false
        started = role != .toggle && !dictating
        switch role {
        case .toggle: return .none // acts on release, as it always has
        case .hold, .dual: return dictating ? .finish : .start
        }
    }

    mutating func release(at time: TimeInterval) -> Action {
        guard let pressedAt else { return .none }
        defer {
            self.pressedAt = nil
            started = false
        }
        guard !interrupted else { return .none }
        switch role {
        case .toggle: return .toggle
        case .hold: return started ? .finish : .none
        case .dual: return started && time - pressedAt >= Self.tapLimit ? .finish : .none
        }
    }

    /// Another key went down while the dictation key is held — only seen for fn,
    /// which is a modifier as well. A dictation this press started is dropped.
    mutating func otherKey() -> Action {
        guard pressedAt != nil, !interrupted else { return .none }
        interrupted = true
        return started ? .cancel : .none
    }
}

/// fn (🌐) as the key of Dictation or Hold to Dictate. KeyboardShortcuts cannot
/// record a bare modifier, so this is a separate switch beside each recorder.
enum DictationFnKey {
    static let toggleDefaultsKey = "dictationToggleUsesFn"
    static let holdDefaultsKey = "dictationHoldUsesFn"

    static func usesFn(forToggle toggle: Bool, in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: toggle ? toggleDefaultsKey : holdDefaultsKey)
    }

    /// Whether macOS does something of its own on fn: Keyboard → «Press 🌐 key
    /// to» is anything but «Do Nothing» (0). Unset is not 0 — the default
    /// shows emoji or changes the input source.
    static func systemUsesFn(_ fnUsageType: Any?) -> Bool {
        (fnUsageType as? Int) != 0
    }

    static var systemUsesFnNow: Bool {
        systemUsesFn(UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType"))
    }
}
