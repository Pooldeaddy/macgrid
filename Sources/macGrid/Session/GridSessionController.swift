import AppKit
import ApplicationServices

/// The brain of macGrid. Ties together the overlay, the Accessibility layer and
/// the input layer to implement both interaction modes:
///
/// - **Mouse gesture** (WindowGrid style): hold the trigger button (+modifiers)
///   and paint a rectangle over the window under the cursor.
/// - **Keyboard**: press the hotkey to summon the grid for the focused window,
///   then paint with the left mouse button. Escape cancels.
final class GridSessionController: NSObject, MouseTapDelegate {

    private let overlay = OverlayController()
    private lazy var mouseTap = MouseTapController(delegate: self)
    private let hotkey = HotkeyManager()

    private enum Mode {
        case idle
        case mousePainting
        case keyboardArmed
        case keyboardPainting
    }

    private var mode: Mode = .idle
    private var target: AXUIElement?
    private var paintingScreen: NSScreen?
    private var paintingGeo: GridGeometry?
    private var startCell: Cell?
    private var currentCell: Cell?

    // MARK: - Lifecycle

    func start() {
        hotkey.onPressed = { [weak self] in self?.toggleKeyboardSession() }
        _ = mouseTap.start()
        reloadConfiguration()
    }

    /// Restarts the tap and re-registers the hotkey after a settings change.
    func reloadConfiguration() {
        let s = Settings.shared
        hotkey.unregister()
        if s.enabled && s.hotkeyEnabled {
            hotkey.register(keyCode: s.hotkeyKeyCode, modifiers: s.hotkeyModifiers)
        }
        overlay.refresh()
    }

    /// Whether the event tap is currently installed.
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
            mode = .keyboardArmed
            overlay.show()
        case .mousePainting:
            break // ignore during an active mouse gesture
        }
    }

    // MARK: - MouseTapDelegate (trigger button = mouse gesture mode)

    func triggerDown(atQuartz point: CGPoint) -> Bool {
        guard mode == .idle else { return false }
        guard let window = AccessibilityManager.window(atQuartzPoint: point), !isOwnWindow(window) else {
            return false // let the click behave normally when there's no target
        }
        guard let ctx = resolve(point) else { return false }

        target = window
        paintingScreen = ctx.screen
        paintingGeo = ctx.geo
        startCell = ctx.cell
        currentCell = ctx.cell
        mode = .mousePainting
        overlay.show()
        overlay.setSelection((from: ctx.cell, to: ctx.cell), onScreen: ctx.screen)
        return true
    }

    func triggerDragged(toQuartz point: CGPoint) -> Bool {
        guard mode == .mousePainting else { return false }
        updatePainting(to: point)
        return true
    }

    func triggerUp(atQuartz point: CGPoint) -> Bool {
        guard mode == .mousePainting else { return false }
        updatePainting(to: point)
        commitAndFinish()
        return true
    }

    // MARK: - MouseTapDelegate (left button = keyboard mode painting)

    func leftDown(atQuartz point: CGPoint) -> Bool {
        guard mode == .keyboardArmed else { return false }
        guard let ctx = resolve(point) else { return false }
        paintingScreen = ctx.screen
        paintingGeo = ctx.geo
        startCell = ctx.cell
        currentCell = ctx.cell
        mode = .keyboardPainting
        overlay.setSelection((from: ctx.cell, to: ctx.cell), onScreen: ctx.screen)
        return true
    }

    func leftDragged(toQuartz point: CGPoint) -> Bool {
        guard mode == .keyboardPainting else { return false }
        updatePainting(to: point)
        return true
    }

    func leftUp(atQuartz point: CGPoint) -> Bool {
        guard mode == .keyboardPainting else { return false }
        updatePainting(to: point)
        commitAndFinish()
        return true
    }

    func escapePressed() -> Bool {
        guard mode != .idle else { return false }
        cancelSession()
        return true
    }

    // MARK: - Painting helpers

    /// Update the current cell, always relative to the screen where painting
    /// began, so a drag that strays off-screen simply clamps to the edge.
    private func updatePainting(to point: CGPoint) {
        guard let geo = paintingGeo, let screen = paintingScreen, let start = startCell else { return }
        let cocoaGlobal = CoordinateSpace.cocoa(fromQuartz: point)
        let local = CGPoint(x: cocoaGlobal.x - screen.frame.minX,
                            y: cocoaGlobal.y - screen.frame.minY)
        let cell = geo.cell(atLocalPoint: local)
        currentCell = cell
        overlay.setSelection((from: start, to: cell), onScreen: screen)
    }

    private func commitAndFinish() {
        defer { finish() }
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
        let quartzRect = CoordinateSpace.quartz(fromCocoa: cocoaRect)
        AccessibilityManager.setFrame(quartzRect, of: target)
    }

    private func cancelSession() {
        finish()
    }

    private func finish() {
        overlay.hide()
        mode = .idle
        target = nil
        paintingScreen = nil
        paintingGeo = nil
        startCell = nil
        currentCell = nil
    }

    // MARK: - Utilities

    /// Resolves a Quartz point into the screen, its grid geometry and the cell
    /// it lands in.
    private func resolve(_ quartzPoint: CGPoint) -> (screen: NSScreen, geo: GridGeometry, cell: Cell)? {
        guard let screen = CoordinateSpace.screen(forQuartzPoint: quartzPoint) else { return nil }
        // Ensure the overlay for this screen has fresh geometry.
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
