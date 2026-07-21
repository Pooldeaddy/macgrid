import AppKit

/// Owns one overlay window per screen and exposes a small API for the session
/// controller to show/hide the grid and update the selection.
final class OverlayController {

    private var windows: [GridOverlayWindow] = []

    init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
    }

    @objc private func screensChanged() {
        let wasVisible = !windows.isEmpty && windows.contains { $0.isVisible }
        rebuild()
        if wasVisible { show() }
    }

    private func rebuild() {
        for w in windows { w.orderOut(nil) }
        windows = NSScreen.screens.map { screen in
            let w = GridOverlayWindow(screen: screen)
            w.overlayView.geometry = GridGeometry.make(for: screen)
            return w
        }
    }

    /// Show the grid on every screen.
    func show() {
        if windows.isEmpty { rebuild() }
        for w in windows {
            w.overlayView.geometry = GridGeometry.make(for: w.assignedScreen)
            w.overlayView.selection = nil
            w.orderFrontRegardless()
        }
    }

    /// Hide the grid everywhere.
    func hide() {
        for w in windows {
            w.overlayView.selection = nil
            w.orderOut(nil)
        }
    }

    /// Refresh geometry after a settings change while visible.
    func refresh() {
        for w in windows {
            w.overlayView.geometry = GridGeometry.make(for: w.assignedScreen)
        }
    }

    /// The overlay window (and its geometry) for a given screen.
    func window(for screen: NSScreen) -> GridOverlayWindow? {
        windows.first { $0.assignedScreen === screen }
            ?? windows.first { $0.assignedScreen.frame == screen.frame }
    }

    /// Update the highlighted selection on a specific screen, clearing it on
    /// all others.
    func setSelection(_ selection: (from: Cell, to: Cell)?, onScreen screen: NSScreen?) {
        for w in windows {
            if let screen, w.assignedScreen === screen || w.assignedScreen.frame == screen.frame {
                w.overlayView.selection = selection
            } else {
                w.overlayView.selection = nil
            }
        }
    }
}
