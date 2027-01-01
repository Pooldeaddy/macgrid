import Foundation
import ServiceManagement

/// Launch-at-login toggle. Uses `SMAppService` on macOS 13+, and falls back to a
/// per-user LaunchAgent plist on macOS 11–12 (where `SMAppService` is missing).
enum LoginItem {

    private static let label = "es.codingvibe.macGrid"

    static var isEnabled: Bool {
        if #available(macOS 13, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return FileManager.default.fileExists(atPath: agentPlistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        if #available(macOS 13, *) {
            modernSetEnabled(enabled)
        } else {
            legacySetEnabled(enabled)
        }
    }

    // MARK: - macOS 13+

    @available(macOS 13, *)
    private static func modernSetEnabled(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
                // The user turned it off in System Settings: only they can undo it.
                if SMAppService.mainApp.status == .requiresApproval {
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            NSLog("macGrid: LoginItem toggle failed: \(error.localizedDescription)")
        }
    }

    // MARK: - macOS 11–12 (LaunchAgent fallback)

    private static var agentPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    /// Writes (or removes) a `RunAtLoad` LaunchAgent that points at our bundle's
    /// executable, so macOS starts macGrid at the next login. We don't load it
    /// now on purpose — the app is already running.
    private static func legacySetEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        let url = agentPlistURL
        guard enabled else {
            try? fm.removeItem(at: url)
            return
        }
        guard let exe = Bundle.main.executablePath else {
            NSLog("macGrid: LoginItem could not resolve executable path")
            return
        }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [exe],
            "RunAtLoad": true,
            "ProcessType": "Interactive"
        ]
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plist,
                                                          format: .xml, options: 0)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("macGrid: LoginItem write failed: \(error.localizedDescription)")
        }
    }
}
