import AppKit

/// Window to view the license status, paste a license key to activate, and buy.
final class LicenseWindowController: NSWindowController {

    private let statusLabel = NSTextField(labelWithString: "")
    private let resultLabel = NSTextField(labelWithString: "")
    private let keyTextView = NSTextView()

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 360),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "Licencia de macGrid"
        window.isReleasedWhenClosed = false
        self.init(window: window)
        buildUI()
        refresh()
    }

    func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        refresh()
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildUI() {
        guard let window else { return }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: "macGrid")
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        stack.addArrangedSubview(title)

        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        stack.addArrangedSubview(statusLabel)

        let hint = NSTextField(wrappingLabelWithString:
            "Pega aquí tu clave de licencia y pulsa Activar. La compra te la envía por correo.")
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = 420
        stack.addArrangedSubview(hint)

        let scroll = NSScrollView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 90).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: 420).isActive = true
        keyTextView.isRichText = false
        keyTextView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        keyTextView.isAutomaticQuoteSubstitutionEnabled = false
        keyTextView.autoresizingMask = [.width]
        scroll.documentView = keyTextView
        stack.addArrangedSubview(scroll)

        let activate = NSButton(title: "Activar", target: self, action: #selector(activate))
        activate.keyEquivalent = "\r"
        let buy = NSButton(title: "Comprar macGrid…", target: self, action: #selector(buy))
        let remove = NSButton(title: "Quitar licencia", target: self, action: #selector(remove))
        let buttons = NSStackView(views: [activate, buy, remove])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        stack.addArrangedSubview(buttons)

        resultLabel.font = .systemFont(ofSize: 12)
        stack.addArrangedSubview(resultLabel)

        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor)
        ])
    }

    private func refresh() {
        switch LicenseManager.shared.status {
        case .licensed(let name):
            statusLabel.stringValue = "✓ Licencia activa — \(name)"
            statusLabel.textColor = .systemGreen
        case .trial(let days):
            statusLabel.stringValue = "Versión de prueba — \(days) día(s) restantes"
            statusLabel.textColor = .labelColor
        case .expired:
            statusLabel.stringValue = "Prueba caducada — activa una licencia para seguir usando macGrid"
            statusLabel.textColor = .systemRed
        case .blocked(let reason):
            statusLabel.stringValue = "⚠︎ " + reason
            statusLabel.textColor = .systemRed
        }
    }

    // MARK: - Actions

    @objc private func activate() {
        let key = keyTextView.string
        resultLabel.stringValue = "Verificando…"
        resultLabel.textColor = .secondaryLabelColor
        LicenseManager.shared.activate(key) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.resultLabel.stringValue = "¡Licencia activada! Gracias."
                self.resultLabel.textColor = .systemGreen
            case .invalidKey:
                self.resultLabel.stringValue = "La clave no es válida. Revisa que la copiaste completa."
                self.resultLabel.textColor = .systemRed
            case .revoked:
                self.resultLabel.stringValue = "Esta licencia ha sido revocada."
                self.resultLabel.textColor = .systemRed
            case .deviceLimit(let used, let limit):
                self.resultLabel.stringValue = "Límite de dispositivos alcanzado (\(used)/\(limit)). Desactiva uno desde tu cuenta para continuar."
                self.resultLabel.textColor = .systemRed
            case .notFound:
                self.resultLabel.stringValue = "Licencia no encontrada."
                self.resultLabel.textColor = .systemRed
            case .network:
                self.resultLabel.stringValue = "No se pudo contactar con el servidor. Revisa tu conexión e inténtalo de nuevo."
                self.resultLabel.textColor = .systemRed
            }
            self.refresh()
        }
    }

    @objc private func buy() {
        NSWorkspace.shared.open(LicenseManager.storeURL)
    }

    @objc private func remove() {
        LicenseManager.shared.deactivate()
        keyTextView.string = ""
        resultLabel.stringValue = "Licencia eliminada (vuelves al modo prueba)."
        resultLabel.textColor = .secondaryLabelColor
        refresh()
    }
}
