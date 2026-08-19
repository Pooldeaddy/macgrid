import AppKit

/// Small progress window shown while an update downloads and installs.
/// Deliberately not modal: macGrid keeps working until the user restarts.
final class UpdateProgressWindowController: NSWindowController {

    var onCancel: (() -> Void)?

    private let statusLabel = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()

    convenience init(version: String) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 120),
                              styleMask: [.titled],
                              backing: .buffered,
                              defer: false)
        window.title = L("update.progress.title")
        window.isReleasedWhenClosed = false
        self.init(window: window)

        let title = NSTextField(labelWithString: Lf("update.progress.version", version))
        title.font = .systemFont(ofSize: 13, weight: .semibold)

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = L("update.progress.downloading")

        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
        bar.doubleValue = 0
        bar.controlSize = .small
        bar.style = .bar

        let cancel = NSButton(title: L("common.cancel"), target: self, action: #selector(cancelPressed))
        cancel.bezelStyle = .rounded

        let buttonRow = NSStackView(views: [NSView(), cancel])
        buttonRow.orientation = .horizontal
        buttonRow.distribution = .fill

        let stack = NSStackView(views: [title, bar, statusLabel, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            bar.widthAnchor.constraint(equalToConstant: 340),
            buttonRow.widthAnchor.constraint(equalToConstant: 340)
        ])
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func update(_ stage: UpdateInstaller.Stage) {
        switch stage {
        case .downloading(let fraction):
            bar.isIndeterminate = false
            bar.doubleValue = fraction
            statusLabel.stringValue = Lf("update.progress.percent", Int(fraction * 100))
        case .verifying:
            bar.doubleValue = 1
            statusLabel.stringValue = L("update.progress.verifying")
        case .installing:
            bar.isIndeterminate = true
            bar.startAnimation(nil)
            statusLabel.stringValue = L("update.progress.installing")
        }
    }

    func finish() {
        bar.stopAnimation(nil)
        close()
    }

    @objc private func cancelPressed() {
        onCancel?()
    }
}
