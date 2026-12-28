// Draws the app icon (a yellow note, taped up on black) and writes AppIcon.iconset/ into the given folder.
// Usage: swift Tools/make_icon.swift <output-folder>   then: iconutil -c icns <folder>/AppIcon.iconset
import AppKit
import SwiftUI

let yellow = NSColor(srgbRed: 1, green: 225 / 255, blue: 77 / 255, alpha: 1)

/// The mark, in units where the note is 100 × 80. Small sizes get a bigger note and more tape, or the tape is lost.
struct Mark {
    var share: CGFloat          // width of the mark, as a share of the black tile
    var tape: CGSize
    let noteTilt: CGFloat = -5, tapeTilt: CGFloat = 3   // degrees, clockwise is positive

    static func forPixels(_ pixels: Int) -> Mark {
        switch pixels {
        case ...16: return Mark(share: 0.80, tape: CGSize(width: 42, height: 30))
        case ...32: return Mark(share: 0.74, tape: CGSize(width: 38, height: 22))
        case ...64: return Mark(share: 0.68, tape: CGSize(width: 34, height: 18))
        default: return Mark(share: 0.64, tape: CGSize(width: 32, height: 16))
        }
    }

    /// Both turn around the middle of the note's top edge. y points down.
    private func turned(_ rect: CGRect, by degrees: CGFloat) -> CGPath {
        var t = CGAffineTransform(rotationAngle: degrees * .pi / 180)
        return CGPath(rect: rect, transform: &t)
    }
    var note: CGPath { turned(CGRect(x: -50, y: 0, width: 100, height: 80), by: noteTilt) }
    var strip: CGPath { turned(CGRect(x: -tape.width / 2, y: -tape.height / 2, width: tape.width, height: tape.height), by: tapeTilt) }
}

func render(pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    c.translateBy(x: 0, y: CGFloat(pixels)); c.scaleBy(x: scale, y: -scale)

    // Apple's icon grid: an 824-point tile with continuous corners in the middle of 1024.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    c.addPath(RoundedRectangle(cornerRadius: 185.4, style: .continuous).path(in: tile).cgPath)
    c.setFillColor(NSColor.black.cgColor); c.fillPath()

    let mark = Mark.forPixels(pixels), box = mark.note.boundingBoxOfPath.union(mark.strip.boundingBoxOfPath)
    let k = tile.width * mark.share / box.width
    c.translateBy(x: tile.midX - box.midX * k, y: tile.midY - box.midY * k); c.scaleBy(x: k, y: k)
    c.addPath(mark.note); c.setFillColor(yellow.cgColor); c.fillPath()
    c.addPath(mark.strip); c.setFillColor(NSColor.white.cgColor); c.fillPath()
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("AppIcon.iconset")
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(pixels: base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(pixels: base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
