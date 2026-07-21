import AppKit
import ApplicationServices

/// The brain of macGrid. Ties together the overlay, the Accessibility layer and
/// the input layer to implement the interaction modes:
///
/// - **Mouse gestures**: hold **left + ⌥ Option**, or press **left + right**
///   together, then drag over the window under the cursor. The window resizes
///   live as you drag; releasing any button commits.
/// - **Keyboard**: press the hotkey to summon the grid for the focused window,
///   then paint with the left mouse button.
///
/// Escape cancels and restores the window to its original frame.
final class GridSessionController: NSObject, MouseTapDelegate {

    private let overlay = OverlayController()
    private lazy var mouseTap = MouseTapController(delegate: self)
    private let hotkey = HotkeyManager()

    private enum Mode {
        case idle
        case mousePainting
        case keyboardArmed
        case keyboardPainting

        var isPainting: Bool { self == .mousePainting || self == .keyboardPainting }
    }

    private var mode: Mode = .idle
    private var target: AXUIElement?
    private var originalFrame: CGRect?
    private var paintingScreen: NSScreen?
    private var paintingGeo: GridGeometry?
    private var startCell: Cell?
    private var currentCell: Cell?

    // Live mouse-button state, used to detect the left+right chord.
    private var leftDown = false
    private var rightDown = false
    /// After committing a chord, swallow events from any button still held down
    /// until every button is released, so the underlying app never acts on them.
    private var draining = false

    // MARK: - Lifecycle

    func start() {
        hotkey.onPressed = { [weak self] in self?.toggleKeyboardSession() }
        _ = mouseTap.start()
        reloadConfiguration()
    }

    /// Restarts the hotkey registration after a settings change.
    func reloadConfiguration() {
        let s = Settings.shared
        hotkey.unregister()
        if s.enabled && s.hotkeyEnabled {
            hotkey.register(keyCode: s.hotkeyKeyCode, modifiers: s.hotkeyModifiers)
        }
        overlay.refresh()
    }

    func restartTapIfNeeded() {
        mouseTap.stop()
        _ = mouseTap.start()
    }

    // MARK: - Keyboard mode

    private func toggleKeyboardSession() {
        guard Settings.shared.enabled else { return }
        switch mode {
        case .keyboardArmed, .keyboardPainting:
            cancelSession()
        case .idle:
            guard let window = AccessibilityManager.focusedWindow(), !isOwnWindow(window) else {
                NSSound.beep()
                return
            }
            target = window
            originalFrame = AccessibilityManager.frame(of: window)
            mode = .keyboardArmed
            overlay.show()
        case .mousePainting:
            break
        }
    }

    // MARK: - MouseTapDelegate

    func mouseDown(_ button: TapMouseButton, atQuartz point: CGPoint, modifiers: NSEvent.ModifierFlags) -> Bool {
        switch button {
        case .left: leftDown = true
        case .right: rightDown = true
        case .other: break
        }

        // While draining a leftover button, swallow any further presses.
        if draining { return true }

        // Keyboard-armed: the left button begins painting the focused window.
        if mode == .keyboardArmed, button == .left {
            return beginPaint(at: point, mode: .keyboardPainting)
        }

        let s = Settings.shared
        guard mode == .idle, s.enabled, s.mouseTriggerEnabled else {
            // While painting, swallow any extra button presses.
            return mode.isPainting
        }

        // Gesture A: left + ⌥ Option.
        if button == .left, s.triggerLeftOption, modifiers.contains(.option) {
            return beginPaint(at: point, mode: .mousePainting)
        }
        // Gesture B: left + right chord (whichever completes the pair).
        if s.triggerLeftRight, leftDown, rightDown {
            // If the left button was pressed first, it already reached the app;
            // close that press cleanly so the app doesn't drag its own window.
            if button == .right {
                mouseTap.cancelPendingLeftPress(at: point)
            }
            return beginPaint(at: point, mode: .mousePainting)
        }
        return false
    }

    func mouseDragged(atQuartz point: CGPoint) -> Bool {
        if draining { return true }
        guard mode.isPainting else { return false }
        updatePainting(to: point)
        return true
    }

    func mouseUp(_ button: TapMouseButton, atQuartz point: CGPoint) -> Bool {
        let wasPainting = mode.isPainting
        switch button {
        case .left: leftDown = false
        case .right: rightDown = false
        case .other: break
        }

        // Finishing draining once the last held button is released.
        if draining {
            if !leftDown && !rightDown { draining = false }
            return true
        }
        guard wasPainting else { return false }

        // Releasing *any* held button commits the current selection.
        updatePainting(to: point)
        applyLiveFrame()
        finish()
        // A chord may leave one button still held; swallow it until released.
        if leftDown || rightDown { draining = true }
        return true
    }

    func escapePressed() -> Bool {
        guard mode != .idle else { return false }
        // Restore the window to where it started.
        if let target, let originalFrame {
            AccessibilityManager.setFrame(originalFrame, of: target)
        }
        finish()
        // If a mouse button is still held (e.g. cancelling a chord), swallow it.
        if leftDown || rightDown { draining = true }
        return true
    }

    // MARK: - Painting

    private func beginPaint(at point: CGPoint, mode newMode: Mode) -> Bool {
        let window: AXUIElement?
        if newMode == .keyboardPainting {
            window = target // captured when the session was armed
        } else {
            window = AccessibilityManager.window(atQuartzPoint: point)
        }
        guard let window, !isOwnWindow(window), let ctx = resolve(point) else {
            return false // no target: let the click behave normally
        }

        target = window
        if originalFrame == nil { originalFrame = AccessibilityManager.frame(of: window) }
        paintingScreen = ctx.screen
        paintingGeo = ctx.geo
        startCell = ctx.cell
        currentCell = ctx.cell
        mode = newMode
        overlay.show()
        overlay.setSelection((from: ctx.cell, to: ctx.cell), onScreen: ctx.screen)
        return true
    }

    /// Update the current cell (relative to the screen where painting began),
    /// refresh the highlight and resize the window live.
    private func updatePainting(to point: CGPoint) {
        guard let geo = paintingGeo, let screen = paintingScreen, let start = startCell else { return }
        let cocoaGlobal = CoordinateSpace.cocoa(fromQuartz: point)
        let local = CGPoint(x: cocoaGlobal.x - screen.frame.minX,
                            y: cocoaGlobal.y - screen.frame.minY)
        let cell = geo.cell(atLocalPoint: local)
        guard cell != currentCell else { return }
        currentCell = cell
        overlay.setSelection((from: start, to: cell), onScreen: screen)
        applyLiveFrame()
    }

    /// Resize the target window to the current selection (Quartz coordinates).
    private func applyLiveFrame() {
        guard let target,
              let geo = paintingGeo,
              let screen = paintingScreen,
              let start = startCell,
              let end = currentCell else { return }
        let localRect = geo.selectionFrame(from: start, to: end)
        let cocoaRect = CGRect(x: localRect.minX + screen.frame.minX,
                               y: localRect.minY + screen.frame.minY,
                               width: localRect.width,
                               height: localRect.height)
        AccessibilityManager.setFrame(CoordinateSpace.quartz(fromCocoa: cocoaRect), of: target)
    }

    private func cancelSession() {
        if let target, let originalFrame {
            AccessibilityManager.setFrame(originalFrame, of: target)
        }
        finish()
    }

    private func finish() {
        overlay.hide()
        mode = .idle
        target = nil
        originalFrame = nil
        paintingScreen = nil
        paintingGeo = nil
        startCell = nil
        currentCell = nil
    }

    // MARK: - Utilities

    private func resolve(_ quartzPoint: CGPoint) -> (screen: NSScreen, geo: GridGeometry, cell: Cell)? {
        guard let screen = CoordinateSpace.screen(forQuartzPoint: quartzPoint) else { return nil }
        overlay.refresh()
        let geo = overlay.window(for: screen)?.overlayView.geometry
            ?? GridGeometry.make(for: screen)
        let cocoaGlobal = CoordinateSpace.cocoa(fromQuartz: quartzPoint)
        let local = CGPoint(x: cocoaGlobal.x - screen.frame.minX,
                            y: cocoaGlobal.y - screen.frame.minY)
        return (screen, geo, geo.cell(atLocalPoint: local))
    }

    private func isOwnWindow(_ window: AXUIElement) -> Bool {
        var pid: pid_t = 0
        AXUIElementGetPid(window, &pid)
        return pid == getpid()
    }
}
