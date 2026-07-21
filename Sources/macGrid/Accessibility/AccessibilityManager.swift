import AppKit
import ApplicationServices

/// Thin wrapper over the Accessibility (AX) API for locating and resizing
/// windows belonging to other applications. All rects use **Quartz**
/// coordinates (top-left origin), which is what AX expects.
enum AccessibilityManager {

    private static let systemWide = AXUIElementCreateSystemWide()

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
        return enclosingWindow(of: element)
    }

    /// The focused window of the frontmost application.
    static func focusedWindow() -> AXUIElement? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &value)
        guard err == .success, let value else { return nil }
        // CFTypeRef bridged from an AXUIElement.
        return (value as! AXUIElement)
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
}
