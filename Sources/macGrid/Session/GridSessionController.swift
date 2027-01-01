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
    private let snapPreview = SnapPreviewController()
    private lazy var mouseTap = MouseTapController(delegate: self)
    private let hotkey = HotkeyManager()

    private enum Mode {
        case idle
        case mousePainting
        case keyboardArmed
        case keyboardPainting

        var isPainting: Bool { self == .mousePainting || self == .keyboardPainting }
    }

    /// Entering a session puts us in the system-wide keyboard path (just to catch
    /// ⎋); leaving it takes us straight back out. Idle means macGrid sees no
    /// keystrokes at all.
    private var mode: Mode = .idle {
        didSet {
            guard mode != oldValue else { return }
            if mode == .idle { mouseTap.endKeyCapture() } else { mouseTap.beginKeyCapture() }
        }
    }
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

    // Edge-snap drag tracking (title-bar drag towards a screen edge/corner).
    private var dragWindow: AXUIElement?
    private var dragWindowFrame: CGRect?
    private var dragStartPoint: CGPoint?
    private var dragArmed = false
    private var isDraggingWindow = false
    private var windowMoveConfirmed = false
    private var lastMoveCheck: CFTimeInterval = 0
    private var snapZone: SnapZone = .none
    private var snapScreen: NSScreen?
    private let titleBarBand: CGFloat = 40

    // MARK: - Lifecycle

    /// False when the tap could not be created yet, or was ejected and is still
    /// cooling down. Safe to call again later.
    @discardableResult
    func start() -> Bool {
        hotkey.onPressed = { [weak self] in self?.toggleKeyboardSession() }
        guard mouseTap.start() else { return false }
        reloadConfiguration()
        return true
    }

    var isRunning: Bool { mouseTap.isRunning }

    /// Restarts the hotkey registration after a settings change.
    func reloadConfiguration() {
        let s = Settings.shared
        hotkey.unregister()
        if s.enabled && s.hotkeyEnabled {
            hotkey.register(keyCode: s.hotkeyKeyCode, modifiers: s.hotkeyModifiers)
        }
        overlay.refresh()
    }

    /// Tears the engine down (used when Accessibility permission is revoked at
    /// runtime, so we stop intercepting input entirely).
    func stop() {
        hotkey.unregister()
        mouseTap.stop()
        overlay.refresh()
    }

    /// Pushes the Accessibility trust state down to the tap. Losing it must eject
    /// us from the input path immediately — waiting for the next event would mean
    /// doing Accessibility work that now only times out, while every click and
    /// keystroke in the system waits behind us.
    func setTrusted(_ trusted: Bool) {
        mouseTap.setTrusted(trusted)
    }

    // MARK: - Keyboard mode

    private func toggleKeyboardSession() {
        // Without the tap there is no way to paint nor to catch ⎋.
        guard Settings.shared.enabled, mouseTap.isRunning else { return }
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

        // Right-click while a grid session is active re-anchors the selection
        // start to the current mouse position.
        if mode.isPainting, button == .right {
            reAnchor(at: point)
            return true
        }

        // Keyboard-armed: the left button begins painting the focused window.
        if mode == .keyboardArmed, button == .left {
            return beginPaint(at: point, mode: .keyboardPainting)
        }

        // While painting, swallow any other extra button presses.
        if mode.isPainting { return true }

        let s = Settings.shared
        guard mode == .idle, s.enabled else { return false }

        // Grid gestures (only when mouse gestures are enabled).
        if s.mouseTriggerEnabled {
            // Gesture A: left + ⌥ Option.
            if button == .left, s.triggerLeftOption, modifiers.contains(.option) {
                return beginPaint(at: point, mode: .mousePainting)
            }
            // Gesture B: hold left, tap right → activate the grid. The right
            // button does NOT need to stay held; the left button drives the
            // resize and committing happens when the left button is released.
            if s.triggerLeftRight, button == .right, leftDown {
                // Left was pressed first and already reached the app; close that
                // press cleanly so the app doesn't drag its own window.
                mouseTap.cancelPendingLeftPress(at: point)
                return beginPaint(at: point, mode: .mousePainting)
            }
        }

        // Edge snap works independently of the grid gestures.
        if button == .left, s.edgeSnapEnabled {
            beginDragTracking(at: point)
        }
        return false
    }

    func mouseDragged(atQuartz point: CGPoint) -> Bool {
        if draining { return true }
        guard mode.isPainting else {
            updateDragTracking(at: point)
            return false
        }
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
        if !wasPainting {
            if button == .left { finishDragTracking(at: point) }
            return false
        }

        // Only the left button commits; the right button is a momentary trigger
        // (and re-anchor), so releasing it just gets swallowed.
        guard button == .left else { return true }

        updatePainting(to: point)
        applyFinalFrame()
        finish()
        // If the right button is still held, swallow it until released.
        if leftDown || rightDown { draining = true }
        return true
    }

    func escapePressed() -> Bool {
        guard mode != .idle else { return false }
        cancelSession()
        // If a mouse button is still held (e.g. cancelling a chord), swallow it.
        if leftDown || rightDown { draining = true }
        return true
    }

    /// Forget the buttons we believed were held and drop any session, so a lost
    /// release can't leave the grid stuck on screen or a phantom button pressed.
    func tapInterrupted() {
        leftDown = false
        rightDown = false
        draining = false
        resetDrag()
        if mode.isPainting || (mode != .idle && !mouseTap.isRunning) { cancelSession() }
    }

    // MARK: - Painting

    private func beginPaint(at point: CGPoint, mode newMode: Mode) -> Bool {
        resetDrag() // a grid gesture cancels any pending edge-snap drag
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

    /// Move the selection's start corner to the current mouse position, so the
    /// resize now grows from here (triggered by a right-click while painting).
    private func reAnchor(at point: CGPoint) {
        guard let geo = paintingGeo, let screen = paintingScreen else { return }
        let cocoaGlobal = CoordinateSpace.cocoa(fromQuartz: point)
        let local = CGPoint(x: cocoaGlobal.x - screen.frame.minX,
                            y: cocoaGlobal.y - screen.frame.minY)
        let cell = geo.cell(atLocalPoint: local)
        startCell = cell
        currentCell = cell
        overlay.setSelection((from: cell, to: cell), onScreen: screen)
        if Settings.shared.liveResize { applyLiveFrame() }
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
        if Settings.shared.liveResize { applyLiveFrame() }
    }

    /// The current selection as a Quartz-coordinate rect.
    private func currentQuartzRect() -> CGRect? {
        guard let geo = paintingGeo,
              let screen = paintingScreen,
              let start = startCell,
              let end = currentCell else { return nil }
        let localRect = geo.selectionFrame(from: start, to: end)
        let cocoaRect = CGRect(x: localRect.minX + screen.frame.minX,
                               y: localRect.minY + screen.frame.minY,
                               width: localRect.width,
                               height: localRect.height)
        return CoordinateSpace.quartz(fromCocoa: cocoaRect)
    }

    /// Live update while dragging — coalesced and off the event-tap thread so a
    /// graphics-heavy app (Photos, Maps) can't stall the gesture.
    private func applyLiveFrame() {
        guard let target, let rect = currentQuartzRect() else { return }
        AccessibilityManager.setFrameCoalesced(rect, of: target)
    }

    /// Definitive placement when the gesture ends.
    private func applyFinalFrame() {
        guard let target, let rect = currentQuartzRect() else { return }
        AccessibilityManager.setFrameCoalesced(rect, of: target, robust: true)
    }

    /// Puts the window back where it started and closes the session. It goes
    /// through the same queue as the live updates: done directly, a live frame
    /// still in flight would land afterwards and undo the restore.
    private func cancelSession() {
        if let target, let originalFrame {
            AccessibilityManager.setFrameCoalesced(originalFrame, of: target, robust: true)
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

    // MARK: - Edge snap (drag a title bar towards an edge/corner)

    /// Arm snapping only when a left press lands on the window's title-bar band,
    /// so ordinary content drags (e.g. selecting text) never trigger it.
    private func beginDragTracking(at point: CGPoint) {
        resetDrag()
        guard Settings.shared.enabled,
              let window = AccessibilityManager.window(atQuartzPoint: point),
              !isOwnWindow(window),
              let frame = AccessibilityManager.frame(of: window) else { return }
        let inTitleBar = point.y >= frame.minY && point.y <= frame.minY + titleBarBand
            && point.x >= frame.minX && point.x <= frame.maxX
        guard inTitleBar else { return }
        dragWindow = window
        dragWindowFrame = frame
        dragStartPoint = point
        dragArmed = true
        isDraggingWindow = false
        snapZone = .none
        snapScreen = nil
    }

    /// Track the drag and preview the target zone. This runs on every mouse-moved
    /// event, so it only asks Accessibility (throttled) near an edge, and only
    /// until the window is known to be moving.
    private func updateDragTracking(at point: CGPoint) {
        guard dragArmed, let start = dragStartPoint else { return }
        if !isDraggingWindow {
            guard hypot(point.x - start.x, point.y - start.y) > 8 else { return }
            isDraggingWindow = true
        }
        let s = Settings.shared
        guard let screen = CoordinateSpace.screen(forQuartzPoint: point) else {
            snapZone = .none; snapScreen = nil; snapPreview.hide(); return
        }
        let zone = SnapZone.detect(atQuartz: point, screen: screen,
                                   threshold: s.edgeSnapThreshold, corners: s.edgeSnapCorners,
                                   centerEdge: s.centerEdge)
        guard zone != snapZone || snapScreen?.frame != screen.frame else { return }
        if zone != .none, !isWindowMoving() { return } // asked again on the next event
        snapZone = zone
        snapScreen = screen
        if zone == .none {
            snapPreview.hide()
        } else {
            snapPreview.show(cocoaRect: zone.cocoaFrame(for: screen, windowSize: dragWindowFrame?.size))
        }
    }

    /// Whether the drag is really moving the window. The title-bar band also holds
    /// browser tabs, toolbars and the top resize edge, and dragging those towards
    /// a screen edge must not snap the whole window.
    private func isWindowMoving() -> Bool {
        if windowMoveConfirmed { return true }
        let now = CACurrentMediaTime()
        guard now - lastMoveCheck >= 0.1, let window = dragWindow, let before = dragWindowFrame else { return false }
        lastMoveCheck = now
        guard let after = AccessibilityManager.frame(of: window) else { return false }
        windowMoveConfirmed = Self.isMove(from: before, to: after)
        return windowMoveConfirmed
    }

    /// Tells a move from a resize. The size alone isn't enough: macOS gives a
    /// tiled window its old size back when it is dragged away. A resize from the
    /// top band always keeps the bottom edge and one of the sides in place.
    static func isMove(from a: CGRect, to b: CGRect) -> Bool {
        func same(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y) < 1 }
        if same(a.minX, b.minX) && same(a.minY, b.minY) { return false }
        let sameSize = same(a.width, b.width) && same(a.height, b.height)
        let resized = !sameSize && same(a.maxY, b.maxY) && (same(a.minX, b.minX) || same(a.maxX, b.maxX))
        return !resized
    }

    private func finishDragTracking(at point: CGPoint) {
        defer { resetDrag() }
        lastMoveCheck = 0
        updateDragTracking(at: point) // a quick flick may end before any check
        guard dragArmed, isDraggingWindow, snapZone != .none,
              let window = dragWindow, let screen = snapScreen else { return }
        let quartzRect = CoordinateSpace.quartz(
            fromCocoa: snapZone.cocoaFrame(for: screen, windowSize: dragWindowFrame?.size))
        // Apply just after the app finishes dropping the window, so we win.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            AccessibilityManager.setFrameCoalesced(quartzRect, of: window, robust: true)
        }
    }

    private func resetDrag() {
        snapPreview.hide()
        dragWindow = nil
        dragWindowFrame = nil
        dragStartPoint = nil
        dragArmed = false
        isDraggingWindow = false
        windowMoveConfirmed = false
        lastMoveCheck = 0
        snapZone = .none
        snapScreen = nil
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
