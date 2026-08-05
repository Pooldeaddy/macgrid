import AppKit
import CryptoKit

/// Signed description of the latest available build. The web delivers it as
/// `base64url(json).base64url(ed25519sig)` — the very same envelope as a
/// license key — so it verifies against the embedded public key with the
/// existing crypto. Sign it with `tools/.license-private-key.txt`.
struct UpdateInfo: Codable {
    let product: String     // must be "macGrid"
    let version: String     // marketing version, e.g. "0.2.0"
    let build: Int          // CFBundleVersion of the new build
    let minSystem: String   // minimum macOS, e.g. "12.0"
    let url: String         // DMG download URL
    let sha256: String      // lowercase hex of the DMG (for the future installer)
    let notes: String?      // short inline release notes (optional)
}

/// Checks a signed update feed and reports whether a newer, runnable build
/// exists. This stage only fetches + verifies + notifies; the user installs by
/// downloading the DMG. The silent download → verify sha256 → self-replace →
/// relaunch step is future work and needs a Developer ID-signed, notarized
/// build (Gatekeeper blocks replacing an ad-hoc app in place).
final class UpdateManager {
    static let shared = UpdateManager()

    /// Signed feed URL. While it still holds the placeholder host, update checks
    /// are disabled (mirrors `LicenseManager.apiBaseURL`). Point it at your web.
    static let feedURL = "https://TU-TIENDA.example.com/api/appcast"
    var isConfigured: Bool { !UpdateManager.feedURL.contains("TU-") }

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
        guard isConfigured else { return }
        let last = defaults.double(forKey: Keys.lastCheck)
        guard Date().timeIntervalSince1970 - last >= minCheckInterval else { return }
        check(userInitiated: false) { if case .update(let info) = $0 { onUpdate(info) } }
    }

    /// Fetch the feed, verify it and report on the main thread. A user-initiated
    /// check ignores the "skip this version" preference.
    func check(userInitiated: Bool, completion: @escaping (CheckResult) -> Void) {
        guard isConfigured, let url = URL(string: UpdateManager.feedURL) else {
            completion(.error); return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            guard let self else { return }
            func done(_ r: CheckResult) { DispatchQueue.main.async { completion(r) } }
            guard error == nil, let data,
                  let feed = String(data: data, encoding: .utf8),
                  let info = self.verify(feed) else { done(.error); return }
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

    // MARK: - Verification (Ed25519, same envelope as a license)

    private func verify(_ feed: String) -> UpdateInfo? {
        let parts = feed.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count == 2,
              let payloadData = Data(base64URLEncoded: String(parts[0])),
              let signature = Data(base64URLEncoded: String(parts[1])),
              let pubData = Data(base64Encoded: LicenseManager.publicKeyBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: pubData),
              publicKey.isValidSignature(signature, for: payloadData),
              let info = try? JSONDecoder().decode(UpdateInfo.self, from: payloadData),
              info.product == "macGrid" else {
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
