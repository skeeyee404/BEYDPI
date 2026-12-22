import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let side = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let factor = CGFloat(side) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        let tile = NSBezierPath(roundedRect: NSRect(x: 92,y: 92,width: 840,height: 840), xRadius: 188, yRadius: 188)
        NSGradient(starting: NSColor(red: 0.08,green: 0.13,blue: 0.25,alpha: 1),
                   ending: NSColor(red: 0.12,green: 0.28,blue: 0.45,alpha: 1))!.draw(in: tile, angle: 55)
        for (row, width) in [440, 310, 440].enumerated() {
            let y = CGFloat(299 + row * 213)
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 297,y: y))
            line.line(to: NSPoint(x: CGFloat(297 + width),y: y))
            line.lineWidth = 94
            line.lineCapStyle = .round
            (row == 1 ? NSColor.systemMint : NSColor.white).setStroke()
            line.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
