// Draws the app icon (a stop sign) and writes AppIcon.iconset/ into the given folder.
// Usage: swift Tools/make_icon.swift <output-folder>   then: iconutil -c icns <folder>/AppIcon.iconset
import AppKit

func octagon(center: CGPoint, flatWidth: CGFloat) -> NSBezierPath {
    let radius = flatWidth / 2 / cos(.pi / 8)
    let path = NSBezierPath()
    for i in 0..<8 {
        let angle = .pi / 8 + CGFloat(i) * .pi / 4
        let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        if i == 0 { path.move(to: point) } else { path.line(to: point) }
    }
    path.close()
    return path
}

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    let center = CGPoint(x: 512, y: 520)

    // White sign with a soft drop shadow, red face inset to leave a white rim.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -14)
    shadow.set()
    NSColor.white.setFill()
    octagon(center: center, flatWidth: 880).fill()
    NSGraphicsContext.restoreGraphicsState()

    let face = octagon(center: center, flatWidth: 810)
    NSGradient(
        starting: NSColor(red: 0.90, green: 0.16, blue: 0.14, alpha: 1),
        ending: NSColor(red: 0.74, green: 0.07, blue: 0.08, alpha: 1)
    )!.draw(in: face, angle: -90)

    let text = NSAttributedString(string: "STOP", attributes: [
        .font: NSFont.systemFont(ofSize: 270, weight: .heavy),
        .foregroundColor: NSColor.white,
        .kern: 6,
    ])
    let size = text.size()
    text.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("AppIcon.iconset")
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(pixels: base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(pixels: base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
