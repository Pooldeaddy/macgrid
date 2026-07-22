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
        window.title = L("license.window.title")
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

        let hint = NSTextField(wrappingLabelWithString: L("license.window.hint"))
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

        let activate = NSButton(title: L("license.window.activate"), target: self, action: #selector(activate))
        activate.keyEquivalent = "\r"
        let buy = NSButton(title: L("common.buy"), target: self, action: #selector(buy))
        let remove = NSButton(title: L("license.window.remove"), target: self, action: #selector(remove))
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
            statusLabel.stringValue = Lf("license.window.active", name)
            statusLabel.textColor = .systemGreen
        case .trial(let days):
            statusLabel.stringValue = Lplural("license.window.trial", days)
            statusLabel.textColor = .labelColor
        case .expired:
            statusLabel.stringValue = L("license.window.expired")
            statusLabel.textColor = .systemRed
        case .blocked(let reason):
            statusLabel.stringValue = "⚠︎ " + reason
            statusLabel.textColor = .systemRed
        }
    }

    // MARK: - Actions

    @objc private func activate() {
        let key = keyTextView.string
        resultLabel.stringValue = L("license.result.verifying")
        resultLabel.textColor = .secondaryLabelColor
        LicenseManager.shared.activate(key) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.resultLabel.stringValue = L("license.result.success")
                self.resultLabel.textColor = .systemGreen
            case .invalidKey:
                self.resultLabel.stringValue = L("license.result.invalidKey")
                self.resultLabel.textColor = .systemRed
            case .revoked:
                self.resultLabel.stringValue = L("license.result.revoked")
                self.resultLabel.textColor = .systemRed
            case .deviceLimit(let used, let limit):
                self.resultLabel.stringValue = Lf("license.result.deviceLimit", used, limit)
                self.resultLabel.textColor = .systemRed
            case .notFound:
                self.resultLabel.stringValue = L("license.result.notFound")
                self.resultLabel.textColor = .systemRed
            case .network:
                self.resultLabel.stringValue = L("license.result.network")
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
        resultLabel.stringValue = L("license.result.removed")
        resultLabel.textColor = .secondaryLabelColor
        refresh()
    }
}
