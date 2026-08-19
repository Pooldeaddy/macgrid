import AppKit

// The bundle identifier changed, which moves the UserDefaults domain: carry the
// previous settings and license over before anything reads them.
LegacyMigration.runIfNeeded()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// Menu-bar-only app: no Dock icon, no main menu.
app.setActivationPolicy(.accessory)
app.run()
