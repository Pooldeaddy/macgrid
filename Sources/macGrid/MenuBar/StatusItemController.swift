import AppKit

/// The menu-bar status item and its dropdown menu.
final class StatusItemController: NSObject, NSMenuDelegate {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let settings = Settings.shared

    var onOpenSettings: (() -> Void)?
    var onToggleEnabled: (() -> Void)?

    override init() {
        super.init()
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "squareshape.split.3x3",
                                   accessibilityDescription: "macGrid")
            button.image?.isTemplate = true
        }
        statusItem.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let header = NSMenuItem(title: "macGrid", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        menu.addItem(item("Activado", #selector(toggleEnabled), tag: 100))
        menu.addItem(item("Conceder permiso de Accesibilidad…", #selector(openAccessibility), tag: 101))
        menu.addItem(.separator())

        let gridMenu = NSMenu()
        for (c, r) in [(4, 3), (6, 4), (8, 6), (12, 8), (16, 10)] {
            let mi = NSMenuItem(title: "\(c) × \(r)", action: #selector(setPreset(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = [c, r]
            gridMenu.addItem(mi)
        }
        let gridItem = NSMenuItem(title: "Tamaño de rejilla", action: nil, keyEquivalent: "")
        gridItem.submenu = gridMenu
        menu.addItem(gridItem)

        menu.addItem(item("Arrancar al iniciar sesión", #selector(toggleLoginItem), tag: 102))
        menu.addItem(item("Ajustes…", #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(item("Salir de macGrid", #selector(quit), keyEquivalent: "q"))
        return menu
    }

    private func item(_ title: String, _ action: Selector, keyEquivalent: String = "", tag: Int = 0) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        mi.target = self
        mi.tag = tag
        return mi
    }

    // MARK: - Menu state

    func menuWillOpen(_ menu: NSMenu) {
        menu.item(withTag: 100)?.state = settings.enabled ? .on : .off
        menu.item(withTag: 102)?.state = LoginItem.isEnabled ? .on : .off

        if let perm = menu.item(withTag: 101) {
            if AccessibilityManager.isTrusted {
                perm.title = "Permiso de Accesibilidad concedido ✓"
                perm.isEnabled = false
            } else {
                perm.title = "Conceder permiso de Accesibilidad…"
                perm.isEnabled = true
            }
        }
    }

    // MARK: - Actions

    @objc private func toggleEnabled() {
        settings.enabled.toggle()
        onToggleEnabled?()
    }

    @objc private func toggleLoginItem() {
        LoginItem.setEnabled(!LoginItem.isEnabled)
    }

    @objc private func openSettings() {
        onOpenSettings?()
    }

    @objc private func setPreset(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [Int], pair.count == 2 else { return }
        settings.batch {
            settings.columns = pair[0]
            settings.rows = pair[1]
        }
    }

    @objc private func openAccessibility() {
        AccessibilityManager.requestPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
