import CoreGraphics
import Foundation

/// Reports fn (🌐) going down and up system-wide, and any key pressed while it
/// is held. Installed only while fn is bound to dictation.
///
/// A listen-only event tap: it never holds or swallows an event. It needs the
/// Accessibility permission Vedivox already asks for dictation (or Input
/// Monitoring); without it `start()` fails and fn does nothing.
@MainActor
final class FnKeyWatch {
    enum Event: Equatable {
        case down, up, otherKey
    }

    private let onEvent: (Event) -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var isDown = false

    /// kVK_Function; 179 is what some newer keyboards report for 🌐.
    private static let fnKeyCodes: Set<Int64> = [63, 179]

    init(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
    }

    var isRunning: Bool { tap != nil }

    /// False when the tap cannot be created — no permission.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue) | CGEventMask(1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            if let refcon {
                let watch = Unmanaged<FnKeyWatch>.fromOpaque(refcon).takeUnretainedValue()
                MainActor.assumeIsolated { watch.handle(type, event) }
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        if let tap { DictationController.removeEventTap(tap, source: source) }
        tap = nil
        source = nil
        isDown = false
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Switched off by the system; without this fn silently stops working.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            guard Self.fnKeyCodes.contains(event.getIntegerValueField(.keyboardEventKeycode)) else { return }
            let down = event.flags.contains(.maskSecondaryFn)
            guard down != isDown else { return }
            isDown = down
            onEvent(down ? .down : .up)
        case .keyDown where isDown:
            onEvent(.otherKey)
        default:
            break
        }
    }
}
