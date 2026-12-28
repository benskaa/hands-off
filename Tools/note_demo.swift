// Shows the note in and out over a pretend desktop, without the app.
//   swiftc -O -parse-as-library Sources/Paper.swift Tools/note_demo.swift -o build/demo
//   demo <Paper folder> <width> <height> <pixels per point> <font file> <text> <paper r,g,b> <ink r,g,b> <desktop image, or wall, or none> still <out.png> [show|hide seconds]
//   demo ... video <out.mp4>
import AppKit
import Metal
import MetalKit
@main enum Demo {
    static func main() {
        let a = CommandLine.arguments; func rgb(_ s: String) -> F3 { let v = s.split(separator: ",").map { Float($0)! }; return F3(v[0], v[1], v[2]) }
        let dev = MTLCreateSystemDefaultDevice()!, stage = CGSize(width: Double(a[2])!, height: Double(a[3])!), k = Double(a[4])!, W = Int(stage.width * k), H = Int(stage.height * k)
        let s = PaperStage(kit: PaperKit.shared(for: dev, assets: URL(fileURLWithPath: a[1]))!); s.paper = rgb(a[7]); s.ink = rgb(a[8])
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: a[5]) as CFURL, .process, nil)
        let desc = (CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: a[5]) as CFURL) as! [CTFontDescriptor])[0]
        s.kit.write(a[6].replacingOccurrences(of: "\\n", with: "\n"), fontName: CTFontDescriptorCopyAttribute(desc, kCTFontNameAttribute) as! String)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false); d.usage = [.renderTarget, .shaderRead]; d.storageMode = .managed; let t = dev.makeTexture(descriptor: d)!
        let sp = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let desk = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: sp, bitmapInfo: info)!
        if let im = NSImage(contentsOfFile: a[9])?.cgImage(forProposedRect: nil, context: nil, hints: nil) { let z = max(Double(W) / Double(im.width), Double(H) / Double(im.height)); desk.interpolationQuality = .high; desk.draw(im, in: CGRect(x: (Double(W) - Double(im.width) * z) / 2, y: (Double(H) - Double(im.height) * z) / 2, width: Double(im.width) * z, height: Double(im.height) * z)) }
        else if a[9] == "none" {}
        else { desk.setFillColor(CGColor(gray: 0.82, alpha: 1)); desk.fill(CGRect(x: 0, y: 0, width: W, height: H)) }
        if a[9] != "none", a[9] != "wall" { desk.setFillColor(CGColor(gray: 1, alpha: 0.28)); desk.fill(CGRect(x: 0, y: Double(H) - 25 * k, width: Double(W), height: 25 * k)) }
        let under = desk.makeImage()!
        func frame(_ p: [Pose]) -> CGContext {
            let b = s.kit.queue.makeCommandBuffer()!
            if p.isEmpty { let r = MTLRenderPassDescriptor(); r.colorAttachments[0].texture = t; r.colorAttachments[0].loadAction = .clear; r.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0); b.makeRenderCommandEncoder(descriptor: r)!.endEncoding() } else { s.draw(p, into: t, stage: stage, buffer: b) }
            let e = b.makeBlitCommandEncoder()!; e.synchronize(resource: t); e.endEncoding(); b.commit(); b.waitUntilCompleted(); if let e = b.error { print(e) }
            let pic = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: sp, bitmapInfo: info)!; t.getBytes(pic.data!, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0); let note = pic.makeImage()!
            let o = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: sp, bitmapInfo: info)!; let all = CGRect(x: 0, y: 0, width: W, height: H); o.draw(under, in: all); o.draw(note, in: all); return o
        }
        /// Half a frame of open shutter, 8 moments.
        func moments(_ f: (Float) -> Pose, _ t: Float) -> [Pose] { (0..<8).map { f(t + Float($0) / 8 / 120) } }
        let out = Motion.hideLength(height: Float(stage.height) / 70)
        if a[10] == "speed" {  // how long one picture takes to draw, for 1, 2, 4 and 8 moments
            for d in MTLCopyAllDevices() { let s = PaperStage(kit: PaperKit.shared(for: d, assets: URL(fileURLWithPath: a[1]))!); s.kit.write("Test", fontName: "Helvetica")
                let q = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false); q.usage = .renderTarget; q.storageMode = .private; let t = d.makeTexture(descriptor: q)!
                for n in [1, 2, 4, 8] { var gpu = 0.0, cpu = 0.0; for i in 0..<30 { let b = s.kit.queue.makeCommandBuffer()!, c = CACurrentMediaTime(); s.draw((0..<n).map { Motion.hide(0.35 + Float(i) / 60 + Float($0) / 960) }, into: t, stage: stage, buffer: b); cpu += CACurrentMediaTime() - c; b.commit(); b.waitUntilCompleted(); if i > 4 { gpu += b.gpuEndTime - b.gpuStartTime } }
                    print(d.name, n, String(format: "gpu %.1f ms, cpu %.1f ms", gpu / 25 * 1000, cpu / 30 * 1000)) } }; return
        }
        if a[10] == "still" {
            let p = a.count > 12 ? (a[12] == "show" ? moments(Motion.show, Float(a[13])!) : moments(Motion.hide, Float(a[13])!)) : [Pose()]
            try! NSBitmapImageRep(cgImage: frame(p).makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[11])); return
        }
        let ff = Process(), pipe = Pipe(); ff.executableURL = URL(fileURLWithPath: NSHomeDirectory() + "/Tools/ffmpeg/ffmpeg")
        ff.arguments = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(W)x\(H)", "-r", "60", "-i", "-", "-vf", "scale=out_color_matrix=bt709", "-c:v", "libx264", "-crf", "17", "-pix_fmt", "yuv420p", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", a[11]]
        ff.standardInput = pipe; try! ff.run()
        let start: Float = 0.5, hold = start + Motion.showLength + 1.3, end = hold + out
        for i in 0..<Int((end + 0.6) * 60) {
            let t = Float(i) / 60; let p = t < start ? [] : t < start + Motion.showLength ? moments(Motion.show, t - start) : t < hold ? [Pose()] : t < end ? moments(Motion.hide, t - hold) : []
            autoreleasepool { let c = frame(p); withExtendedLifetime(c) { pipe.fileHandleForWriting.write(Data(bytes: c.data!, count: W * H * 4)) } }
        }
        try! pipe.fileHandleForWriting.close(); ff.waitUntilExit()
    }
}
