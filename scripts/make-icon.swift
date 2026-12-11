// Draws the app icon and writes an .iconset folder. Used by build-app.sh.
// usage: swift scripts/make-icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    let inset = 100 * s
    let tile = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
    let body = NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(red: 0.13, green: 0.14, blue: 0.17, alpha: 1),
               ending: NSColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1))!.draw(in: body, angle: -90)

    // Three "folder tabs" stacked like a plugin menu, each with a coloured category stripe.
    let colors: [NSColor] = [
        NSColor(red: 1.00, green: 0.55, blue: 0.10, alpha: 1),
        NSColor(red: 0.30, green: 0.78, blue: 0.55, alpha: 1),
        NSColor(red: 0.35, green: 0.60, blue: 1.00, alpha: 1),
    ]
    for (i, color) in colors.enumerated() {
        let y = tile.maxY - (250 + CGFloat(i) * 190) * s
        let row = NSRect(x: tile.minX + 110 * s, y: y, width: tile.width - 220 * s, height: 140 * s)
        NSColor(white: 1, alpha: 0.09).setFill()
        NSBezierPath(roundedRect: row, xRadius: 34 * s, yRadius: 34 * s).fill()
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: row.minX + 30 * s, y: row.minY + 30 * s, width: 80 * s, height: 80 * s),
                     xRadius: 18 * s, yRadius: 18 * s).fill()
        NSColor(white: 1, alpha: 0.75).setFill()
        let barWidth = [430, 330, 380][i] * s
        NSBezierPath(roundedRect: NSRect(x: row.minX + 150 * s, y: row.midY - 16 * s, width: barWidth, height: 32 * s),
                     xRadius: 16 * s, yRadius: 16 * s).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(base * scale)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(size: px).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
