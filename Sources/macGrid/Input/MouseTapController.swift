import AppKit

/// Semantic mouse/keyboard events surfaced by the tap. Each handler returns
/// `true` to **consume** the event (stop it reaching other apps).
protocol MouseTapDelegate: AnyObject {
    func triggerDown(atQuartz point: CGPoint) -> Bool
    func triggerDragged(toQuartz point: CGPoint) -> Bool
    func triggerUp(atQuartz point: CGPoint) -> Bool
    func leftDown(atQuartz point: CGPoint) -> Bool
    func leftDragged(toQuartz point: CGPoint) -> Bool
    func leftUp(atQuartz point: CGPoint) -> Bool
    func escapePressed() -> Bool
}

/// A `CGEventTap` that watches the mouse (for the WindowGrid-style gesture) and
/// the Escape key (to cancel). It never interprets *which* window is targeted —
/// that is the session controller's job; the tap only reports semantic events
/// and consumes them when the delegate says so.
final class MouseTapController {

    weak var delegate: MouseTapDelegate?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    private let escapeKeyCode: Int64 = 53

    init(delegate: MouseTapDelegate) {
        self.delegate = delegate
    }

    // MARK: - Lifecycle

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }

        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDragged.rawValue) |
            (1 << CGEventType.rightMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<MouseTapController>.fromOpaque(refcon).takeUnretainedValue()
            return controller.handle(type: type, event: event)
        }

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                          place: .headInsertEventTap,
                                          options: .defaultTap,
                                          eventsOfInterest: mask,
                                          callback: callback,
                                          userInfo: refcon) else {
            NSLog("macGrid: failed to create event tap (Accessibility permission missing?)")
            return false
        }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    /// Re-enable after macOS disables the tap (timeout / user input storm).
    private func reEnableIfNeeded(_ type: CGEventType) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput, let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    // MARK: - Event routing

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        reEnableIfNeeded(type)

        guard let delegate else { return Unmanaged.passUnretained(event) }
        let point = event.location

        let settings = Settings.shared
        let triggerButton = settings.mouseButton
        let mouseTriggerActive = settings.enabled && settings.mouseTriggerEnabled

        func consumeOrPass(_ consumed: Bool) -> Unmanaged<CGEvent>? {
            consumed ? nil : Unmanaged.passUnretained(event)
        }

        switch type {
        case .keyDown:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == escapeKeyCode {
                return consumeOrPass(delegate.escapePressed())
            }
            return Unmanaged.passUnretained(event)

        // Right button as trigger
        case .rightMouseDown where triggerButton == .right && mouseTriggerActive:
            guard modifiersMatch(event.flags, settings.mouseModifiers) else {
                return Unmanaged.passUnretained(event)
            }
            return consumeOrPass(delegate.triggerDown(atQuartz: point))
        case .rightMouseDragged where triggerButton == .right:
            return consumeOrPass(delegate.triggerDragged(toQuartz: point))
        case .rightMouseUp where triggerButton == .right:
            return consumeOrPass(delegate.triggerUp(atQuartz: point))

        // Middle button as trigger
        case .otherMouseDown where triggerButton == .middle && mouseTriggerActive:
            guard event.getIntegerValueField(.mouseEventButtonNumber) == 2,
                  modifiersMatch(event.flags, settings.mouseModifiers) else {
                return Unmanaged.passUnretained(event)
            }
            return consumeOrPass(delegate.triggerDown(atQuartz: point))
        case .otherMouseDragged where triggerButton == .middle:
            return consumeOrPass(delegate.triggerDragged(toQuartz: point))
        case .otherMouseUp where triggerButton == .middle:
            return consumeOrPass(delegate.triggerUp(atQuartz: point))

        // Left button — only meaningful while a keyboard session is armed.
        case .leftMouseDown:
            return consumeOrPass(delegate.leftDown(atQuartz: point))
        case .leftMouseDragged:
            return consumeOrPass(delegate.leftDragged(toQuartz: point))
        case .leftMouseUp:
            return consumeOrPass(delegate.leftUp(atQuartz: point))

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    /// True when exactly the required modifiers (among ⌘⌥⌃⇧) are held.
    private func modifiersMatch(_ flags: CGEventFlags, _ required: NSEvent.ModifierFlags) -> Bool {
        func has(_ cg: CGEventFlags, _ ns: NSEvent.ModifierFlags) -> (Bool, Bool) {
            (flags.contains(cg), required.contains(ns))
        }
        let checks = [
            has(.maskCommand, .command),
            has(.maskAlternate, .option),
            has(.maskControl, .control),
            has(.maskShift, .shift)
        ]
        return checks.allSatisfy { $0.0 == $0.1 }
    }
}
