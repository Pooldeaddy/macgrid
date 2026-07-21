import AppKit

/// A borderless, transparent, click-through window that covers exactly one
/// screen and hosts a `GridOverlayView`.
final class GridOverlayWindow: NSWindow {

    let overlayView: GridOverlayView
    /// The screen this overlay was built for (more reliable than `NSWindow.screen`,
    /// which can be nil before the window is shown).
    let assignedScreen: NSScreen

    init(screen: NSScreen) {
        assignedScreen = screen
        overlayView = GridOverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))

        super.init(contentRect: screen.frame,
                   styleMask: [.borderless],
                   backing: .buffered,
                   defer: false)

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true           // all input is driven by the event tap
        level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        contentView = overlayView
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
