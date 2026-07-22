import AppKit

/// Which screen edge triggers the "center window" snap. The opposite edge
/// (top/bottom) then triggers maximize.
enum CenterEdge: Int, CaseIterable {
    case bottom = 0
    case top = 1

    var displayName: String {
        switch self {
        case .bottom: return L("centerEdge.bottom")
        case .top: return L("centerEdge.top")
        }
    }
}

/// App-wide preferences, backed by UserDefaults. A `.settingsChanged`
/// notification is posted whenever any value is mutated so that the overlay,
/// the event tap and the hotkey can reconfigure themselves live.
final class Settings {
    static let shared = Settings()

    static let didChange = Notification.Name("macGrid.settingsChanged")

    private let defaults = UserDefaults.standard

    private init() {
        registerDefaults()
    }

    private func registerDefaults() {
        defaults.register(defaults: [
            Keys.columns: 8,
            Keys.rows: 6,
            Keys.gutter: 6.0,
            Keys.margin: 0.0,
            Keys.opacity: 0.35,
            Keys.lineColor: "#FFFFFFCC",
            Keys.gradientStart: "#3B82F6FF",
            Keys.gradientEnd: "#8B5CF6FF",
            Keys.highlightColor: "#22D3EEFF",
            Keys.liveResize: true,
            Keys.snapToEdges: true,
            Keys.edgeSnapThreshold: 22.0,
            Keys.edgeSnapCorners: true,
            Keys.centerEdge: CenterEdge.bottom.rawValue,
            Keys.showCellNumbers: false,
            Keys.useVisibleFrame: true,
            Keys.mouseTriggerEnabled: true,
            Keys.triggerLeftOption: true,
            Keys.triggerLeftRight: true,
            Keys.hotkeyEnabled: true,
            Keys.hotkeyKeyCode: 5,   // 'g'
            Keys.hotkeyModifiers: Int(
                NSEvent.ModifierFlags.control.rawValue |
                NSEvent.ModifierFlags.option.rawValue |
                NSEvent.ModifierFlags.command.rawValue
            ),
            Keys.enabled: true
        ])
    }

    private enum Keys {
        static let columns = "columns"
        static let rows = "rows"
        static let gutter = "gutter"
        static let margin = "margin"
        static let opacity = "opacity"
        static let lineColor = "lineColor"
        static let gradientStart = "gradientStart"
        static let gradientEnd = "gradientEnd"
        static let highlightColor = "highlightColor"
        static let liveResize = "liveResize"
        static let snapToEdges = "snapToEdges"
        static let edgeSnapThreshold = "edgeSnapThreshold"
        static let edgeSnapCorners = "edgeSnapCorners"
        static let centerEdge = "centerEdge"
        static let showCellNumbers = "showCellNumbers"
        static let useVisibleFrame = "useVisibleFrame"
        static let mouseTriggerEnabled = "mouseTriggerEnabled"
        static let triggerLeftOption = "triggerLeftOption"
        static let triggerLeftRight = "triggerLeftRight"
        static let hotkeyEnabled = "hotkeyEnabled"
        static let hotkeyKeyCode = "hotkeyKeyCode"
        static let hotkeyModifiers = "hotkeyModifiers"
        static let enabled = "enabled"
    }

    // MARK: - Change notification

    /// Set to true to batch several mutations into a single notification.
    private var suppressNotifications = false

    func batch(_ block: () -> Void) {
        suppressNotifications = true
        block()
        suppressNotifications = false
        notifyChanged()
    }

    private func notifyChanged() {
        guard !suppressNotifications else { return }
        NotificationCenter.default.post(name: Settings.didChange, object: self)
    }

    // MARK: - Grid dimensions

    var columns: Int {
        get { max(1, defaults.integer(forKey: Keys.columns)) }
        set { defaults.set(max(1, min(newValue, 64)), forKey: Keys.columns); notifyChanged() }
    }

    var rows: Int {
        get { max(1, defaults.integer(forKey: Keys.rows)) }
        set { defaults.set(max(1, min(newValue, 64)), forKey: Keys.rows); notifyChanged() }
    }

    /// Gap between adjacent windows, in points.
    var gutter: CGFloat {
        get { CGFloat(defaults.double(forKey: Keys.gutter)) }
        set { defaults.set(Double(max(0, newValue)), forKey: Keys.gutter); notifyChanged() }
    }

    /// Empty margin around the whole grid, in points.
    var margin: CGFloat {
        get { CGFloat(defaults.double(forKey: Keys.margin)) }
        set { defaults.set(Double(max(0, newValue)), forKey: Keys.margin); notifyChanged() }
    }

    // MARK: - Appearance

    var backgroundOpacity: CGFloat {
        get { CGFloat(defaults.double(forKey: Keys.opacity)) }
        set { defaults.set(Double(min(max(0, newValue), 1)), forKey: Keys.opacity); notifyChanged() }
    }

    var lineColor: NSColor {
        get { NSColor(hex: defaults.string(forKey: Keys.lineColor)) ?? .white }
        set { defaults.set(newValue.hexString, forKey: Keys.lineColor); notifyChanged() }
    }

    var gradientStart: NSColor {
        get { NSColor(hex: defaults.string(forKey: Keys.gradientStart)) ?? .systemBlue }
        set { defaults.set(newValue.hexString, forKey: Keys.gradientStart); notifyChanged() }
    }

    var gradientEnd: NSColor {
        get { NSColor(hex: defaults.string(forKey: Keys.gradientEnd)) ?? .systemPurple }
        set { defaults.set(newValue.hexString, forKey: Keys.gradientEnd); notifyChanged() }
    }

    var highlightColor: NSColor {
        get { NSColor(hex: defaults.string(forKey: Keys.highlightColor)) ?? .systemTeal }
        set { defaults.set(newValue.hexString, forKey: Keys.highlightColor); notifyChanged() }
    }

    var showCellNumbers: Bool {
        get { defaults.bool(forKey: Keys.showCellNumbers) }
        set { defaults.set(newValue, forKey: Keys.showCellNumbers); notifyChanged() }
    }

    // MARK: - Behaviour

    /// Resize the window continuously while dragging (vs. only on release).
    /// Turning this off is smoother for graphics-heavy apps (Photos, Maps).
    var liveResize: Bool {
        get { defaults.bool(forKey: Keys.liveResize) }
        set { defaults.set(newValue, forKey: Keys.liveResize); notifyChanged() }
    }

    /// Master switch for dragging a window to a screen edge/corner to resize it.
    var edgeSnapEnabled: Bool {
        get { defaults.bool(forKey: Keys.snapToEdges) }
        set { defaults.set(newValue, forKey: Keys.snapToEdges); notifyChanged() }
    }

    /// Edge proximity, in points, that activates a snap zone.
    var edgeSnapThreshold: CGFloat {
        get { CGFloat(defaults.double(forKey: Keys.edgeSnapThreshold)) }
        set { defaults.set(Double(min(max(4, newValue), 120)), forKey: Keys.edgeSnapThreshold); notifyChanged() }
    }

    /// Whether the corners snap to quarter-screen (vs. only halves/maximize).
    var edgeSnapCorners: Bool {
        get { defaults.bool(forKey: Keys.edgeSnapCorners) }
        set { defaults.set(newValue, forKey: Keys.edgeSnapCorners); notifyChanged() }
    }

    /// Which edge centers the window (keeping its size); the other maximizes.
    var centerEdge: CenterEdge {
        get { CenterEdge(rawValue: defaults.integer(forKey: Keys.centerEdge)) ?? .bottom }
        set { defaults.set(newValue.rawValue, forKey: Keys.centerEdge); notifyChanged() }
    }

    /// When true, the grid area excludes the menu bar and the Dock.
    var useVisibleFrame: Bool {
        get { defaults.bool(forKey: Keys.useVisibleFrame) }
        set { defaults.set(newValue, forKey: Keys.useVisibleFrame); notifyChanged() }
    }

    /// Master on/off switch for all triggers.
    var enabled: Bool {
        get { defaults.bool(forKey: Keys.enabled) }
        set { defaults.set(newValue, forKey: Keys.enabled); notifyChanged() }
    }

    // MARK: - Mouse trigger

    var mouseTriggerEnabled: Bool {
        get { defaults.bool(forKey: Keys.mouseTriggerEnabled) }
        set { defaults.set(newValue, forKey: Keys.mouseTriggerEnabled); notifyChanged() }
    }

    /// Gesture: left mouse button held together with the ⌥ Option key.
    var triggerLeftOption: Bool {
        get { defaults.bool(forKey: Keys.triggerLeftOption) }
        set { defaults.set(newValue, forKey: Keys.triggerLeftOption); notifyChanged() }
    }

    /// Gesture: left and right mouse buttons pressed together (chord).
    var triggerLeftRight: Bool {
        get { defaults.bool(forKey: Keys.triggerLeftRight) }
        set { defaults.set(newValue, forKey: Keys.triggerLeftRight); notifyChanged() }
    }

    // MARK: - Keyboard hotkey

    var hotkeyEnabled: Bool {
        get { defaults.bool(forKey: Keys.hotkeyEnabled) }
        set { defaults.set(newValue, forKey: Keys.hotkeyEnabled); notifyChanged() }
    }

    var hotkeyKeyCode: UInt16 {
        get { UInt16(defaults.integer(forKey: Keys.hotkeyKeyCode)) }
        set { defaults.set(Int(newValue), forKey: Keys.hotkeyKeyCode); notifyChanged() }
    }

    var hotkeyModifiers: NSEvent.ModifierFlags {
        get { NSEvent.ModifierFlags(rawValue: UInt(bitPattern: defaults.integer(forKey: Keys.hotkeyModifiers))) }
        set { defaults.set(Int(newValue.rawValue), forKey: Keys.hotkeyModifiers); notifyChanged() }
    }
}
