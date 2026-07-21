import AppKit

/// Draws the translucent zone preview shown while dragging a window towards an
/// edge. A single reusable window is moved/resized to the target zone.
final class SnapPreviewController {

    private var window: NSWindow?
    private let view = SnapPreviewView(frame: .zero)

    /// Show the preview at a zone frame given in Cocoa (bottom-left) coordinates.
    func show(cocoaRect: CGRect) {
        let w = ensureWindow()
        w.setFrame(cocoaRect, display: true)
        view.needsDisplay = true
        w.orderFrontRegardless()
    }

    func hide() {
        window?.orderOut(nil)
    }

    private func ensureWindow() -> NSWindow {
        if let window { return window }
        let w = NSWindow(contentRect: .zero,
                         styleMask: [.borderless],
                         backing: .buffered,
                         defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.isReleasedWhenClosed = false
        view.autoresizingMask = [.width, .height]
        w.contentView = view
        window = w
        return w
    }
}

private final class SnapPreviewView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 8, dy: 8)
        let path = NSBezierPath(roundedRect: inset, xRadius: 12, yRadius: 12)
        Settings.shared.highlightColor.withAlphaComponent(0.30).setFill()
        path.fill()
        Settings.shared.highlightColor.setStroke()
        path.lineWidth = 3
        path.stroke()
    }
}
