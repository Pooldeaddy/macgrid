import AppKit

/// A button that, when clicked, captures the next key combination and reports
/// it back. Used to record the global hotkey.
///
/// While recording it swallows every key event so nothing leaks into the app,
/// shows the modifiers as they are held, and accepts any key. A plain key with
/// no ⌃/⌥/⌘ is rejected (it would fire while typing anywhere); function keys
/// are allowed on their own. ⎋ cancels, ⌫ clears back to the current value.
final class KeyRecorderButton: NSButton {

    /// Called with the recorded combination. Not called if recording is cancelled.
    var onRecord: ((UInt16, NSEvent.ModifierFlags) -> Void)?
    /// Called when a combination is rejected, with a reason to show the user.
    var onRejected: ((String) -> Void)?

    private var monitor: Any?
    private var recording = false
    private var liveModifiers: NSEvent.ModifierFlags = []
    private var focusObserver: NSObjectProtocol?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setButtonType(.momentaryPushIn)
        bezelStyle = .rounded
        target = self
        action = #selector(beginRecording)
        refreshTitle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
    }

    func refreshTitle() {
        if recording {
            // Show the modifiers being held, so it's clear the app is listening.
            let glyphs = KeyCodeNames.modifierGlyphs(liveModifiers)
            title = glyphs.isEmpty ? L("hotkey.recording") : glyphs + "…"
        } else {
            let s = Settings.shared
            title = KeyCodeNames.describe(keyCode: s.hotkeyKeyCode, modifiers: s.hotkeyModifiers)
        }
    }

    @objc private func beginRecording() {
        guard !recording else { stopRecording(); refreshTitle(); return }
        recording = true
        liveModifiers = []
        refreshTitle()
        highlight(true)

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }

            if event.type == .flagsChanged {
                self.liveModifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                    .intersection([.command, .option, .control, .shift])
                self.refreshTitle()
                return nil // swallow: don't let modifiers reach the window
            }

            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])

            switch event.keyCode {
            case 53 where mods.isEmpty:                 // ⎋ cancels
                self.stopRecording()
                self.refreshTitle()
                return nil
            case 51 where mods.isEmpty:                 // ⌫ keeps the current value
                self.stopRecording()
                self.refreshTitle()
                return nil
            default:
                break
            }

            // A bare key would fire while typing anywhere; require a real
            // modifier. ⇧ alone doesn't count. Function keys are fine alone.
            let hasRealModifier = !mods.intersection([.command, .option, .control]).isEmpty
            guard hasRealModifier || KeyCodeNames.isFunctionKey(event.keyCode) else {
                self.stopRecording()
                self.refreshTitle()
                self.onRejected?(L("hotkey.needsModifier"))
                return nil
            }

            self.stopRecording()
            self.onRecord?(event.keyCode, mods)
            self.refreshTitle()
            return nil
        }

        // Stop listening if the window loses focus, so we never stay stuck
        // swallowing keystrokes.
        focusObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.recording else { return }
            self.stopRecording()
            self.refreshTitle()
        }
    }

    private func stopRecording() {
        recording = false
        liveModifiers = []
        highlight(false)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
        focusObserver = nil
    }
}
