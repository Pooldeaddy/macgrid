import AppKit
import ApplicationServices

/// Physical mouse button reported by the tap.
enum TapMouseButton {
    case left, right, other
}

/// Semantic mouse/keyboard events surfaced by the tap. Each handler returns
/// `true` to **consume** the event (stop it reaching other apps).
protocol MouseTapDelegate: AnyObject {
    func mouseDown(_ button: TapMouseButton, atQuartz point: CGPoint, modifiers: NSEvent.ModifierFlags) -> Bool
    func mouseDragged(atQuartz point: CGPoint) -> Bool
    func mouseUp(_ button: TapMouseButton, atQuartz point: CGPoint) -> Bool
    func escapePressed() -> Bool
    /// The tap was disabled for a moment or removed: events may have been missed
    /// (a button release, for instance), so no gesture in progress can be trusted.
    func tapInterrupted()
}

/// A `CGEventTap` that reports raw mouse button and Escape-key events. It does
/// not decide *what* a gesture means — that is the session controller's job;
/// the tap only forwards events and consumes them when the delegate says so.
final class MouseTapController {

    weak var delegate: MouseTapDelegate?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Keyboard tap, created ONLY while a grid session is on screen (⎋ cancels it).
    /// Staying out of the system-wide keyboard path the rest of the time means a
    /// bug here can never cost the user their keyboard while macGrid sits idle.
    private var keyTap: CFMachPort?
    private var keySource: CFRunLoopSource?

    /// Cached trust state. NEVER ask tccd (`AXIsProcessTrusted`) from inside the
    /// callback: it is an IPC that can itself stall, and we are sitting in the
    /// system-wide input path. The permission monitor pushes changes in here.
    private var trusted = true

    /// If one callback takes longer than this we consider ourselves unfit to stay
    /// in the input path. The system's own tap timeout is ~1 s, and by then every
    /// event is already stuttering, so we bail out well before it.
    private static let callbackBudget: CFTimeInterval = 0.3
    private var slowCallbacks = 0

    /// After ejecting ourselves we stay out for a while, then may be started again:
    /// a single hung app must not leave macGrid dead until the user restarts it.
    private static let ejectionCooldown: CFTimeInterval = 30
    private var ejectedAt: CFTimeInterval?

    var isRunning: Bool { eventTap != nil }

    private let escapeKeyCode: Int64 = 53

    /// Tags events we synthesise ourselves so the tap passes them straight
    /// through instead of re-processing them.
    private static let syntheticMarker: Int64 = 0x6D47_7264 // 'mGrd'

    init(delegate: MouseTapDelegate) {
        self.delegate = delegate
    }

    /// Sends a synthetic left-mouse-up to close a left button press that already
    /// reached the app before a chord gesture took over — otherwise the app
    /// treats the still-held button as an in-progress window drag.
    func cancelPendingLeftPress(at point: CGPoint) {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let up = CGEvent(mouseEventSource: source,
                               mouseType: .leftMouseUp,
                               mouseCursorPosition: point,
                               mouseButton: .left) else { return }
        up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticMarker)
        up.post(tap: .cgSessionEventTap)
    }

    // MARK: - Lifecycle

    private static let mouseMask: CGEventMask =
        (1 << CGEventType.leftMouseDown.rawValue) |
        (1 << CGEventType.leftMouseDragged.rawValue) |
        (1 << CGEventType.leftMouseUp.rawValue) |
        (1 << CGEventType.rightMouseDown.rawValue) |
        (1 << CGEventType.rightMouseDragged.rawValue) |
        (1 << CGEventType.rightMouseUp.rawValue) |
        (1 << CGEventType.otherMouseDown.rawValue) |
        (1 << CGEventType.otherMouseDragged.rawValue) |
        (1 << CGEventType.otherMouseUp.rawValue)

    private static let keyMask: CGEventMask = (1 << CGEventType.keyDown.rawValue)

    /// Creates an enabled tap on the session event stream, wired to `handle`.
    private func makeTap(mask: CGEventMask) -> (CFMachPort, CFRunLoopSource)? {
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
            return nil
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return (tap, source)
    }

    /// Removes a tap from the input path for good. Invalidating the mach port is
    /// NOT optional — see `stop()`.
    private func tearDown(_ port: inout CFMachPort?, _ source: inout CFRunLoopSource?) {
        if let p = port {
            CGEvent.tapEnable(tap: p, enable: false)
            CFMachPortInvalidate(p)
        }
        if let s = source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes)
            CFRunLoopSourceInvalidate(s)
        }
        port = nil
        source = nil
    }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }
        if let ejectedAt, CACurrentMediaTime() - ejectedAt < Self.ejectionCooldown { return false }
        ejectedAt = nil
        guard let (tap, source) = makeTap(mask: Self.mouseMask) else { return false }
        eventTap = tap
        runLoopSource = source
        return true
    }

    /// Starts watching the keyboard, only to catch ⎋ while a session is on screen.
    func beginKeyCapture() {
        guard keyTap == nil, trusted, eventTap != nil else { return }
        guard let (tap, source) = makeTap(mask: Self.keyMask) else { return }
        keyTap = tap
        keySource = source
    }

    /// Leaves the keyboard path as soon as the session ends.
    func endKeyCapture() {
        tearDown(&keyTap, &keySource)
    }

    /// Tears the tap down completely.
    ///
    /// Invalidating the mach port is NOT optional: dropping the run loop source
    /// alone leaves the port registered with the window server with nobody
    /// answering it, so every system event stalls on its timeout — mouse and
    /// keyboard included. That is a system-wide input freeze caused by us.
    func stop() {
        let wasRunning = isRunning
        tearDown(&keyTap, &keySource)
        tearDown(&eventTap, &runLoopSource)
        slowCallbacks = 0
        if wasRunning { delegate?.tapInterrupted() }
    }

    /// Called by the permission monitor. Losing the permission ejects us from the
    /// input path immediately instead of waiting for an event to notice.
    func setTrusted(_ value: Bool) {
        trusted = value
        if !value {
            stop()
            ejectedAt = nil // not our fault: start again as soon as it's granted
        }
    }

    /// Leaves the input path *right now* (safe to call from inside the callback)
    /// and finishes the teardown on the main thread, where releasing the port is
    /// safe. Events flow normally again from the moment the tap is disabled.
    private func eject(reason: String) {
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let tap = keyTap { CGEvent.tapEnable(tap: tap, enable: false) }
        ejectedAt = CACurrentMediaTime()
        NSLog("macGrid: event tap ejected from the input path (\(reason))")
        DispatchQueue.main.async { [weak self] in self?.stop() }
    }

    /// Re-enable after macOS disables the tap (timeout / user input storm) —
    /// but only while we still hold Accessibility permission. If the permission
    /// was revoked at runtime, re-arming would put an unusable active tap back
    /// into the global input path: every system event would then stall on the
    /// tap's ~1s timeout, freezing all input. In that case we tear the tap down
    /// instead; the app re-creates it when the permission is granted again.
    private func reEnableIfNeeded(_ type: CGEventType) -> Bool {
        guard type == .tapDisabledByTimeout || type == .tapDisabledByUserInput,
              eventTap != nil else { return false }
        // A timeout means we already stalled the input path once. Re-arm only if
        // we are still trusted AND it has not become a habit.
        if trusted && slowCallbacks == 0 {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            if let tap = keyTap { CGEvent.tapEnable(tap: tap, enable: true) }
            delegate?.tapInterrupted()
        } else {
            eject(reason: trusted ? "repeated timeouts" : "permission revoked")
        }
        return true
    }

    // MARK: - Event routing

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if reEnableIfNeeded(type) { return nil }

        // Permission can be revoked at any moment; get out before doing work that
        // would now hang on failing Accessibility calls.
        guard trusted else {
            eject(reason: "not trusted")
            return Unmanaged.passUnretained(event)
        }

        let started = CACurrentMediaTime()
        defer { noteCallbackDuration(CACurrentMediaTime() - started) }

        // Never re-process our own synthetic events.
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker {
            return Unmanaged.passUnretained(event)
        }

        guard let delegate else { return Unmanaged.passUnretained(event) }
        let point = event.location

        func pass() -> Unmanaged<CGEvent>? { Unmanaged.passUnretained(event) }
        func consumeOrPass(_ consumed: Bool) -> Unmanaged<CGEvent>? { consumed ? nil : pass() }

        switch type {
        case .keyDown:
            if event.getIntegerValueField(.keyboardEventKeycode) == escapeKeyCode {
                return consumeOrPass(delegate.escapePressed())
            }
            return pass()

        case .leftMouseDown:
            return consumeOrPass(delegate.mouseDown(.left, atQuartz: point,
                                                    modifiers: Self.modifiers(from: event.flags)))
        case .rightMouseDown:
            return consumeOrPass(delegate.mouseDown(.right, atQuartz: point,
                                                    modifiers: Self.modifiers(from: event.flags)))
        case .otherMouseDown:
            return consumeOrPass(delegate.mouseDown(.other, atQuartz: point,
                                                    modifiers: Self.modifiers(from: event.flags)))

        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return consumeOrPass(delegate.mouseDragged(atQuartz: point))

        case .leftMouseUp:
            return consumeOrPass(delegate.mouseUp(.left, atQuartz: point))
        case .rightMouseUp:
            return consumeOrPass(delegate.mouseUp(.right, atQuartz: point))
        case .otherMouseUp:
            return consumeOrPass(delegate.mouseUp(.other, atQuartz: point))

        default:
            return pass()
        }
    }

    /// Watchdog: a slow callback means we are delaying everyone's input. One
    /// hiccup is tolerated (a busy app answering Accessibility late); two in a
    /// row and we remove ourselves rather than keep degrading the whole system.
    private func noteCallbackDuration(_ elapsed: CFTimeInterval) {
        guard elapsed > Self.callbackBudget else {
            slowCallbacks = 0
            return
        }
        slowCallbacks += 1
        NSLog("macGrid: slow event-tap callback (\(Int(elapsed * 1000)) ms)")
        if slowCallbacks >= 2 { eject(reason: "callback too slow") }
    }

    /// Maps `CGEventFlags` to the device-independent `NSEvent.ModifierFlags`.
    private static func modifiers(from flags: CGEventFlags) -> NSEvent.ModifierFlags {
        var m: NSEvent.ModifierFlags = []
        if flags.contains(.maskCommand) { m.insert(.command) }
        if flags.contains(.maskAlternate) { m.insert(.option) }
        if flags.contains(.maskControl) { m.insert(.control) }
        if flags.contains(.maskShift) { m.insert(.shift) }
        return m
    }
}
