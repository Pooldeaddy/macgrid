import AppKit

/// A button that, when clicked, captures the next key combination and reports
/// it back. Used to record the global hotkey.
final class KeyRecorderButton: NSButton {

    var onRecord: ((UInt16, NSEvent.ModifierFlags) -> Void)?

    private var monitor: Any?
    private var recording = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setButtonType(.momentaryPushIn)
        bezelStyle = .rounded
        target = self
        action = #selector(beginRecording)
        refreshTitle()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshTitle() {
        let s = Settings.shared
        title = recording ? "Pulsa una combinación…"
                          : KeyCodeNames.describe(keyCode: s.hotkeyKeyCode, modifiers: s.hotkeyModifiers)
    }

    @objc private func beginRecording() {
        guard !recording else { return }
        recording = true
        refreshTitle()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
                self.stopRecording()
                self.onRecord?(event.keyCode, mods)
                self.refreshTitle()
                return nil
            }
            return event
        }
    }

    private func stopRecording() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
