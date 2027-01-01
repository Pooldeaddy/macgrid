import Foundation

// UI strings live in Resources/<lang>.lproj/Localizable.strings. build.sh
// copies the .lproj folders into the .app bundle, so NSLocalizedString resolves
// against Bundle.main. macOS picks the language from the user's preferences
// automatically.

/// Localized UI string for `key`.
@inline(__always)
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Localized format string filled with `args` (names, counts…).
func Lf(_ key: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), locale: .current, arguments: args)
}
