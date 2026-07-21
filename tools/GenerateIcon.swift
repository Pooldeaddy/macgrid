import AppKit

// Renders the macGrid app icon at every size needed for an .iconset, with a
// glassy blue→purple body, a grid, and one highlighted (cyan) cell.
// Usage: swift tools/GenerateIcon.swift [outputIconsetDir]

let outDir = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "dist/AppIcon.iconset"

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func makeIcon(size S: CGFloat) -> NSBitmapImageRep {
    let px = Int(S)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: S, height: S)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: S, height: S))

    // Rounded body with macOS-like padding and corner radius.
    let pad = S * 0.085
    let body = CGRect(x: pad, y: pad, width: S - 2 * pad, height: S - 2 * pad)
    let radius = body.width * 0.2237
    let bodyPath = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

    // Background gradient (blue top → purple bottom).
    let bg = NSGradient(colors: [color(0.31, 0.57, 0.98), color(0.47, 0.30, 0.89)])!
    bg.draw(in: bodyPath, angle: -90)

    // Glassy sheen in the top-left.
    cg.saveGState()
    bodyPath.addClip()
    let sheen = NSGradient(colors: [color(1, 1, 1, 0.34), color(1, 1, 1, 0)])!
    sheen.draw(from: CGPoint(x: body.minX, y: body.maxY),
               to: CGPoint(x: body.midX, y: body.midY + body.height * 0.05),
               options: [])
    cg.restoreGState()

    // Grid geometry.
    let gp = body.width * 0.17
    let g = body.insetBy(dx: gp, dy: gp)
    let cols = 3, rows = 3
    let cw = g.width / CGFloat(cols)
    let ch = g.height / CGFloat(rows)

    // Highlighted region: 2nd column, top two rows (a "portrait window").
    let cMin = 1, cMax = 1, rMin = 0, rMax = 1
    let hx = g.minX + CGFloat(cMin) * cw
    let hw = CGFloat(cMax - cMin + 1) * cw
    let hTop = g.maxY - CGFloat(rMin) * ch
    let hh = CGFloat(rMax - rMin + 1) * ch
    let cellRect = CGRect(x: hx, y: hTop - hh, width: hw, height: hh)
        .insetBy(dx: cw * 0.07, dy: ch * 0.07)
    let cellPath = NSBezierPath(roundedRect: cellRect,
                                xRadius: cw * 0.16, yRadius: cw * 0.16)

    // Cell drop shadow (solid fill casts it), then the cyan gradient on top.
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -S * 0.012),
                 blur: S * 0.03,
                 color: color(0, 0, 0, 0.35).cgColor)
    color(0.13, 0.82, 0.93).setFill()
    cellPath.fill()
    cg.restoreGState()

    let cellGrad = NSGradient(colors: [color(0.13, 0.83, 0.94), color(0.22, 0.72, 0.98)])!
    cellGrad.draw(in: cellPath, angle: -90)

    // Glossy top sheen inside the cell.
    cg.saveGState()
    cellPath.addClip()
    let cellSheen = NSGradient(colors: [color(1, 1, 1, 0.42), color(1, 1, 1, 0)])!
    cellSheen.draw(from: CGPoint(x: cellRect.midX, y: cellRect.maxY),
                   to: CGPoint(x: cellRect.midX, y: cellRect.midY),
                   options: [])
    cg.restoreGState()

    // Grid: rounded outer frame + straight inner lines (clipped to the frame),
    // with a subtle raised shadow.
    let lw = max(1, S * 0.013)
    let gridRadius = min(cw, ch) * 0.32
    let outer = NSBezierPath(roundedRect: g, xRadius: gridRadius, yRadius: gridRadius)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -max(1, S * 0.004)),
                 blur: max(1, S * 0.006),
                 color: color(0, 0, 0, 0.28).cgColor)
    color(1, 1, 1, 0.92).setStroke()

    // Inner lines, clipped so nothing pokes out past the rounded corners.
    cg.saveGState()
    outer.addClip()
    let inner = NSBezierPath()
    inner.lineWidth = lw
    inner.lineCapStyle = .round
    for c in 1..<cols {
        let x = g.minX + CGFloat(c) * cw
        inner.move(to: CGPoint(x: x, y: g.minY))
        inner.line(to: CGPoint(x: x, y: g.maxY))
    }
    for r in 1..<rows {
        let y = g.minY + CGFloat(r) * ch
        inner.move(to: CGPoint(x: g.minX, y: y))
        inner.line(to: CGPoint(x: g.maxX, y: y))
    }
    inner.stroke()
    cg.restoreGState()

    // Rounded outer frame.
    outer.lineWidth = lw
    outer.lineJoinStyle = .round
    outer.stroke()
    cg.restoreGState()

    // Hairline inner border for definition.
    color(1, 1, 1, 0.16).setStroke()
    let border = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)
    border.lineWidth = max(1, S * 0.005)
    border.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func write(_ rep: NSBitmapImageRep, to path: String) {
    guard let data = rep.representation(using: .png, properties: [:]) else { return }
    try? data.write(to: URL(fileURLWithPath: path))
}

let fm = FileManager.default
try? fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

// pixel size → iconset file names
let mapping: [(CGFloat, [String])] = [
    (16,  ["icon_16x16.png"]),
    (32,  ["icon_16x16@2x.png", "icon_32x32.png"]),
    (64,  ["icon_32x32@2x.png"]),
    (128, ["icon_128x128.png"]),
    (256, ["icon_128x128@2x.png", "icon_256x256.png"]),
    (512, ["icon_256x256@2x.png", "icon_512x512.png"]),
    (1024,["icon_512x512@2x.png"]),
]

for (size, names) in mapping {
    let rep = makeIcon(size: size)
    for name in names {
        write(rep, to: "\(outDir)/\(name)")
    }
}
print("✅ Iconset written to \(outDir)")
