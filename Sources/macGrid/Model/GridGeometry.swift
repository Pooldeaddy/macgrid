import AppKit

/// A grid cell addressed by column and row, where row 0 is the **top** row
/// (matching the visual/WindowGrid convention).
struct Cell: Equatable {
    var col: Int
    var row: Int
}

/// Grid math for a single screen, expressed in that screen's overlay-window
/// **local** coordinates (bottom-left origin, unscaled — the overlay window's
/// frame equals the screen's frame).
struct GridGeometry {
    let screen: NSScreen
    let columns: Int
    let rows: Int
    let gutter: CGFloat
    /// The griddable region in local coordinates (already inset by the margin
    /// and, optionally, excluding the menu bar / Dock).
    let area: CGRect

    var cellWidth: CGFloat { area.width / CGFloat(columns) }
    var cellHeight: CGFloat { area.height / CGFloat(rows) }

    static func make(for screen: NSScreen, settings: Settings = .shared) -> GridGeometry {
        let base = settings.useVisibleFrame ? screen.visibleFrame : screen.frame
        // Convert the global Cocoa base rect into the overlay window's local space.
        var local = CGRect(x: base.minX - screen.frame.minX,
                           y: base.minY - screen.frame.minY,
                           width: base.width,
                           height: base.height)
        local = local.insetBy(dx: settings.margin, dy: settings.margin)
        return GridGeometry(screen: screen,
                            columns: settings.columns,
                            rows: settings.rows,
                            gutter: settings.gutter,
                            area: local)
    }

    /// Local (bottom-left) point → cell, clamped to the grid bounds.
    func cell(atLocalPoint p: CGPoint) -> Cell {
        let colF = (p.x - area.minX) / cellWidth
        // Rows count from the top, but local y grows upward.
        let rowF = (area.maxY - p.y) / cellHeight
        let col = clamp(Int(floor(colF)), 0, columns - 1)
        let row = clamp(Int(floor(rowF)), 0, rows - 1)
        return Cell(col: col, row: row)
    }

    /// Frame of a single cell in local coordinates (no gutter applied).
    func cellFrame(_ cell: Cell) -> CGRect {
        let x = area.minX + CGFloat(cell.col) * cellWidth
        let top = area.maxY - CGFloat(cell.row) * cellHeight
        return CGRect(x: x, y: top - cellHeight, width: cellWidth, height: cellHeight)
    }

    /// Bounding rect (local coords) covering every cell between two corners,
    /// inset by half the gutter on each side so that adjacent windows leave a
    /// visible gap.
    func selectionFrame(from a: Cell, to b: Cell) -> CGRect {
        let colMin = min(a.col, b.col)
        let colMax = max(a.col, b.col)
        let rowMin = min(a.row, b.row)
        let rowMax = max(a.row, b.row)

        let x = area.minX + CGFloat(colMin) * cellWidth
        let width = CGFloat(colMax - colMin + 1) * cellWidth
        let top = area.maxY - CGFloat(rowMin) * cellHeight
        let height = CGFloat(rowMax - rowMin + 1) * cellHeight
        let rect = CGRect(x: x, y: top - height, width: width, height: height)
        // A dense grid with a wide gutter would inset past the centre, which turns
        // the rect into CGRect.null (infinite origin): always leave something.
        return rect.insetBy(dx: min(gutter / 2, max(0, (rect.width - 1) / 2)),
                            dy: min(gutter / 2, max(0, (rect.height - 1) / 2)))
    }

    private func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int {
        min(max(v, lo), hi)
    }
}
