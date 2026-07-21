import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let session = GridSessionController()
    private var statusItem: StatusItemController!
    private var settingsWindow: SettingsWindowController?

    private var permissionTimer: Timer?
    private var tapStarted = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController()
        statusItem.onOpenSettings = { [weak self] in self?.openSettings() }
        statusItem.onToggleEnabled = { [weak self] in self?.session.reloadConfiguration() }

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(settingsChanged),
                                               name: Settings.didChange,
                                               object: nil)

        if AccessibilityManager.isTrusted {
            startEngine()
        } else {
            promptForAccessibility()
            waitForPermission()
        }
    }

    // MARK: - Engine start / permission

    private func startEngine() {
        guard !tapStarted else { return }
        tapStarted = true
        session.start()
    }

    private func promptForAccessibility() {
        AccessibilityManager.requestPermission()
        let alert = NSAlert()
        alert.messageText = "macGrid necesita permiso de Accesibilidad"
        alert.informativeText = """
        Para poder mover y redimensionar las ventanas de otras aplicaciones, \
        concede acceso a macGrid en Ajustes del Sistema › Privacidad y seguridad › Accesibilidad.

        macGrid empezará a funcionar automáticamente en cuanto lo concedas.
        """
        alert.addButton(withTitle: "Abrir Ajustes")
        alert.addButton(withTitle: "Más tarde")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Poll until Accessibility is granted, then start the engine.
    private func waitForPermission() {
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if AccessibilityManager.isTrusted {
                timer.invalidate()
                self.permissionTimer = nil
                self.startEngine()
            }
        }
    }

    // MARK: - Settings

    @objc private func settingsChanged() {
        session.reloadConfiguration()
    }

    private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController()
        }
        settingsWindow?.showWindow()
    }
}
