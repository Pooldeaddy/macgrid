import AppKit

/// Conversions between the two coordinate systems macOS mixes:
///
/// - **Cocoa**: origin at the bottom-left of the primary screen, y grows up.
///   Used by `NSScreen`, `NSWindow`, `NSView`.
/// - **Quartz**: origin at the top-left of the primary screen, y grows down.
///   Used by `CGEvent` locations and by the Accessibility API
///   (`kAXPositionAttribute` / `kAXSizeAttribute`).
enum CoordinateSpace {

    /// Height of the primary display (the one whose origin is (0,0)).
    /// This is the reference used to flip y between the two systems.
    static var primaryHeight: CGFloat {
        let primary = NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.main
        return primary?.frame.height ?? 0
    }

    /// Cocoa (bottom-left) point → Quartz (top-left) point.
    static func quartz(fromCocoa point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    /// Quartz (top-left) point → Cocoa (bottom-left) point.
    static func cocoa(fromQuartz point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    /// Cocoa (bottom-left) rect → Quartz (top-left) rect.
    static func quartz(fromCocoa rect: CGRect) -> CGRect {
        CGRect(x: rect.minX,
               y: primaryHeight - rect.maxY,
               width: rect.width,
               height: rect.height)
    }

    /// Quartz (top-left) rect → Cocoa (bottom-left) rect.
    static func cocoa(fromQuartz rect: CGRect) -> CGRect {
        CGRect(x: rect.minX,
               y: primaryHeight - rect.maxY,
               width: rect.width,
               height: rect.height)
    }

    /// The screen that contains a Quartz (top-left) point, if any.
    static func screen(forQuartzPoint point: CGPoint) -> NSScreen? {
        let cocoaPoint = cocoa(fromQuartz: point)
        return NSScreen.screens.first { $0.frame.contains(cocoaPoint) }
            ?? NSScreen.screens.first { NSMouseInRect(cocoaPoint, $0.frame, false) }
    }
}
