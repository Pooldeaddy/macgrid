import AppKit
import Carbon.HIToolbox

/// Registers a single global keyboard hotkey via the Carbon Hot Key API
/// (`RegisterEventHotKey`), which works system-wide without Accessibility.
final class HotkeyManager {

    var onPressed: (() -> Void)?

    /// Posted when a combination can't be registered because the system or
    /// another app already owns it. The settings window listens to warn the user
    /// instead of leaving a shortcut that silently does nothing.
    static let registrationFailed = Notification.Name("macGrid.hotkeyRegistrationFailed")

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let signature: OSType = 0x4D474244 // 'MGBD'
    private let hotKeyID: UInt32 = 1

    // Shared instance so the C event handler can route back into Swift.
    fileprivate static weak var active: HotkeyManager?

    /// Registers the global hotkey. Returns false if the combination is taken,
    /// in which case no shortcut is active.
    @discardableResult
    func register(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        unregister()
        HotkeyManager.active = self

        installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: signature, id: self.hotKeyID)
        let carbonMods = HotkeyManager.carbonModifiers(from: modifiers)
        let status = RegisterEventHotKey(UInt32(keyCode),
                                         carbonMods,
                                         hotKeyID,
                                         GetApplicationEventTarget(),
                                         0,
                                         &hotKeyRef)
        guard status == noErr else {
            // eventHotKeyExistsErr (-9878) is the usual one: somebody else owns it.
            NSLog("macGrid: RegisterEventHotKey failed with status \(status)")
            hotKeyRef = nil
            NotificationCenter.default.post(name: HotkeyManager.registrationFailed, object: self)
            return false
        }
        return true
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),
                            hotkeyEventHandler,
                            1,
                            &spec,
                            nil,
                            &handlerRef)
    }

    fileprivate func fire() {
        onPressed?()
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }
}

/// C event handler installed with Carbon; dispatches to the active manager.
private func hotkeyEventHandler(_ callRef: EventHandlerCallRef?,
                                _ event: EventRef?,
                                _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    var hkID = EventHotKeyID()
    let err = GetEventParameter(event,
                                EventParamName(kEventParamDirectObject),
                                EventParamType(typeEventHotKeyID),
                                nil,
                                MemoryLayout<EventHotKeyID>.size,
                                nil,
                                &hkID)
    if err == noErr {
        DispatchQueue.main.async {
            HotkeyManager.active?.fire()
        }
    }
    return noErr
}
