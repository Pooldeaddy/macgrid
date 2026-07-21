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
    /// secret.
    private let publicKeyBase64 = "58OKsT0TeZJJj8slKG2hgj1R5zSzQswkkTBE1vDHpnc="

    /// Where users buy a license. Replace with your real store URL.
    static let storeURL = URL(string: "https://TU-TIENDA.example.com/macgrid")!

    let trialDays = 14

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let firstLaunch = "license.firstLaunch"
        static let licenseString = "license.string"
    }

    enum Status: Equatable {
        case licensed(name: String)
        case trial(daysRemaining: Int)
        case expired
    }

    private init() {
        if defaults.object(forKey: Keys.firstLaunch) == nil {
            defaults.set(Date().timeIntervalSince1970, forKey: Keys.firstLaunch)
        }
    }

    // MARK: - Status

    var status: Status {
        // Re-verify the stored license cryptographically every time.
        if let stored = defaults.string(forKey: Keys.licenseString),
           let payload = verify(stored) {
            return .licensed(name: payload.name)
        }
        let remaining = trialDaysRemaining
        return remaining > 0 ? .trial(daysRemaining: remaining) : .expired
    }

    /// True while the app may be used (licensed or within the trial).
    var isActive: Bool {
        switch status {
        case .licensed, .trial: return true
        case .expired: return false
        }
    }

    var trialDaysRemaining: Int {
        let first = defaults.double(forKey: Keys.firstLaunch)
        guard first > 0 else { return trialDays }
        let elapsedDays = Int(floor((Date().timeIntervalSince1970 - first) / 86_400))
        return max(0, trialDays - elapsedDays)
    }

    // MARK: - Activation

    @discardableResult
    func activate(_ raw: String) -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard verify(key) != nil else { return false }
        defaults.set(key, forKey: Keys.licenseString)
        NotificationCenter.default.post(name: LicenseManager.didChange, object: self)
        return true
    }

    func deactivate() {
        defaults.removeObject(forKey: Keys.licenseString)
        NotificationCenter.default.post(name: LicenseManager.didChange, object: self)
    }

    // MARK: - Verification

    /// Returns the payload if the license string is authentic, else nil.
    func verify(_ key: String) -> LicensePayload? {
        let parts = key.split(separator: ".")
        guard parts.count == 2,
              let payloadData = Data(base64URLEncoded: String(parts[0])),
              let signature = Data(base64URLEncoded: String(parts[1])),
              let pubData = Data(base64Encoded: publicKeyBase64),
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
