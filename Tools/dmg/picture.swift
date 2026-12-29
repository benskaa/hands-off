// Draws the picture behind the icons in the disk image, from the same dots as the settings window.
//   picture <repo> <out.png> <scale>                 the background
//   picture <repo> <out.png> <scale> <app> light|dark   the same with the icons on top, to look at without Finder
// The icon places are the same as in settings.py, so change both together.
import AppKit
import CoreText

let args = CommandLine.arguments
let repo = URL(fileURLWithPath: args[1]), scale = CGFloat(Double(args[3])!)
let size = CGSize(width: 660, height: 460)   // the window shows 440, the rest is spare for other title bars
let app = CGPoint(x: 165, y: 258), folder = CGPoint(x: 495, y: 258), icon: CGFloat = 112, labels: CGFloat = 334

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let g = NSGraphicsContext.current!.cgContext
g.scaleBy(x: scale, y: scale)
g.setFillColor(.black); g.fill(CGRect(origin: .zero, size: size))
let up = { (y: CGFloat) in size.height - y }   // everything below is measured from the top

func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ light: CGFloat) {
    g.setFillColor(CGColor(gray: 1, alpha: min(light, 1)))
    g.fillEllipse(in: CGRect(x: x - r, y: up(y) - r, width: r * 2, height: r * 2))
}

// The hand: position, normal and light, 10 bytes each. The fingertip is at 0, 0, 0 and points at the app.
let data = [UInt8](try! Data(contentsOf: repo.appendingPathComponent("Dots/hand.bin")))
func short(_ i: Int) -> CGFloat { CGFloat(Int16(bitPattern: UInt16(data[i]) | UInt16(data[i + 1]) << 8)) / 32767 * 4.2 }
let tip = CGPoint(x: 262, y: 208), zoom: CGFloat = 212
for i in stride(from: 0, to: data.count - 9, by: 10) {
    let near = 2.7 / max(2.7 - short(i + 4), 0.3)
    let x = tip.x + short(i) * near * zoom, y = tip.y - short(i + 2) * near * zoom
    guard x < size.width + 5, y > -5 else { continue }
    let light = CGFloat(data[i + 9]) / 255 * 2, step = CGFloat((i / 10 * 7919) % 100) / 100
    dot(x, y, (0.34 + 0.42 * step) * min(near, 1.4), 0.16 + light * 1.1)
}

// From the app to the folder.
for i in 0..<15 {
    let t = CGFloat(i) / 14
    dot(app.x + 82 + (folder.x - app.x - 164) * t, app.y, 1.5, 0.3 + 0.7 * t)
}

// Finder writes the names in black or white, depending on the Mac. This grey is readable with both.
for (x, w) in [(app.x, CGFloat(104)), (folder.x, 104)] {
    g.setFillColor(CGColor(srgbRed: 0.463, green: 0.463, blue: 0.463, alpha: 1))
    g.addPath(CGPath(roundedRect: CGRect(x: x - w / 2, y: up(labels + 10), width: w, height: 20), cornerWidth: 10, cornerHeight: 10, transform: nil)); g.fillPath()
}

let face = (CTFontManagerCreateFontDescriptorsFromURL(repo.appendingPathComponent("Fonts/OverusedGrotesk.ttf") as CFURL) as! [CTFontDescriptor])[0]
func write(_ s: String, _ size: CGFloat, _ gray: CGFloat, x: CGFloat, base: CGFloat, centred: Bool = false) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
        .font: CTFontCreateWithFontDescriptor(face, size, nil), .kern: size > 20 ? -size * 0.03 : 0, .foregroundColor: NSColor(white: gray, alpha: 1)]))
    g.textPosition = CGPoint(x: centred ? x - CTLineGetTypographicBounds(line, nil, nil, nil) / 2 : x, y: up(base))
    CTLineDraw(line, g)
}
write("Hands on.", 36, 1, x: 36, base: 62)
write("Just this once.", 36, 1, x: 36, base: 99)
write("macOS stops it the first time you open it. Click Done, then go to", 13, 0.68, x: size.width / 2, base: 388, centred: true)
write("System Settings → Privacy & Security → Open Anyway.", 13, 0.68, x: size.width / 2, base: 406, centred: true)

if args.count > 5 {
    for (path, at, name) in [(args[4], app, "Hands Off"), ("/Applications", folder, "Applications")] {
        let picture = NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).path)
        picture.draw(in: CGRect(x: at.x - icon / 2, y: up(at.y) - icon / 2, width: icon, height: icon))
        let text = NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: args[5] == "dark" ? NSColor.white : .black])
        text.draw(at: CGPoint(x: at.x - text.size().width / 2, y: up(labels) - text.size().height / 2))
    }
}
NSGraphicsContext.current!.flushGraphics()
rep.size = size
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
