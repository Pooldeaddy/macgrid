import AppKit

/// The menu-bar status item and its dropdown menu.
final class StatusItemController: NSObject, NSMenuDelegate {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let settings = Settings.shared

    var onOpenSettings: (() -> Void)?
    var onToggleEnabled: (() -> Void)?
    var onOpenLicense: (() -> Void)?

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

        let licenseStatus = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        licenseStatus.isEnabled = false
        licenseStatus.tag = 110
        menu.addItem(licenseStatus)
        menu.addItem(item("Comprar macGrid…", #selector(buy), tag: 111))
        menu.addItem(item("Licencia…", #selector(openLicense)))
        menu.addItem(.separator())

        menu.addItem(item("Activado", #selector(toggleEnabled), tag: 100))
        menu.addItem(item("Conceder permiso de Accesibilidad…", #selector(openAccessibility), tag: 101))
        menu.addItem(.separator())

        let gridMenu = NSMenu()
        for (c, r) in [(4, 3), (6, 4), (8, 6), (12, 8), (16, 10)] {
            let mi = NSMenuItem(title: "\(c) × \(r)", action: #selector(setPreset(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = [c, r]
            mi.tag = 200 // preset items: checkmark managed in menuWillOpen
            gridMenu.addItem(mi)
        }
        gridMenu.addItem(.separator())
        let custom = NSMenuItem(title: "Personalizado…", action: #selector(promptCustomGridSize), keyEquivalent: "")
        custom.target = self
        gridMenu.addItem(custom)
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

        // License status line + "Buy" visibility.
        if let statusItem = menu.item(withTag: 110) {
            switch LicenseManager.shared.status {
            case .licensed(let name):
                statusItem.title = "Licencia activa — \(name)"
            case .trial(let days):
                statusItem.title = "Prueba: \(days) día(s) restantes"
            case .expired:
                statusItem.title = "Prueba caducada"
            case .blocked:
                statusItem.title = "Licencia bloqueada"
            }
        }
        if case .licensed = LicenseManager.shared.status {
            menu.item(withTag: 111)?.isHidden = true
        } else {
            menu.item(withTag: 111)?.isHidden = false
        }

        // Tick the preset matching the current grid size (if any).
        if let gridSubmenu = menu.items.first(where: { $0.title == "Tamaño de rejilla" })?.submenu {
            for mi in gridSubmenu.items where mi.tag == 200 {
                let pair = mi.representedObject as? [Int]
                mi.state = (pair == [settings.columns, settings.rows]) ? .on : .off
            }
        }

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

    @objc private func openLicense() {
        onOpenLicense?()
    }

    @objc private func buy() {
        NSWorkspace.shared.open(LicenseManager.storeURL)
    }

    @objc private func setPreset(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [Int], pair.count == 2 else { return }
        settings.batch {
            settings.columns = pair[0]
            settings.rows = pair[1]
        }
    }

    @objc private func promptCustomGridSize() {
        let alert = NSAlert()
        alert.messageText = "Tamaño de rejilla personalizado"
        alert.informativeText = "Introduce el número de columnas y filas (1–64)."

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        let colLabel = NSTextField(labelWithString: "Columnas")
        colLabel.frame = NSRect(x: 0, y: 34, width: 120, height: 16)
        let colField = NSTextField(frame: NSRect(x: 0, y: 6, width: 120, height: 24))
        colField.stringValue = "\(settings.columns)"
        let rowLabel = NSTextField(labelWithString: "Filas")
        rowLabel.frame = NSRect(x: 140, y: 34, width: 120, height: 16)
        let rowField = NSTextField(frame: NSRect(x: 140, y: 6, width: 120, height: 24))
        rowField.stringValue = "\(settings.rows)"
        accessory.addSubview(colLabel)
        accessory.addSubview(colField)
        accessory.addSubview(rowLabel)
        accessory.addSubview(rowField)
        alert.accessoryView = accessory

        alert.addButton(withTitle: "Aplicar")
        alert.addButton(withTitle: "Cancelar")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = colField

        if alert.runModal() == .alertFirstButtonReturn {
            let c = min(64, max(1, Int(colField.stringValue) ?? settings.columns))
            let r = min(64, max(1, Int(rowField.stringValue) ?? settings.rows))
            settings.batch {
                settings.columns = c
                settings.rows = r
            }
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
