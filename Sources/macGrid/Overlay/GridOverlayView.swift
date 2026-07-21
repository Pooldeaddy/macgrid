import AppKit

/// Draws the grid, the translucent background gradient and the current
/// selection highlight for one screen.
final class GridOverlayView: NSView {

    var geometry: GridGeometry? {
        didSet { needsDisplay = true }
    }

    /// The two corners of the current selection, or nil when nothing is
    /// being painted yet.
    var selection: (from: Cell, to: Cell)? {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { false } // bottom-left origin, matches geometry

    override func draw(_ dirtyRect: NSRect) {
        guard let geo = geometry else { return }
        let settings = Settings.shared

        // 1. Translucent background over the whole grid area.
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.saveGState()
            let gradient = NSGradient(starting: settings.gradientStart.withAlphaComponent(settings.backgroundOpacity),
                                      ending: settings.gradientEnd.withAlphaComponent(settings.backgroundOpacity))
            gradient?.draw(in: geo.area, angle: -90)
            ctx.restoreGState()
        }

        // 2. Grid lines.
        let line = settings.lineColor
        line.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1

        for c in 0...geo.columns {
            let x = geo.area.minX + CGFloat(c) * geo.cellWidth
            path.move(to: CGPoint(x: x, y: geo.area.minY))
            path.line(to: CGPoint(x: x, y: geo.area.maxY))
        }
        for r in 0...geo.rows {
            let y = geo.area.minY + CGFloat(r) * geo.cellHeight
            path.move(to: CGPoint(x: geo.area.minX, y: y))
            path.line(to: CGPoint(x: geo.area.maxX, y: y))
        }
        path.stroke()

        // 3. Optional cell numbers.
        if settings.showCellNumbers {
            drawCellNumbers(geo)
        }

        // 4. Selection highlight.
        if let sel = selection {
            let rect = geo.selectionFrame(from: sel.from, to: sel.to)
            let fill = settings.highlightColor.withAlphaComponent(0.35)
            fill.setFill()
            let hl = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            hl.fill()
            settings.highlightColor.setStroke()
            hl.lineWidth = 2
            hl.stroke()

            drawSelectionLabel(rect: rect, from: sel.from, to: sel.to)
        }
    }

    private func drawCellNumbers(_ geo: GridGeometry) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: Settings.shared.lineColor.withAlphaComponent(0.6)
        ]
        for r in 0..<geo.rows {
            for c in 0..<geo.columns {
                let frame = geo.cellFrame(Cell(col: c, row: r))
                let s = "\(c),\(r)" as NSString
                s.draw(at: CGPoint(x: frame.minX + 3, y: frame.maxY - 13), withAttributes: attrs)
            }
        }
    }

    private func drawSelectionLabel(rect: CGRect, from: Cell, to: Cell) {
        let cols = abs(to.col - from.col) + 1
        let rows = abs(to.row - from.row) + 1
        let text = "\(cols)×\(rows)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attrs)
        let origin = CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
        // Shadowed pill background for legibility.
        let pill = CGRect(x: origin.x - 8, y: origin.y - 4, width: size.width + 16, height: size.height + 8)
        NSColor.black.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6).fill()
        text.draw(at: origin, withAttributes: attrs)
    }
}
