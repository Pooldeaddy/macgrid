import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let session = GridSessionController()
    private var statusItem: StatusItemController!
    private var settingsWindow: SettingsWindowController?
    private var licenseWindow: LicenseWindowController?

    private var permissionTimer: Timer?
    private var tapStarted = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController()
        statusItem.onOpenSettings = { [weak self] in self?.openSettings() }
        statusItem.onToggleEnabled = { [weak self] in self?.session.reloadConfiguration() }
        statusItem.onOpenLicense = { [weak self] in self?.openLicense() }

        LicenseManager.shared.revalidate() // re-check with the server (async, offline-safe)
        switch LicenseManager.shared.status {
        case .expired: notifyTrialExpired()
        case .blocked(let reason): notifyBlocked(reason)
        default: break
        }

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(settingsChanged),
                                               name: Settings.didChange,
                                               object: nil)

        if AccessibilityManager.isTrusted {
            startEngine()
        } else {
            promptForAccessibility()
        }
        startPermissionMonitor()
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

    private func stopEngine() {
        guard tapStarted else { return }
        tapStarted = false
        session.stop()
    }

    /// Watches for Accessibility permission being granted or revoked *while the
    /// app is running*, and starts/stops the engine to match. This is what keeps
    /// a revoked permission from leaving an active event tap stuck in the input
    /// path (which would freeze all input).
    private func startPermissionMonitor() {
        // Fast path: the AX subsystem posts this when trust changes.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(permissionMaybeChanged),
            name: NSNotification.Name("com.apple.accessibility.api"),
            object: nil)
        // Fallback: reconcile periodically in case the notification is missed
        // (it is undocumented and not guaranteed on every macOS version).
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.syncPermissionState()
        }
    }

    @objc private func permissionMaybeChanged() {
        // Trust state is updated slightly after the notification fires; re-check
        // on the next run-loop pass.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.syncPermissionState()
        }
    }

    /// Reconciles engine state with the current permission.
    private func syncPermissionState() {
        let trusted = AccessibilityManager.isTrusted
        if trusted && !tapStarted {
            startEngine()
        } else if !trusted && tapStarted {
            stopEngine()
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

    private func openLicense() {
        if licenseWindow == nil {
            licenseWindow = LicenseWindowController()
        }
        licenseWindow?.showWindow()
    }

    private func notifyBlocked(_ reason: String) {
        let alert = NSAlert()
        alert.messageText = "macGrid: licencia no válida"
        alert.informativeText = reason
        alert.addButton(withTitle: "Introducir licencia…")
        alert.addButton(withTitle: "Más tarde")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { openLicense() }
    }

    private func notifyTrialExpired() {
        let alert = NSAlert()
        alert.messageText = "La prueba de macGrid ha caducado"
        alert.informativeText = "Activa una licencia para seguir usando los gestos de rejilla y el ajuste a bordes."
        alert.addButton(withTitle: "Comprar macGrid…")
        alert.addButton(withTitle: "Introducir licencia…")
        alert.addButton(withTitle: "Más tarde")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(LicenseManager.storeURL)
        case .alertSecondButtonReturn:
            openLicense()
        default:
            break
        }
    }
}
