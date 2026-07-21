import Foundation
import CryptoKit

// Issues a signed macGrid license string.
//
// Usage:
//   swift tools/GenerateLicense.swift <privateKeyBase64> "<name>" "<email>"
//
// In production this runs server-side, triggered by the purchase webhook of
// your store (Lemon Squeezy / Paddle), so the private key never leaves it.

let args = CommandLine.arguments
guard args.count == 4,
      let privData = Data(base64Encoded: args[1]),
      let priv = try? Curve25519.Signing.PrivateKey(rawRepresentation: privData) else {
    FileHandle.standardError.write(Data("Usage: GenerateLicense <privateKeyBase64> <name> <email>\n".utf8))
    exit(1)
}

struct LicensePayload: Codable {
    let name: String
    let email: String
    let product: String
    let issued: TimeInterval
    let id: String
}

func base64url(_ d: Data) -> String {
    d.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

let payload = LicensePayload(name: args[2],
                             email: args[3],
                             product: "macGrid",
                             issued: Date().timeIntervalSince1970,
                             id: UUID().uuidString)

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
let payloadData = try encoder.encode(payload)
let signature = try priv.signature(for: payloadData)
let license = base64url(payloadData) + "." + base64url(signature)

// Self-check against the derived public key.
let ok = priv.publicKey.isValidSignature(signature, for: payloadData)

print(license)
FileHandle.standardError.write(Data("\n(verificación local: \(ok ? "OK" : "FALLO"))\n".utf8))
FileHandle.standardError.write(Data("public key: \(priv.publicKey.rawRepresentation.base64EncodedString())\n".utf8))
