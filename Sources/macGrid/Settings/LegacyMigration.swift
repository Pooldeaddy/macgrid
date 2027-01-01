import Foundation

/// Cleans up after older versions: the previous bundle identifier, and the data
/// of the paid version.
///
/// One-time carry-over from the previous bundle identifier.
///
/// The identifier changed from `com.mosaico.macGrid` to `es.codingvibe.macGrid`
/// (matching the product's own domain). macOS keys the UserDefaults domain and
/// the login-item label to the bundle id, so without this the app would look
/// freshly installed to existing users: no settings.
///
/// Runs from `main.swift` before anything touches `Settings`, which reads
/// its values on first access.
///
/// The Accessibility (TCC) grant is deliberately NOT carried over — it can't be.
/// macOS ties it to the app's signing identity on purpose, so changing the
/// identifier means the user has to allow macGrid again, once.
enum LegacyMigration {

    private static let oldBundleID = "com.mosaico.macGrid"
    private static let marker = "migration.bundleID.codingvibe"

    static func runIfNeeded() {
        migrateBundleID()
        removePaidVersionData()
    }

    private static func migrateBundleID() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: marker),
              Bundle.main.bundleIdentifier != oldBundleID else { return }
        // Whatever happens below, don't try again on the next launch.
        defer { defaults.set(true, forKey: marker) }

        guard let legacy = defaults.persistentDomain(forName: oldBundleID), !legacy.isEmpty else {
            return
        }

        // Only our own keys: skip the system-injected ones (window frames,
        // AppleLanguages…) so we don't drag junk into the new domain.
        var moved = 0
        for (key, value) in legacy where !isSystemKey(key) && !isPaidVersionKey(key) {
            guard defaults.object(forKey: key) == nil else { continue } // never clobber
            defaults.set(value, forKey: key)
            moved += 1
        }
        NSLog("macGrid: migrated \(moved) preferences from \(oldBundleID)")

        removeLegacyLaunchAgent()
    }

    private static func isSystemKey(_ key: String) -> Bool {
        key.hasPrefix("NS") || key.hasPrefix("Apple") || key.hasPrefix("com.apple")
    }

    private static func isPaidVersionKey(_ key: String) -> Bool {
        key.hasPrefix("license.") || key == "device.fallbackId"
    }

    /// Up to 1.2.1 macGrid was paid: it stored the license key (which embeds the
    /// buyer's name and email) and the trial dates. None of it is used any more.
    private static func removePaidVersionData() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where isPaidVersionKey(key) {
            defaults.removeObject(forKey: key)
        }
        if let legacy = defaults.persistentDomain(forName: oldBundleID),
           legacy.keys.contains(where: isPaidVersionKey) {
            defaults.setPersistentDomain(legacy.filter { !isPaidVersionKey($0.key) },
                                         forName: oldBundleID)
        }

        let fm = FileManager.default
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let dir = support.appendingPathComponent("macGrid", isDirectory: true)
        try? fm.removeItem(at: dir.appendingPathComponent("trial.json"))
        if let rest = try? fm.contentsOfDirectory(atPath: dir.path), rest.isEmpty {
            try? fm.removeItem(at: dir)
        }
    }

    /// On macOS 11–12 the login item is a LaunchAgent named after the bundle id.
    /// The old file would keep starting the app under the previous label, so drop
    /// it and re-create it under the new one to preserve the user's choice.
    private static func removeLegacyLaunchAgent() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(oldBundleID).plist")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
        LoginItem.setEnabled(true)
    }
}
