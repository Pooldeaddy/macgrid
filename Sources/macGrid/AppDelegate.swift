import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private let session = GridSessionController()
    private var statusItem: StatusItemController!
    private var settingsWindow: SettingsWindowController?

    private var permissionTimer: Timer?
    private var updateTimer: Timer?
    /// Version already swapped on disk, waiting for a restart.
    private var installedVersion: String?
    private var updateProgress: UpdateProgressWindowController?
    private var updateInstaller: UpdateInstaller?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController()
        statusItem.onOpenSettings = { [weak self] in self?.openSettings() }
        statusItem.onToggleEnabled = { [weak self] in self?.session.reloadConfiguration() }
        statusItem.onCheckForUpdates = { [weak self] in self?.checkForUpdates(userInitiated: true) }

        // macGrid runs for weeks as a login item, so checking only at launch isn't
        // enough. UpdateManager limits the actual requests to one a day.
        checkForUpdatesInBackground()
        let timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            self?.checkForUpdatesInBackground()
        }
        timer.tolerance = 600
        updateTimer = timer

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(settingsChanged),
                                               name: Settings.didChange,
                                               object: nil)

        if AccessibilityManager.isTrusted {
            session.start()
        } else {
            promptForAccessibility()
        }
        startPermissionMonitor()
    }

    // MARK: - Engine start / permission

    private func promptForAccessibility() {
        AccessibilityManager.requestPermission()
        let alert = NSAlert()
        alert.messageText = L("alert.accessibility.title")
        alert.informativeText = L("alert.accessibility.body")
        alert.addButton(withTitle: L("alert.accessibility.open"))
        alert.addButton(withTitle: L("common.later"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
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
        session.setTrusted(trusted)   // ejects the tap right away when revoked
        // Judged by the tap itself, not by a flag of ours: it can fail to start
        // right after the grant, or eject itself, and has to come back.
        if trusted && !session.isRunning {
            session.start()
        } else if !trusted {
            session.stop()
        }
    }

    /// Leave no tap behind on a clean quit: an orphaned mach port still in the
    /// window server's input path is what freezes mouse and keyboard.
    func applicationWillTerminate(_ notification: Notification) {
        session.stop()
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

    // MARK: - Updates

    private func checkForUpdatesInBackground() {
        guard updateInstaller == nil, installedVersion == nil else { return }
        UpdateManager.shared.checkInBackground { [weak self] info in self?.presentUpdate(info) }
    }

    private func checkForUpdates(userInitiated: Bool) {
        UpdateManager.shared.check(userInitiated: userInitiated) { [weak self] result in
            guard let self else { return }
            switch result {
            case .update(let info):
                self.presentUpdate(info)
            case .upToDate where userInitiated:
                self.simpleAlert(L("update.upToDate.title"),
                                 Lf("update.upToDate.body", self.currentVersionString))
            case .error where userInitiated:
                self.simpleAlert(L("update.error.title"), L("update.error.body"))
            default:
                break
            }
        }
    }

    private var currentVersionString: String { UpdateManager.shared.currentVersion }

    private func presentUpdate(_ info: UpdateInfo) {
        guard updateInstaller == nil else { return } // already on it
        if installedVersion == info.version { promptRestart(info); return }
        let canInstall = UpdateInstaller.canInstallInPlace
        let alert = NSAlert()
        alert.messageText = L("update.available.title")
        var body = Lf("update.available.body", info.version, currentVersionString)
        if let notes = info.notes, !notes.isEmpty { body += "\n\n" + notes }
        alert.informativeText = body
        // In-place install when the bundle is replaceable and we can prove the
        // download is ours; otherwise fall back to the manual download.
        alert.addButton(withTitle: canInstall ? L("update.install") : L("update.download"))
        alert.addButton(withTitle: L("update.skip"))
        alert.addButton(withTitle: L("common.later"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if canInstall { startInstall(info) } else { openDownloadPage(info) }
        case .alertSecondButtonReturn:
            UpdateManager.shared.skip(info)
        default:
            break
        }
    }

    private func openDownloadPage(_ info: UpdateInfo) {
        if let url = URL(string: info.url) { NSWorkspace.shared.open(url) }
    }

    private func startInstall(_ info: UpdateInfo) {
        let progress = UpdateProgressWindowController(version: info.version)
        let installer = UpdateInstaller()
        updateProgress = progress
        updateInstaller = installer
        progress.onCancel = { [weak self] in
            installer.cancel()
            self?.dismissInstallUI()
        }
        progress.show()

        installer.install(info, onStage: { [weak progress] stage in
            progress?.update(stage)
        }, completion: { [weak self] result in
            guard let self else { return }
            self.dismissInstallUI()
            switch result {
            case .success:
                self.installedVersion = info.version
                self.promptRestart(info)
            case .failure(.cancelled):
                break
            case .failure(let problem):
                self.reportInstallFailure(problem, info)
            }
        })
    }

    private func dismissInstallUI() {
        updateProgress?.finish()
        updateProgress = nil
        updateInstaller = nil
    }

    /// The bundle on disk is already the new one; the running process is still
    /// the old build, so restarting is what actually applies the update.
    private func promptRestart(_ info: UpdateInfo) {
        let alert = NSAlert()
        alert.messageText = L("update.installed.title")
        alert.informativeText = Lf("update.installed.body", info.version)
        alert.addButton(withTitle: L("update.restartNow"))
        alert.addButton(withTitle: L("common.later"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            UpdateInstaller.relaunch()
        }
    }

    private func reportInstallFailure(_ problem: UpdateInstaller.Failure, _ info: UpdateInfo) {
        let alert = NSAlert()
        alert.messageText = L("update.failed.title")
        alert.informativeText = problem.localizedMessage
        alert.addButton(withTitle: L("update.download"))
        alert.addButton(withTitle: L("common.later"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { openDownloadPage(info) }
    }

    private func simpleAlert(_ title: String, _ body: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: L("common.ok"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
