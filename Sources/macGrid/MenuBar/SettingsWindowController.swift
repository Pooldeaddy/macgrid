import AppKit

/// Top-left origin, so the scroll view opens at the top instead of the bottom.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A programmatically built preferences window.
final class SettingsWindowController: NSWindowController {

    private let settings = Settings.shared

    // Controls we need to read back from.
    private let columnsStepper = NSStepper()
    private let columnsLabel = NSTextField(labelWithString: "")
    private let rowsStepper = NSStepper()
    private let rowsLabel = NSTextField(labelWithString: "")
    private let gutterSlider = NSSlider()
    private let marginSlider = NSSlider()
    private let opacitySlider = NSSlider()
    private let thresholdSlider = NSSlider()
    private let centerEdgePopup = NSPopUpButton()
    private let lineColorWell = NSColorWell()
    private let startColorWell = NSColorWell()
    private let endColorWell = NSColorWell()
    private let highlightColorWell = NSColorWell()
    private let hotkeyRecorder = KeyRecorderButton()
    private let hotkeyWarning = NSTextField(wrappingLabelWithString: "")

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered,
                              defer: false)
        window.title = L("settings.window.title")
        window.isReleasedWhenClosed = false
        self.init(window: window)
        buildUI()
        loadValues()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func showWindow() {
        loadValues() // the menu may have changed things since the last time
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - UI construction

    private func buildUI() {
        guard let window else { return }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(section(L("settings.section.grid")))

        columnsStepper.minValue = 1; columnsStepper.maxValue = 64
        columnsStepper.target = self; columnsStepper.action = #selector(columnsChanged)
        stack.addArrangedSubview(labeledRow(L("settings.columns"), control: stepperGroup(columnsStepper, columnsLabel)))

        rowsStepper.minValue = 1; rowsStepper.maxValue = 64
        rowsStepper.target = self; rowsStepper.action = #selector(rowsChanged)
        stack.addArrangedSubview(labeledRow(L("settings.rows"), control: stepperGroup(rowsStepper, rowsLabel)))

        configureSlider(gutterSlider, min: 0, max: 40, action: #selector(gutterChanged))
        stack.addArrangedSubview(labeledRow(L("settings.gutter"), control: gutterSlider))

        configureSlider(marginSlider, min: 0, max: 120, action: #selector(marginChanged))
        stack.addArrangedSubview(labeledRow(L("settings.margin"), control: marginSlider))

        stack.addArrangedSubview(section(L("settings.section.appearance")))

        configureSlider(opacitySlider, min: 0, max: 1, action: #selector(opacityChanged))
        stack.addArrangedSubview(labeledRow(L("settings.opacity"), control: opacitySlider))

        setupColorWell(lineColorWell, action: #selector(lineColorChanged))
        stack.addArrangedSubview(labeledRow(L("settings.lineColor"), control: lineColorWell))
        setupColorWell(startColorWell, action: #selector(startColorChanged))
        stack.addArrangedSubview(labeledRow(L("settings.gradientStart"), control: startColorWell))
        setupColorWell(endColorWell, action: #selector(endColorChanged))
        stack.addArrangedSubview(labeledRow(L("settings.gradientEnd"), control: endColorWell))
        setupColorWell(highlightColorWell, action: #selector(highlightColorChanged))
        stack.addArrangedSubview(labeledRow(L("settings.highlightColor"), control: highlightColorWell))

        stack.addArrangedSubview(checkbox(L("settings.showCellNumbers"), action: #selector(cellNumbersChanged), tag: 1))
        stack.addArrangedSubview(checkbox(L("settings.excludeMenuDock"), action: #selector(visibleFrameChanged), tag: 2))
        stack.addArrangedSubview(checkbox(L("settings.liveResize"), action: #selector(liveResizeChanged), tag: 10))

        stack.addArrangedSubview(section(L("settings.section.snap")))
        stack.addArrangedSubview(checkbox(L("settings.snap.enable"), action: #selector(edgeSnapChanged), tag: 3))
        configureSlider(thresholdSlider, min: 5, max: 60, action: #selector(thresholdChanged))
        stack.addArrangedSubview(labeledRow(L("settings.snap.threshold"), control: thresholdSlider))
        stack.addArrangedSubview(checkbox(L("settings.snap.corners"), action: #selector(cornersChanged), tag: 9))
        centerEdgePopup.addItems(withTitles: CenterEdge.allCases.map { $0.displayName })
        centerEdgePopup.target = self; centerEdgePopup.action = #selector(centerEdgeChanged)
        stack.addArrangedSubview(labeledRow(L("settings.centerEdge"), control: centerEdgePopup))

        stack.addArrangedSubview(section(L("settings.section.mouse")))
        stack.addArrangedSubview(checkbox(L("settings.mouse.enable"), action: #selector(mouseTriggerChanged), tag: 4))
        stack.addArrangedSubview(checkbox(L("settings.mouse.leftOption"), action: #selector(triggerLeftOptionChanged), tag: 7))
        stack.addArrangedSubview(checkbox(L("settings.mouse.leftRight"), action: #selector(triggerLeftRightChanged), tag: 8))

        stack.addArrangedSubview(section(L("settings.section.hotkey")))
        stack.addArrangedSubview(checkbox(L("settings.hotkey.enable"), action: #selector(hotkeyEnabledChanged), tag: 5))
        hotkeyRecorder.onRecord = { [weak self] code, mods in
            guard let self else { return }
            self.showHotkeyWarning(nil)          // clear any previous complaint
            // Batched: one by one, the new key would be registered for a moment with
            // the old modifiers and could raise a false "already taken" warning.
            self.settings.batch {
                self.settings.hotkeyKeyCode = code
                self.settings.hotkeyModifiers = mods
            }
        }
        hotkeyRecorder.onRejected = { [weak self] reason in
            self?.showHotkeyWarning(reason)
        }
        stack.addArrangedSubview(labeledRow(L("settings.hotkey.combo"), control: hotkeyRecorder))

        hotkeyWarning.font = .systemFont(ofSize: 11)
        hotkeyWarning.textColor = .systemRed
        hotkeyWarning.isHidden = true
        hotkeyWarning.preferredMaxLayoutWidth = 380
        stack.addArrangedSubview(hotkeyWarning)

        // The hotkey is registered by the session controller; it tells us when
        // the combination is already taken so the user isn't left with a
        // shortcut that looks set but does nothing.
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(hotkeyRegistrationFailed),
                                               name: HotkeyManager.registrationFailed,
                                               object: nil)

        // The menu presets can change the grid while this window is open.
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(loadGridSize),
                                               name: Settings.didChange,
                                               object: nil)

        stack.addArrangedSubview(section(L("settings.section.system")))
        stack.addArrangedSubview(checkbox(L("settings.system.loginItem"), action: #selector(loginItemChanged), tag: 6))

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        scroll.documentView = doc

        window.contentView = scroll
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            doc.widthAnchor.constraint(equalTo: scroll.widthAnchor)
        ])
    }

    // MARK: - Row helpers

    private func section(_ title: String) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .bold)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func labeledRow(_ title: String, control: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        // Hug the control: right in LTR, left when the UI is mirrored (e.g. Arabic).
        label.alignment = NSApp.userInterfaceLayoutDirection == .rightToLeft ? .left : .right
        label.widthAnchor.constraint(equalToConstant: 170).isActive = true
        control.translatesAutoresizingMaskIntoConstraints = false
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.spacing = 12
        row.widthAnchor.constraint(equalToConstant: 400).isActive = true
        return row
    }

    private func stepperGroup(_ stepper: NSStepper, _ label: NSTextField) -> NSView {
        label.widthAnchor.constraint(equalToConstant: 40).isActive = true
        let g = NSStackView(views: [label, stepper])
        g.orientation = .horizontal
        g.spacing = 6
        return g
    }

    private func configureSlider(_ slider: NSSlider, min: Double, max: Double, action: Selector) {
        slider.minValue = min
        slider.maxValue = max
        slider.target = self
        slider.action = action
        slider.isContinuous = true
        slider.widthAnchor.constraint(equalToConstant: 200).isActive = true
    }

    private func setupColorWell(_ well: NSColorWell, action: Selector) {
        well.target = self
        well.action = action
        well.widthAnchor.constraint(equalToConstant: 60).isActive = true
        well.heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    private func checkbox(_ title: String, action: Selector, tag: Int) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: self, action: action)
        b.tag = tag
        return b
    }

    // MARK: - Load values

    @objc private func loadGridSize() {
        columnsStepper.integerValue = settings.columns
        columnsLabel.stringValue = "\(settings.columns)"
        rowsStepper.integerValue = settings.rows
        rowsLabel.stringValue = "\(settings.rows)"
    }

    private func loadValues() {
        loadGridSize()
        gutterSlider.doubleValue = Double(settings.gutter)
        marginSlider.doubleValue = Double(settings.margin)
        opacitySlider.doubleValue = Double(settings.backgroundOpacity)
        thresholdSlider.doubleValue = Double(settings.edgeSnapThreshold)
        centerEdgePopup.selectItem(at: settings.centerEdge.rawValue)
        lineColorWell.color = settings.lineColor
        startColorWell.color = settings.gradientStart
        endColorWell.color = settings.gradientEnd
        highlightColorWell.color = settings.highlightColor
        hotkeyRecorder.refreshTitle()
        setCheckbox(tag: 1, settings.showCellNumbers)
        setCheckbox(tag: 2, settings.useVisibleFrame)
        setCheckbox(tag: 3, settings.edgeSnapEnabled)
        setCheckbox(tag: 4, settings.mouseTriggerEnabled)
        setCheckbox(tag: 5, settings.hotkeyEnabled)
        setCheckbox(tag: 6, LoginItem.isEnabled)
        setCheckbox(tag: 7, settings.triggerLeftOption)
        setCheckbox(tag: 8, settings.triggerLeftRight)
        setCheckbox(tag: 9, settings.edgeSnapCorners)
        setCheckbox(tag: 10, settings.liveResize)
    }

    // MARK: - Hotkey feedback

    @objc private func hotkeyRegistrationFailed() {
        showHotkeyWarning(L("hotkey.unavailable"))
    }

    private func showHotkeyWarning(_ text: String?) {
        hotkeyWarning.stringValue = text ?? ""
        hotkeyWarning.isHidden = (text == nil)
    }

    private func setCheckbox(tag: Int, _ on: Bool) {
        if let b = window?.contentView?.viewWithTag(tag) as? NSButton {
            b.state = on ? .on : .off
        }
    }

    // MARK: - Actions

    @objc private func columnsChanged() { settings.columns = columnsStepper.integerValue; columnsLabel.stringValue = "\(settings.columns)" }
    @objc private func rowsChanged() { settings.rows = rowsStepper.integerValue; rowsLabel.stringValue = "\(settings.rows)" }
    @objc private func gutterChanged() { settings.gutter = CGFloat(gutterSlider.doubleValue) }
    @objc private func marginChanged() { settings.margin = CGFloat(marginSlider.doubleValue) }
    @objc private func opacityChanged() { settings.backgroundOpacity = CGFloat(opacitySlider.doubleValue) }
    @objc private func lineColorChanged() { settings.lineColor = lineColorWell.color }
    @objc private func startColorChanged() { settings.gradientStart = startColorWell.color }
    @objc private func endColorChanged() { settings.gradientEnd = endColorWell.color }
    @objc private func highlightColorChanged() { settings.highlightColor = highlightColorWell.color }
    @objc private func cellNumbersChanged(_ s: NSButton) { settings.showCellNumbers = s.state == .on }
    @objc private func visibleFrameChanged(_ s: NSButton) { settings.useVisibleFrame = s.state == .on }
    @objc private func liveResizeChanged(_ s: NSButton) { settings.liveResize = s.state == .on }
    @objc private func edgeSnapChanged(_ s: NSButton) { settings.edgeSnapEnabled = s.state == .on }
    @objc private func thresholdChanged() { settings.edgeSnapThreshold = CGFloat(thresholdSlider.doubleValue) }
    @objc private func cornersChanged(_ s: NSButton) { settings.edgeSnapCorners = s.state == .on }
    @objc private func centerEdgeChanged() { settings.centerEdge = CenterEdge(rawValue: centerEdgePopup.indexOfSelectedItem) ?? .bottom }
    @objc private func mouseTriggerChanged(_ s: NSButton) { settings.mouseTriggerEnabled = s.state == .on }
    @objc private func triggerLeftOptionChanged(_ s: NSButton) { settings.triggerLeftOption = s.state == .on }
    @objc private func triggerLeftRightChanged(_ s: NSButton) { settings.triggerLeftRight = s.state == .on }
    @objc private func hotkeyEnabledChanged(_ s: NSButton) { settings.hotkeyEnabled = s.state == .on }
    @objc private func loginItemChanged(_ s: NSButton) {
        LoginItem.setEnabled(s.state == .on)
        s.state = LoginItem.isEnabled ? .on : .off // it may need the user's approval
    }
}
