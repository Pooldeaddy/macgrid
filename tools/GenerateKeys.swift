import Foundation
import CryptoKit

// Generates an Ed25519 key pair for signing licenses.
//   - PRIVATE key: keep it SECRET (used to sign licenses; never ship it).
//   - PUBLIC key:  embed it in the app (LicenseManager.publicKeyBase64).
//
// Usage: swift tools/GenerateKeys.swift

let key = Curve25519.Signing.PrivateKey()
print("PRIVATE_KEY_BASE64 (SECRETO — guárdalo fuera del repo):")
print(key.rawRepresentation.base64EncodedString())
print("")
print("PUBLIC_KEY_BASE64 (incrústalo en LicenseManager):")
print(key.publicKey.rawRepresentation.base64EncodedString())
