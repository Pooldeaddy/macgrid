import AppKit
import CryptoKit

/// The contents encoded inside a license string.
struct LicensePayload: Codable {
    let name: String
    let email: String
    let product: String
    let issued: TimeInterval
    let id: String
}

/// Offline licensing: a free trial plus perpetual license keys verified with an
/// embedded Ed25519 public key (no server, works offline).
///
/// A license string is `base64url(payloadJSON).base64url(signature)`, signed
/// with the matching private key by `tools/GenerateLicense.swift`.
final class LicenseManager {
    static let shared = LicenseManager()

    static let didChange = Notification.Name("macGrid.licenseChanged")

    /// PUBLIC key (Ed25519, base64 of the 32-byte raw representation).
    /// Replace with YOUR production public key before selling — regenerate a
    /// key pair with `swift tools/GenerateKeys.swift` and keep the private key
    /// secret. Shared with `UpdateManager` to verify the update feed.
    static let publicKeyBase64 = "OOOG+aX49MxAC+4kjWzE65p+e+zhvRua4/rS6FNCmoI="

    /// Where users buy a license. Replace with your real store URL.
    static let storeURL = URL(string: "https://macgrid.codingvibe.es/#comprar")!

    /// Base URL of your licensing API (online activation). While it still holds
    /// the placeholder host, the app runs in offline-only mode (signature only).
    static let apiBaseURL = "https://macgrid.codingvibe.es"
    var onlineEnabled: Bool { !LicenseManager.apiBaseURL.contains("TU-") }

    let trialDays = 14

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let firstLaunch = "license.firstLaunch"
        static let lastSeen = "license.lastSeen"
        static let licenseString = "license.string"
        static let serverInvalid = "license.serverInvalid"
        static let serverReason = "license.serverReason"
        static let lastValidated = "license.lastValidated"
    }

    /// Trial start, reconciled across UserDefaults and an Application Support
    /// file so clearing one store doesn't reset the trial.
    private let firstLaunchTS: Double

    private struct TrialRecord: Codable { var first: Double; var lastSeen: Double }

    private static let trialFileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("macGrid", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("trial.json")
    }()

    enum Status: Equatable {
        case licensed(name: String)
        case trial(daysRemaining: Int)
        case expired
        case blocked(reason: String)   // revoked or deauthorized by the server
    }

    /// Outcome of an activation attempt (surfaced to the UI).
    enum ActivationResult {
        case success
        case invalidKey
        case revoked
        case deviceLimit(used: Int, limit: Int)
        case notFound
        case network
    }

    private enum ValidateOutcome {
        case valid
        case revoked
        case deviceLimit(used: Int, limit: Int)
        case notFound
        case notActive
        case network
    }

    private init() {
        let now = Date().timeIntervalSince1970
        let record = Self.readTrial()

        // Earliest known first-launch across both stores wins.
        var firsts: [Double] = []
        let dFirst = defaults.double(forKey: Keys.firstLaunch)
        if dFirst > 0 { firsts.append(dFirst) }
        if let r = record { firsts.append(r.first) }
        let first = firsts.min() ?? now

        let lastSeen = max(now, defaults.double(forKey: Keys.lastSeen), record?.lastSeen ?? 0)

        firstLaunchTS = first
        defaults.set(first, forKey: Keys.firstLaunch)
        defaults.set(lastSeen, forKey: Keys.lastSeen)
        Self.writeTrial(TrialRecord(first: first, lastSeen: lastSeen))
    }

    private static func readTrial() -> TrialRecord? {
        guard let data = try? Data(contentsOf: trialFileURL) else { return nil }
        return try? JSONDecoder().decode(TrialRecord.self, from: data)
    }

    private static func writeTrial(_ record: TrialRecord) {
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: trialFileURL)
        }
    }

    /// Monotonic "now": never earlier than the last time the app ran, so
    /// setting the clock back can't extend the trial. Persists at most hourly.
    private func effectiveNow() -> Double {
        let now = Date().timeIntervalSince1970
        let stored = defaults.double(forKey: Keys.lastSeen)
        let seen = max(now, stored)
        if seen > stored + 3600 {
            defaults.set(seen, forKey: Keys.lastSeen)
            Self.writeTrial(TrialRecord(first: firstLaunchTS, lastSeen: seen))
        }
        return seen
    }

    // MARK: - Status

    var status: Status {
        // Re-verify the stored license cryptographically every time.
        if let stored = defaults.string(forKey: Keys.licenseString),
           let payload = verify(stored) {
            if defaults.bool(forKey: Keys.serverInvalid) {
                return .blocked(reason: localizedBlockReason())
            }
            return .licensed(name: payload.name)
        }
        let remaining = trialDaysRemaining
        return remaining > 0 ? .trial(daysRemaining: remaining) : .expired
    }

    /// True while the app may be used (licensed or within the trial).
    var isActive: Bool {
        switch status {
        case .licensed, .trial: return true
        case .expired, .blocked: return false
        }
    }

    var trialDaysRemaining: Int {
        let elapsedDays = Int(floor((effectiveNow() - firstLaunchTS) / 86_400))
        return max(0, trialDays - elapsedDays)
    }

    // MARK: - Activation

    /// Activate a license key. Verifies the signature offline, then (if online
    /// mode is configured) registers this device with the server, enforcing
    /// revocation and the device limit. Completion runs on the main thread.
    func activate(_ raw: String, completion: @escaping (ActivationResult) -> Void) {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard verify(key) != nil else { completion(.invalidKey); return }

        guard onlineEnabled else {
            storeLicensed(key)
            completion(.success)
            return
        }

        validateOnline(key: key, mode: "activate") { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .valid:
                self.storeLicensed(key)
                completion(.success)
            case .revoked:
                completion(.revoked)
            case .deviceLimit(let u, let l):
                completion(.deviceLimit(used: u, limit: l))
            case .notFound, .notActive:
                completion(.notFound)
            case .network:
                completion(.network)
            }
        }
    }

    func deactivate() {
        defaults.removeObject(forKey: Keys.licenseString)
        defaults.set(false, forKey: Keys.serverInvalid)
        defaults.removeObject(forKey: Keys.serverReason)
        NotificationCenter.default.post(name: LicenseManager.didChange, object: self)
    }

    /// Re-check the stored license with the server (call on launch). Only an
    /// explicit negative answer blocks the app; network errors keep it working.
    func revalidate() {
        guard onlineEnabled,
              let stored = defaults.string(forKey: Keys.licenseString),
              verify(stored) != nil else { return }
        validateOnline(key: stored, mode: "check") { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .valid:
                self.defaults.set(false, forKey: Keys.serverInvalid)
                self.defaults.removeObject(forKey: Keys.serverReason)
                self.defaults.set(Date().timeIntervalSince1970, forKey: Keys.lastValidated)
                NotificationCenter.default.post(name: LicenseManager.didChange, object: self)
            case .revoked:
                self.blockLicense("revoked")
            case .notFound:
                self.blockLicense("not_found")
            case .notActive, .deviceLimit:
                self.blockLicense("deauthorized")
            case .network:
                break // offline: keep working
            }
        }
    }

    private func storeLicensed(_ key: String) {
        defaults.set(key, forKey: Keys.licenseString)
        defaults.set(false, forKey: Keys.serverInvalid)
        defaults.removeObject(forKey: Keys.serverReason)
        defaults.set(Date().timeIntervalSince1970, forKey: Keys.lastValidated)
        NotificationCenter.default.post(name: LicenseManager.didChange, object: self)
    }

    /// Store a stable reason *code* (not a localized string) so the message can
    /// be shown in the user's current language whenever it's read.
    private func blockLicense(_ code: String) {
        defaults.set(true, forKey: Keys.serverInvalid)
        defaults.set(code, forKey: Keys.serverReason)
        NotificationCenter.default.post(name: LicenseManager.didChange, object: self)
    }

    private func localizedBlockReason() -> String {
        switch defaults.string(forKey: Keys.serverReason) {
        case "revoked":      return L("license.result.revoked")
        case "not_found":    return L("license.result.notFound")
        case "deauthorized": return L("license.blocked.deauthorized")
        default:             return L("license.blocked.invalid")
        }
    }

    private func validateOnline(key: String, mode: String,
                                completion: @escaping (ValidateOutcome) -> Void) {
        guard let url = URL(string: LicenseManager.apiBaseURL + "/api/validate") else {
            completion(.network); return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 10
        let body: [String: Any] = [
            "key": key,
            "deviceId": DeviceIdentity.id,
            "deviceName": DeviceIdentity.name,
            "mode": mode
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: req) { data, _, error in
            func done(_ o: ValidateOutcome) { DispatchQueue.main.async { completion(o) } }
            guard error == nil, let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                done(.network); return
            }
            if (json["valid"] as? Bool) == true { done(.valid); return }
            switch json["reason"] as? String {
            case "revoked": done(.revoked)
            case "device_limit":
                done(.deviceLimit(used: json["devicesUsed"] as? Int ?? 0,
                                  limit: json["deviceLimit"] as? Int ?? 0))
            case "not_active": done(.notActive)
            case "not_found": done(.notFound)
            default: done(.network)
            }
        }.resume()
    }

    // MARK: - Verification

    /// Returns the payload if the license string is authentic, else nil.
    func verify(_ key: String) -> LicensePayload? {
        let parts = key.split(separator: ".")
        guard parts.count == 2,
              let payloadData = Data(base64URLEncoded: String(parts[0])),
              let signature = Data(base64URLEncoded: String(parts[1])),
              let pubData = Data(base64Encoded: Self.publicKeyBase64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: pubData),
              publicKey.isValidSignature(signature, for: payloadData),
              let payload = try? JSONDecoder().decode(LicensePayload.self, from: payloadData),
              payload.product == "macGrid" else {
            return nil
        }
        return payload
    }
}

extension Data {
    init?(base64URLEncoded s: String) {
        var str = s.replacingOccurrences(of: "-", with: "+")
                   .replacingOccurrences(of: "_", with: "/")
        while str.count % 4 != 0 { str.append("=") }
        self.init(base64Encoded: str)
    }

    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
