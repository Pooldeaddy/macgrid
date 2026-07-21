import AppKit

/// A screen region a dragged window can snap to when its title bar approaches
/// an edge or corner (Aero-Snap style).
enum SnapZone: Equatable {
    case none
    case maximize          // top edge → whole visible frame
    case left              // left edge → left half
    case right             // right edge → right half
    case topLeft, topRight, bottomLeft, bottomRight   // corners → quarters

    /// The target frame in Cocoa (bottom-left) coordinates, based on the
    /// screen's visible frame (so snapped windows clear the menu bar and Dock).
    func cocoaFrame(for screen: NSScreen) -> CGRect {
        let vf = screen.visibleFrame
        let hw = vf.width / 2
        let hh = vf.height / 2
        switch self {
        case .none, .maximize:
            return vf
        case .left:
            return CGRect(x: vf.minX, y: vf.minY, width: hw, height: vf.height)
        case .right:
            return CGRect(x: vf.minX + hw, y: vf.minY, width: hw, height: vf.height)
        case .topLeft:      // Cocoa: the top half has the higher y
            return CGRect(x: vf.minX, y: vf.minY + hh, width: hw, height: hh)
        case .topRight:
            return CGRect(x: vf.minX + hw, y: vf.minY + hh, width: hw, height: hh)
        case .bottomLeft:
            return CGRect(x: vf.minX, y: vf.minY, width: hw, height: hh)
        case .bottomRight:
            return CGRect(x: vf.minX + hw, y: vf.minY, width: hw, height: hh)
        }
    }

    /// Determines the snap zone for a cursor position (Quartz coordinates) on a
    /// screen. `threshold` is the edge proximity in points; corners live at the
    /// ends of each edge.
    static func detect(atQuartz point: CGPoint,
                       screen: NSScreen,
                       threshold t: CGFloat,
                       corners: Bool) -> SnapZone {
        let p = CoordinateSpace.cocoa(fromQuartz: point)
        let f = screen.frame
        let reach = max(100, t * 4) // how far along an edge a corner extends

        let nearLeft = p.x <= f.minX + t
        let nearRight = p.x >= f.maxX - t
        let nearTop = p.y >= f.maxY - t
        let nearBottom = p.y <= f.minY + t

        if nearTop {
            if corners && p.x <= f.minX + reach { return .topLeft }
            if corners && p.x >= f.maxX - reach { return .topRight }
            return .maximize
        }
        if nearLeft {
            if corners && p.y >= f.maxY - reach { return .topLeft }
            if corners && p.y <= f.minY + reach { return .bottomLeft }
            return .left
        }
        if nearRight {
            if corners && p.y >= f.maxY - reach { return .topRight }
            if corners && p.y <= f.minY + reach { return .bottomRight }
            return .right
        }
        _ = nearBottom
        return .none
    }
}
