import AppKit

/// Description of the latest build: the `update.json` that
/// `tools/publish-release.sh` attaches to every GitHub release.
///
/// The feed itself is not signed. What proves an update is ours is the Developer
/// ID signature of the downloaded app, checked by `UpdateInstaller` before
/// anything is replaced.
struct UpdateInfo: Codable {
    let product: String      // must be "macGrid"
    let version: String      // marketing version, e.g. "0.2.0"
    let minSystem: String    // minimum macOS, e.g. "11.0"
    let url: String          // DMG download URL
    let sha256: String?      // lowercase hex of the DMG
    let notes: String?       // short inline release notes
    let filename: String?    // suggested file name, e.g. "macGrid-0.2.0.dmg"
}

/// Checks the update feed and reports whether a newer, runnable build exists.
/// Installing it is `UpdateInstaller`'s job.
final class UpdateManager {
    static let shared = UpdateManager()

    /// GitHub redirects `latest/download` to the asset of the newest published
    /// release (drafts and pre-releases are ignored).
    static let feedURL = URL(string:
        "https://github.com/Pooldeaddy/macgrid/releases/latest/download/update.json")!

    enum CheckResult {
        case upToDate
        case update(UpdateInfo)
        case error
    }

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let lastCheck = "update.lastCheck"
        static let skippedVersion = "update.skippedVersion"
    }
    private let minCheckInterval: TimeInterval = 24 * 3600

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    // MARK: - Checking

    /// Throttled, silent launch check. Calls `onUpdate` only for a newer build
    /// the user hasn't chosen to skip.
    func checkInBackground(onUpdate: @escaping (UpdateInfo) -> Void) {
        let last = defaults.double(forKey: Keys.lastCheck)
        guard Date().timeIntervalSince1970 - last >= minCheckInterval else { return }
        check(userInitiated: false) { if case .update(let info) = $0 { onUpdate(info) } }
    }

    /// Fetch the feed and report on the main thread. A user-initiated
    /// check ignores the "skip this version" preference.
    func check(userInitiated: Bool, completion: @escaping (CheckResult) -> Void) {
        var req = URLRequest(url: UpdateManager.feedURL)
        req.timeoutInterval = 10
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            guard let self else { return }
            func done(_ r: CheckResult) { DispatchQueue.main.async { completion(r) } }
            guard error == nil, let data, let info = self.parse(data) else { done(.error); return }
            self.defaults.set(Date().timeIntervalSince1970, forKey: Keys.lastCheck)
            guard self.isNewer(info.version, than: self.currentVersion),
                  self.systemMeets(info.minSystem) else { done(.upToDate); return }
            if !userInitiated, self.defaults.string(forKey: Keys.skippedVersion) == info.version {
                done(.upToDate); return
            }
            done(.update(info))
        }.resume()
    }

    /// Remember not to nag about this version again in background checks.
    func skip(_ info: UpdateInfo) {
        defaults.set(info.version, forKey: Keys.skippedVersion)
    }

    // MARK: - Parsing

    private func parse(_ feed: Data) -> UpdateInfo? {
        guard let info = try? JSONDecoder().decode(UpdateInfo.self, from: feed),
              info.product == "macGrid",
              URL(string: info.url)?.scheme == "https" else {
            return nil
        }
        return info
    }

    // MARK: - Comparisons

    /// True if `candidate` is a strictly higher dotted version than `current`.
    func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0) ?? 0 } }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func systemMeets(_ minSystem: String) -> Bool {
        let p = minSystem.split(separator: ".").map { Int($0) ?? 0 }
        let v = OperatingSystemVersion(majorVersion: p.first ?? 0,
                                       minorVersion: p.count > 1 ? p[1] : 0,
                                       patchVersion: p.count > 2 ? p[2] : 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(v)
    }
}
