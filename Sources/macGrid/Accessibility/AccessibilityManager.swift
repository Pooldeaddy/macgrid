import AppKit
import ApplicationServices

/// Thin wrapper over the Accessibility (AX) API for locating and resizing
/// windows belonging to other applications. All rects use **Quartz**
/// coordinates (top-left origin), which is what AX expects.
enum AccessibilityManager {

    /// Upper bound for any single AX request. AX calls are synchronous IPC to
    /// the target app; some of them run on the event-tap (main) thread (window
    /// hit-testing, frame reads). Without a bound, a slow or unresponsive app —
    /// e.g. System Settings mid TCC-grant — stalls that thread and, because our
    /// event tap is active, freezes all mouse and keyboard input. This caps the
    /// wait so the tap thread always keeps flowing.
    private static let messagingTimeout: Float = 0.25

    private static let systemWide: AXUIElement = {
        let element = AXUIElementCreateSystemWide()
        // Setting the timeout on the system-wide object makes it the process
        // default for AX objects that don't override it.
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }()

    // MARK: - Permission

    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Prompts the user (once) to grant Accessibility permission. Returns the
    /// current trust state.
    @discardableResult
    static func requestPermission() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    // MARK: - Finding windows

    /// The AX window element under a Quartz-coordinate point, ignoring our own
    /// overlay windows (which are click-through and so never returned anyway).
    static func window(atQuartzPoint point: CGPoint) -> AXUIElement? {
        var element: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide,
                                                   Float(point.x),
                                                   Float(point.y),
                                                   &element)
        guard err == .success, let element else { return nil }
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        guard let window = enclosingWindow(of: element) else { return nil }
        AXUIElementSetMessagingTimeout(window, messagingTimeout)
        return window
    }

    /// The focused window of the frontmost application.
    static func focusedWindow() -> AXUIElement? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value)
        guard err == .success, let value else { return nil }
        // CFTypeRef bridged from an AXUIElement.
        let window = (value as! AXUIElement)
        AXUIElementSetMessagingTimeout(window, messagingTimeout)
        return window
    }

    /// Walks up from an arbitrary element to its enclosing window element.
    private static func enclosingWindow(of element: AXUIElement) -> AXUIElement? {
        // Fast path: the element exposes its window directly.
        var windowRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &windowRef) == .success,
           let windowRef {
            return (windowRef as! AXUIElement)
        }

        // Otherwise climb the parent chain until we hit an AXWindow.
        var current: AXUIElement? = element
        var guardCount = 0
        while let el = current, guardCount < 25 {
            if role(of: el) == (kAXWindowRole as String) {
                return el
            }
            var parentRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parentRef) == .success,
               let parentRef {
                current = (parentRef as! AXUIElement)
            } else {
                current = nil
            }
            guardCount += 1
        }
        return nil
    }

    private static func role(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success,
              let value else { return nil }
        return value as? String
    }

    // MARK: - Frame get/set (Quartz coordinates)

    static func frame(of window: AXUIElement) -> CGRect? {
        guard let position = position(of: window), let size = size(of: window) else { return nil }
        return CGRect(origin: position, size: size)
    }

    static func position(of window: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &value) == .success,
              let value else { return nil }
        var point = CGPoint.zero
        AXValueGetValue(value as! AXValue, .cgPoint, &point)
        return point
    }

    static func size(of window: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &value) == .success,
              let value else { return nil }
        var size = CGSize.zero
        AXValueGetValue(value as! AXValue, .cgSize, &size)
        return size
    }

    /// Moves and resizes a window to the given Quartz-coordinate rect. Position
    /// is applied first and last to work around windows that clamp their size
    /// against their current position.
    static func setFrame(_ rect: CGRect, of window: AXUIElement) {
        setPosition(rect.origin, of: window)
        setSize(rect.size, of: window)
        setPosition(rect.origin, of: window)
    }

    static func setPosition(_ point: CGPoint, of window: AXUIElement) {
        var p = point
        guard let value = AXValueCreate(.cgPoint, &p) else { return }
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    }

    static func setSize(_ size: CGSize, of window: AXUIElement) {
        var s = size
        guard let value = AXValueCreate(.cgSize, &s) else { return }
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
    }

    // MARK: - Coalesced async frame updates

    // Applying frames is a synchronous IPC to the target app; doing it on the
    // event-tap (main) thread stalls input when a heavy app (Photos, Maps) is
    // slow to redraw. These helpers run the AX calls on a dedicated serial
    // queue and coalesce rapid updates to the latest value, so a busy app never
    // accumulates a backlog of resizes and the mouse stays responsive.

    private static let frameQueue = DispatchQueue(label: "es.codingvibe.macGrid.axframe",
                                                  qos: .userInteractive)
    private static let frameLock = NSLock()
    private static var pendingFrame: (window: AXUIElement, rect: CGRect, robust: Bool)?
    private static var frameScheduled = false

    /// Apply a frame off the main thread, coalescing to the latest value.
    /// `robust` re-applies position after size for windows that clamp.
    static func setFrameCoalesced(_ rect: CGRect, of window: AXUIElement, robust: Bool = false) {
        frameLock.lock()
        pendingFrame = (window, rect, robust)
        let schedule = !frameScheduled
        if schedule { frameScheduled = true }
        frameLock.unlock()
        guard schedule else { return }
        frameQueue.async { drainFrames() }
    }

    private static func drainFrames() {
        while true {
            frameLock.lock()
            guard let job = pendingFrame else {
                frameScheduled = false
                frameLock.unlock()
                return
            }
            pendingFrame = nil
            frameLock.unlock()

            if job.robust {
                setFrame(job.rect, of: job.window)
            } else {
                setPosition(job.rect.origin, of: job.window)
                setSize(job.rect.size, of: job.window)
            }
        }
    }
}
