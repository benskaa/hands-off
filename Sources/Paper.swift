// The paper note as a live 3D sheet. Light, grain and resting shape come from Tools/paper.py (Blender);
// this file bends the sheet, keeps the light right while it moves, and puts the text on as ink.
import AppKit
import Metal
import MetalPerformanceShaders
import simd

typealias F2 = SIMD2<Float>
typealias F3 = SIMD3<Float>

// MARK: - Where everything is at one moment

/// Units: the sheet is 10 wide and 8 high, 70 points to a unit. (0, 0, 0) is the middle of its top edge; y goes up, z comes towards you.
struct Pose {
    /// How much of the sheet hangs free; the rest is rolled up. 8 is all of it.
    var unrolled: Float = 8
    /// Extra bend, strongest at the bottom. Positive comes towards you.
    var flick: Float = 0
    /// The same bend everywhere, from the air under a falling sheet.
    var billow: Float = 0
    /// How much of the resting shape (curled corner, small waves) shows.
    var settled: Float = 1
    var tilt: Float = 5 * .pi / 180
    /// Turns around the middle of the sheet, once it has let go.
    var pitch: Float = 0, yaw: Float = 0, spin: Float = 0
    var move = F3(0, 0, 0)
    /// How far the tape is peeled off, from its left end. 0 is stuck, 1 is off.
    var peel: Float = 0
    var tapeMove = F3(0, 0, 0), tapeSpin: Float = 0
    var tapeVisible = true
    /// 1 uses the shadow from Blender, 0 the one drawn live.
    var restingShadow: Float = 1
}

extension Pose {
    /// Somewhere between two poses: 0 is `a`, 1 is `b`. Only for a sheet that still hangs.
    static func mix(_ a: Pose, _ b: Pose, _ k: Float) -> Pose {
        func m(_ x: Float, _ y: Float) -> Float { x + (y - x) * k }
        var p = b
        p.unrolled = m(a.unrolled, b.unrolled); p.flick = m(a.flick, b.flick); p.settled = m(a.settled, b.settled)
        p.tilt = m(a.tilt, b.tilt); p.move = a.move + (b.move - a.move) * k; p.restingShadow = m(a.restingShadow, b.restingShadow)
        return p
    }
}

func ease(_ t: Float, _ a: Float, _ b: Float) -> Float { let k = min(max((t - a) / (b - a), 0), 1); return k * k * (3 - 2 * k) }

enum Motion {
    static let showLength: Float = 1.7
    /// When the roll has dropped all the way open.
    static let landed: Float = 0.60
    /// Slides in rolled up, the roll drops open, the end flicks out and settles.
    static func show(_ t: Float) -> Pose {
        var p = Pose()
        let slide = min(max(t / 0.20, 0), 1), open: Float = 0.14
        p.move.y = 2.6 * powf(1 - slide, 3)
        let fall = max(0, t - open) / (landed - open)
        p.unrolled = min(8, 0.75 + 7.25 * fall * fall)
        let after = max(0, t - landed)
        p.flick = 0.30 * exp(-4.2 * after) * sin(12.5 * after)
        p.settled = ease(t, landed - 0.12, landed + 0.55)
        p.restingShadow = ease(t, landed + 0.35, landed + 0.95)
        let swing = max(0, t - 0.2)
        p.tilt += 2.6 * .pi / 180 * exp(-3.4 * swing) * sin(8.5 * swing)
        return p
    }

    static let ripped: Float = 0.30, gravity: Float = 44
    static func hideLength(height: Float) -> Float { ripped + sqrt(2 * (height + 2) / gravity) }
    /// The tape is torn off from left to right, the sheet hangs in the last corner for a moment, then it drops.
    static func hide(_ t: Float) -> Pose {
        var p = Pose()
        let k = min(max(t / ripped, 0), 1)
        p.peel = k * k * (1.6 - 0.6 * k)
        let off = max(0, t - ripped + 0.03)
        p.tapeMove = F3(11 * off - 4 * off * off, 5.5 * off - 0.5 * gravity * off * off, 4 * (1 - exp(-4 * off)))   // flicks off to the right and drops too
        p.tapeSpin = -7 * off
        // pulled along, and turning around the corner that still holds
        let hang = ease(t, 0.08, ripped)
        p.tilt += 0.045 * hang * hang
        p.move = F3(0.10, 0.10, 0.30) * hang
        p.restingShadow = 1 - ease(t, 0.06, ripped)
        let f = max(0, t - ripped)
        p.move += F3(-0.9 * sin(3.2 * f) * min(1, f * 3), -0.5 * gravity * f * f, 1.9 * (1 - exp(-3 * f)))
        let loose = 1 - exp(-7 * f)
        p.pitch = -0.62 * loose * sin(6.2 * f + 0.25)
        p.yaw = 0.30 * loose * sin(4.6 * f)
        p.spin = 0.55 * f * loose
        p.billow = 0.13 * loose * cos(5.0 * f)
        return p
    }
}

// MARK: - Kit

/// What every screen on the same graphics card shares: the programs, the pictures from Blender and the text.
final class PaperKit {
    let device: MTLDevice, queue: MTLCommandQueue
    fileprivate let sheetPipe, tapePipe, shadowPipe, castPipe, addPipe: MTLRenderPipelineState, depth, noDepth: MTLDepthStencilState
    fileprivate let light, tapeTex, restShadow: MTLTexture
    fileprivate var inkTex: MTLTexture?
    fileprivate let sheetIndex, tapeIndex: MTLBuffer
    fileprivate let rest: [F3], flat: [F2], restLit: [Float], tapeRest: [F3]
    static let cols = 61, rows = 145, tapeCols = 41, tapeRows = 13
    /// Seconds of drawing per million pixels. A guess first, then what the last frames took.
    var cost: Double
    private var written = ""

    private static var kits: [UInt64: PaperKit?] = [:]   // nil: tried, does not work
    private static let lock = NSLock()

    /// Reads the files and prepares the graphics card, once. That takes a moment, so the app does it in the background when it starts.
    static func shared(for device: MTLDevice, assets: URL) -> PaperKit? {
        lock.lock(); defer { lock.unlock() }
        if let kit = kits[device.registryID] { return kit }
        do { let kit = try PaperKit(device: device, assets: assets); kits[device.registryID] = kit; return kit }
        catch { kits[device.registryID] = .some(nil); NSLog("Hands Off: no 3D note, %@", String(describing: error)); return nil }
    }

    private struct Missing: Error { let what: String }

    private init(device: MTLDevice, assets: URL) throws {
        func need<T>(_ value: T?, _ what: String) throws -> T { guard let value else { throw Missing(what: what) }; return value }
        self.device = device; queue = try need(device.makeCommandQueue(), "queue")
        cost = device.isLowPower && !device.hasUnifiedMemory || device.name.contains("Intel") ? 0.008 : 0.001
        let lib = try device.makeLibrary(source: shaders, options: nil)
        func pipe(_ v: String, _ f: String, _ px: MTLPixelFormat, samples: Int = 1, blend: Bool = true, depth: Bool = false, max: Bool = false, add: Bool = false) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = lib.makeFunction(name: f); d.rasterSampleCount = samples
            let c = d.colorAttachments[0]!; c.pixelFormat = px; c.isBlendingEnabled = blend; c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
            c.destinationRGBBlendFactor = max || add ? .one : .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = max || add ? .one : .oneMinusSourceAlpha
            if max { c.rgbBlendOperation = .max; c.alphaBlendOperation = .max }
            if depth { d.depthAttachmentPixelFormat = .depth32Float }
            return try device.makeRenderPipelineState(descriptor: d)
        }
        sheetPipe = try pipe("sheetV", "sheetF", .rgba16Float, samples: 4, depth: true); tapePipe = try pipe("tapeV", "tapeF", .rgba16Float, samples: 4, depth: true)
        shadowPipe = try pipe("quadV", "shadowF", .rgba16Float, samples: 4, depth: true); castPipe = try pipe("castV", "castF", .rg16Float, max: true); addPipe = try pipe("quadV", "copyF", .bgra8Unorm, add: true)
        let dd = MTLDepthStencilDescriptor(); dd.depthCompareFunction = .lessEqual; dd.isDepthWriteEnabled = true; depth = try need(device.makeDepthStencilState(descriptor: dd), "depth")
        dd.depthCompareFunction = .always; dd.isDepthWriteEnabled = false; noDepth = try need(device.makeDepthStencilState(descriptor: dd), "depth")

        /// The numbers in the file as they are, without any colour management.
        func texture(_ name: String) throws -> MTLTexture {
            let source = CGImageSourceCreateWithURL(assets.appendingPathComponent(name + ".png") as CFURL, nil)
            let image = try need(source.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }, name)
            let data = try need(image.dataProvider?.data as Data?, name)
            let w = image.width, h = image.height, from = image.bitsPerPixel / 8, to = from == 1 ? 1 : 4
            guard image.bitsPerComponent == 8, data.count >= image.bytesPerRow * (h - 1) + w * from else { throw Missing(what: name) }
            var px = [UInt8](repeating: 255, count: w * h * to)
            data.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                for y in 0..<h { for x in 0..<w { for c in 0..<min(from, to) { px[(y * w + x) * to + c] = b[y * image.bytesPerRow + x * from + c] } } }
            }
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: to == 1 ? .r8Unorm : .rgba8Unorm, width: w, height: h, mipmapped: false); d.usage = .shaderRead
            let t = try need(device.makeTexture(descriptor: d), name); t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * to); return t
        }
        light = try texture("light"); tapeTex = try texture("tape"); restShadow = try texture("shadow")

        // the resting shape, with three times as many rows so that a tight roll stays round
        let v = try Data(contentsOf: assets.appendingPathComponent("shape.bin")).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        guard v.count == (61 * 49 + 41 * 13) * 3 else { throw Missing(what: "shape") }
        let points = (0..<v.count / 3).map { F3(v[$0 * 3], v[$0 * 3 + 1], v[$0 * 3 + 2]) }
        var rest = [F3](), flat = [F2]()
        for j in 0..<Self.rows { let y = Float(j) / 3, a = min(Int(y), 47), f = y - Float(a); for i in 0..<Self.cols { rest.append(points[a * 61 + i] * (1 - f) + points[(a + 1) * 61 + i] * f); flat.append(F2((Float(i) / 60 - 0.5) * 10, Float(j) / 144 * 8)) } }
        self.rest = rest; self.flat = flat; tapeRest = Array(points[(61 * 49)...])
        restLit = PaperStage.normals(rest.map { PaperStage.turn($0, 5 * .pi / 180) }, Self.cols, Self.rows).map(PaperStage.lit)
        func index(_ c: Int, _ r: Int) throws -> MTLBuffer {
            var i = [UInt32](); for y in 0..<r - 1 { for x in 0..<c - 1 { let a = UInt32(y * c + x), b = a + 1, d = a + UInt32(c), e = d + 1; i += [a, d, b, b, d, e] } }
            return try need(device.makeBuffer(bytes: i, length: i.count * 4), "index")
        }
        sheetIndex = try index(Self.cols, Self.rows); tapeIndex = try index(Self.tapeCols, Self.tapeRows)
    }

    /// Write the text on the sheet. Only the shape of the letters; the shader makes it ink.
    func write(_ text: String, fontName: String) {
        guard written != fontName + text || inkTex == nil else { return }
        let s = 3, w = 700 * s, h = 560 * s
        guard let c = Lettering.draw(text, fontName: fontName, scale: s) else { return }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: true); d.usage = [.shaderRead, .renderTarget]
        guard let t = device.makeTexture(descriptor: d), let b = queue.makeCommandBuffer(), let e = b.makeBlitCommandEncoder() else { return }
        withExtendedLifetime(c) { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: c.data!, bytesPerRow: c.bytesPerRow) }
        e.generateMipmaps(for: t); e.endEncoding(); b.commit(); inkTex = t; written = fontName + text
    }
}

// MARK: - Lettering

enum Lettering {
    /// White letters on black, the size of the sheet times `scale`, as big as the paper has room for.
    static func draw(_ text: String, fontName: String, scale: Int) -> CGContext? {
        let w = 700 * scale, h = 560 * scale
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let (words, size) = fit(text, fontName: fontName)
        c.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        words.draw(with: CGRect(x: 350 - room.width / 2, y: 268 - size.height / 2, width: room.width, height: size.height), options: .usesLineFragmentOrigin)
        NSGraphicsContext.restoreGraphicsState()
        return c
    }

    private static let room = CGSize(width: 590, height: 400), largest: CGFloat = 170, smallest: CGFloat = 12

    private static func fit(_ text: String, fontName: String) -> (NSAttributedString, CGSize) {
        let style = NSMutableParagraphStyle(); style.alignment = .center; style.lineHeightMultiple = 0.86
        func words(_ text: String, _ size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: NSFont(name: fontName, size: size) ?? .systemFont(ofSize: size), .paragraphStyle: style, .foregroundColor: NSColor.white])
        }
        func box(_ text: String, _ size: CGFloat, _ width: CGFloat) -> CGSize {
            words(text, size).boundingRect(with: CGSize(width: width, height: 100_000), options: .usesLineFragmentOrigin).size
        }
        /// The largest size that passes, by halving the gap.
        func search(_ fits: (CGFloat) -> Bool) -> CGFloat {
            var low = smallest, high = largest
            if fits(high) { return high }
            while high - low > 1 { let mid = (low + high) / 2; if fits(mid) { low = mid } else { high = mid } }
            return low
        }
        let longest = text.components(separatedBy: .whitespacesAndNewlines).max { $0.count < $1.count } ?? ""
        let asWritten = search { let b = box(text, $0, 100_000); return b.width <= room.width - 10 && b.height <= room.height }
        let wrapped = search { box(longest, $0, 100_000).width <= room.width - 10 && box(text, $0, room.width - 10).height <= room.height }
        // Keep the line breaks the user made, unless a few more make the letters a lot bigger.
        let size = wrapped > asWritten * 1.5 ? wrapped : asWritten
        return (words(text, size), box(text, size, room.width))
    }
}

// MARK: - Stage

/// Draws the note into any texture. One per screen, because each has its own size.
final class PaperStage {
    struct Vertex { var p: F3; var n: F3; var uv: F2; var rest: Float; var shade: Float }
    struct Uniforms { var stage: F2; var paper: F3; var ink: F3; var resting: Float; var weight: Float; var stain: Float }

    let kit: PaperKit
    /// 1 puts a coffee ring on the paper.
    var stain: Float = 0
    var paper = F3(1, 0.882, 0.302), ink = F3(0.10, 0.10, 0.12)   // sRGB
    private let cols = PaperKit.cols, rows = PaperKit.rows, tc = PaperKit.tapeCols, tr = PaperKit.tapeRows
    private var size = (0, 0), msaa, z, single, cast: MTLTexture?, blurs = [MTLTexture]()

    init(kit: PaperKit) { self.kit = kit }

    /// Give the big pictures back when nothing moves.
    func rest() { size = (0, 0); msaa = nil; z = nil; single = nil; cast = nil; blurs = [] }

    // MARK: Shape

    static func turn(_ p: F3, _ a: Float) -> F3 { F3(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a), p.z) }
    static func normals(_ p: [F3], _ c: Int, _ r: Int) -> [F3] {
        var n = [F3](repeating: F3(0, 0, 1), count: p.count)
        for j in 0..<r { for i in 0..<c {
            let x = p[j * c + min(i + 1, c - 1)] - p[j * c + max(i - 1, 0)], y = p[max(j - 1, 0) * c + i] - p[min(j + 1, r - 1) * c + i]
            let k = cross(x, y); n[j * c + i] = length(k) > 1e-9 ? normalize(k) : F3(0, 0, 1)
        } }
        return n
    }

    private func bend(_ q: Pose) -> [Vertex] {
        var pts = [F3](); pts.reserveCapacity(rows * cols); var shade = [Float](repeating: 1, count: rows)
        let dt = 8 / Float(rows - 1), rolled = q.unrolled < 7.99
        var y: Float = 0, z: Float = 0.02, a: Float = 0
        for j in 0..<rows {
            let t = Float(j) * dt
            if j > 0 {
                let m = t - dt / 2; var k = q.billow + q.flick * (m / 8) * (m / 8) * 1.6
                if rolled { let on = ease(m, q.unrolled - 0.12, q.unrolled + 0.12); k = k * (1 - on) + on / sqrt(0.075 + 0.05 * (8 - m) / .pi) }
                a += k * dt / 2; y -= cos(a) * dt; z += sin(a) * dt; a += k * dt / 2
                if !rolled && q.peel == 0 && z < 0.02 { z = 0.02 }
            }
            if rolled && t < q.unrolled { shade[j] = 1 - 0.45 * exp(-(q.unrolled - t) / 0.4) }
            for i in 0..<cols {
                let r = kit.rest[j * cols + i], f = kit.flat[j * cols + i]
                let up = r.z * q.settled, along = (r.y + t) * q.settled, x = f.x + (r.x - f.x) * q.settled
                pts.append(F3(x, y + sin(a) * up + cos(a) * along, z + cos(a) * up - sin(a) * along))
            }
        }
        // turn around the top while it hangs, around the middle when it falls
        let c = F3(0, -4, 0.4), rot = simd_quatf(angle: q.spin, axis: F3(0, 0, 1)) * simd_quatf(angle: q.yaw, axis: F3(0, 1, 0)) * simd_quatf(angle: q.pitch, axis: F3(1, 0, 0))
        let free = q.pitch != 0 || q.yaw != 0 || q.spin != 0
        for i in pts.indices { if free { pts[i] = rot.act(pts[i] - c) + c }; pts[i] = Self.turn(pts[i], q.tilt) + q.move }
        let n = Self.normals(pts, cols, rows)
        return pts.indices.map { Vertex(p: pts[$0], n: n[$0], uv: F2(kit.flat[$0].x / 10 + 0.5, kit.flat[$0].y / 8), rest: kit.restLit[$0], shade: shade[$0 / cols]) }
    }

    private func bendTape(_ q: Pose) -> [Vertex] {
        var pts = kit.tapeRest
        let held = Self.turn(F3(0, 0, 0), 0) + (q.peel > 0 ? F3(0, 0, 0) : F3(0, q.move.y, 0))
        if q.peel > 0 {
            // from the end that still sticks towards the end that is pulled: flat, a tight bend, then straight out
            let edge = -1.55 + 3.1 * q.peel + 0.001, r: Float = 0.30, turn: Float = 2.6
            for i in pts.indices {
                let p = pts[i]; let s = edge - p.x; guard s > 0 else { continue }
                let bent = min(s, r * turn), th = bent / r, over = s - bent
                let x = edge - r * sin(th) - over * cos(th), up = r * (1 - cos(th)) + over * sin(th)
                pts[i] = F3(x, p.y - up * 0.22, p.z + up)
            }
        }
        let c = F3(0.8, 0.2, 0.5), roll = simd_quatf(angle: q.tapeSpin, axis: normalize(F3(0.5, 0.6, 1)))
        for i in pts.indices { var p = pts[i]; if q.tapeSpin != 0 { p = roll.act(p - c) + c }; pts[i] = Self.turn(p, -3 * .pi / 180) + held + (q.peel > 0 ? q.tapeMove : F3(0, 0, 0)) + F3(0, 0, 0.004) }
        let n = Self.normals(pts, tc, tr)
        return pts.indices.map { let i = $0 % tc, j = $0 / tc; return Vertex(p: pts[$0], n: n[$0], uv: F2(Float(i) / Float(tc - 1), Float(j) / Float(tr - 1)), rest: Self.lit(F3(0, 0, 1)), shade: 1) }
    }

    /// The light of the Blender scene: the room, the window on the left and the lamp on the right. Same sums as in the shader.
    static func lit(_ n: F3) -> Float {
        func side(_ n: F3) -> Float { 0.70 + 0.55 * max(n.z, 0) + 3.88 * max(0, dot(n, F3(-0.4356, 0.5324, 0.7260))) + 0.56 * max(0, dot(n, F3(0.7036, 0.1005, 0.7036))) }
        return (0.84 * side(n) + 0.16 * side(-n)) / 4.0
    }

    // MARK: Drawing

    private var device: MTLDevice { kit.device }

    private func prepare(_ w: Int, _ h: Int, _ stage: F2) {
        guard size != (w, h) else { return }; size = (w, h)
        func make(_ f: MTLPixelFormat, _ w: Int, _ h: Int, samples: Int = 1, write: Bool = false) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false); d.storageMode = .private; d.usage = write ? [.renderTarget, .shaderRead, .shaderWrite] : [.renderTarget, .shaderRead]
            if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples; d.usage = .renderTarget }; return device.makeTexture(descriptor: d)!
        }
        msaa = make(.rgba16Float, w, h, samples: 4); z = make(.depth32Float, w, h, samples: 4); single = make(.rgba16Float, w, h)
        let sw = Int(stage.x / 2), sh = Int(stage.y / 2); cast = make(.rg16Float, sw, sh, write: true); blurs = (0..<3).map { _ in make(.rg16Float, sw, sh, write: true) }
    }

    /// Draw several moments on top of each other: that is motion blur.
    func draw(_ poses: [Pose], into target: MTLTexture, stage: CGSize, buffer: MTLCommandBuffer) {
        let st = F2(Float(stage.width), Float(stage.height)); prepare(target.width, target.height, st)
        for (k, q) in poses.enumerated() {
            var u = Uniforms(stage: st, paper: Self.linear(paper), ink: Self.linear(ink), resting: q.restingShadow, weight: 1 / Float(poses.count), stain: stain)
            let us = MemoryLayout<Uniforms>.stride, sv = bend(q), tv = bendTape(q)
            let sb = device.makeBuffer(bytes: sv, length: sv.count * MemoryLayout<Vertex>.stride)!, tb = device.makeBuffer(bytes: tv, length: tv.count * MemoryLayout<Vertex>.stride)!
            func pass(_ t: MTLTexture, clear: Bool, _ f: (MTLRenderPassDescriptor) -> Void = { _ in }) -> MTLRenderCommandEncoder {
                let d = MTLRenderPassDescriptor(); d.colorAttachments[0].texture = t; d.colorAttachments[0].loadAction = clear ? .clear : .load; d.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0); d.colorAttachments[0].storeAction = .store
                f(d); return buffer.makeRenderCommandEncoder(descriptor: d)!
            }
            if q.restingShadow < 1 {
                let e = pass(cast!, clear: true); e.setRenderPipelineState(kit.castPipe); e.setVertexBytes(&u, length: us, index: 1)
                e.setVertexBuffer(sb, offset: 0, index: 0); e.drawIndexedPrimitives(type: .triangle, indexCount: kit.sheetIndex.length / 4, indexType: .uint32, indexBuffer: kit.sheetIndex, indexBufferOffset: 0)
                if q.tapeVisible { e.setVertexBuffer(tb, offset: 0, index: 0); e.drawIndexedPrimitives(type: .triangle, indexCount: kit.tapeIndex.length / 4, indexType: .uint32, indexBuffer: kit.tapeIndex, indexBufferOffset: 0) }
                e.endEncoding()
                for (i, s) in [Float(1.2), 5, 16].enumerated() { MPSImageGaussianBlur(device: device, sigma: s).encode(commandBuffer: buffer, sourceTexture: cast!, destinationTexture: blurs[i]) }
            }
            let e = pass(msaa!, clear: true) { d in
                d.colorAttachments[0].resolveTexture = self.single; d.colorAttachments[0].storeAction = .multisampleResolve
                d.depthAttachment.texture = self.z; d.depthAttachment.loadAction = .clear; d.depthAttachment.clearDepth = 1; d.depthAttachment.storeAction = .dontCare
            }
            e.setVertexBytes(&u, length: us, index: 1); e.setFragmentBytes(&u, length: us, index: 0)
            e.setDepthStencilState(kit.noDepth); e.setRenderPipelineState(kit.shadowPipe); e.setFragmentTexture(kit.restShadow, index: 0); for i in 0..<3 { e.setFragmentTexture(blurs[i], index: 1 + i) }
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.setDepthStencilState(kit.depth); e.setRenderPipelineState(kit.sheetPipe); e.setFragmentTexture(kit.light, index: 0); e.setFragmentTexture(kit.inkTex, index: 1); e.setVertexBuffer(sb, offset: 0, index: 0)
            e.drawIndexedPrimitives(type: .triangle, indexCount: kit.sheetIndex.length / 4, indexType: .uint32, indexBuffer: kit.sheetIndex, indexBufferOffset: 0)
            if q.tapeVisible { e.setRenderPipelineState(kit.tapePipe); e.setFragmentTexture(kit.tapeTex, index: 0); e.setVertexBuffer(tb, offset: 0, index: 0); e.drawIndexedPrimitives(type: .triangle, indexCount: kit.tapeIndex.length / 4, indexType: .uint32, indexBuffer: kit.tapeIndex, indexBufferOffset: 0) }
            e.endEncoding()
            let o = pass(target, clear: k == 0); o.setRenderPipelineState(kit.addPipe); o.setFragmentBytes(&u, length: us, index: 0); o.setFragmentTexture(single, index: 0); o.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); o.endEncoding()
        }
    }

    private static func linear(_ c: F3) -> F3 { func f(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }; return F3(f(c.x), f(c.y), f(c.z)) }
}

// MARK: - Shaders

private let shaders = """
#include <metal_stdlib>
using namespace metal;
struct Vertex { float3 p; float3 n; float2 uv; float rest; float shade; };
struct Uniforms { float2 stage; float3 paper; float3 ink; float resting; float weight; float stain; };
struct V { float4 pos [[position]]; float3 n; float2 uv; float rest; float shade; };
constant float PT = 70, PIVOT = 50, CAM = 20, CAMY = -5;
constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8));

static float4 place(float3 p, float2 stage) {
    float w = (CAM - p.z) / CAM; float2 pt = float2(p.x, p.y - CAMY) * PT, c = float2(stage.x / 2, PIVOT - CAMY * PT);
    float2 mid = float2(c.x / stage.x * 2 - 1, 1 - c.y / stage.y * 2);
    return float4(pt / stage * 2 + mid * w, (0.5 - p.z / 60) * w, w);
}
vertex V sheetV(uint i [[vertex_id]], const device Vertex *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    V o; o.pos = place(v[i].p, u.stage); o.n = v[i].n; o.uv = v[i].uv; o.rest = v[i].rest; o.shade = v[i].shade; return o;
}
static float side(float3 n) { return 0.70 + 0.55 * max(n.z, 0.) + 3.88 * max(0., dot(n, float3(-0.4356, 0.5324, 0.7260))) + 0.56 * max(0., dot(n, float3(0.7036, 0.1005, 0.7036))); }
static float lit(float3 n) { return (0.84 * side(n) + 0.16 * side(-n)) / 4.0; }
static float hash(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static float noise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + 1), f.x), f.y); }
/// How much ink sits here: a felt tip leaves more at the edge of a stroke, and the grain of the paper shows through.
static float ink(texture2d<float> t, float2 uv) {
    float soft = t.sample(smooth, uv, level(3.6)).r; if (soft < .002) return 0;
    float2 p = uv * float2(700, 560); float g = noise(p * 1.1) * .6 + noise(p * 2.3) * .4, c = t.sample(smooth, uv).r;
    float w = max(fwidth(c), .02), a = .30 + .30 * g, edge = smoothstep(a - w * .5, a + .24 + w * .5, c);
    return edge * (1 + .30 * (1 - soft)) * (.86 + .24 * noise(p / 38)) * (1 - .16 * smoothstep(.60, .95, g));
}
/// Where a wet cup stood: dark at the outer edge, thin and broken elsewhere, with a drop next to it.
static float coffee(float2 uv) {
    float2 p = uv * float2(10, 8) - float2(8.45, 6.55); float a = atan2(p.y, p.x), r = length(p) + (noise(p * 1.7 + 4.) - .5) * .05;
    float wet = smoothstep(.12, .75, noise(float2(cos(a), sin(a)) * 1.6 + 7.)), g = noise(p * 9.) * .5 + noise(p * 23.) * .5;
    float band = smoothstep(1.02 + .10 * wet, 1.10 + .10 * wet, r) * (1. - smoothstep(1.245, 1.262, r)), rim = smoothstep(1.20, 1.245, r) * (1. - smoothstep(1.245, 1.27, r)), inner = exp(-pow((r - 1.10) / .018, 2.)) * smoothstep(.45, .8, noise(float2(a * 1.4, 3.)));
    float drop = length(p - float2(-1.42, .86)) + (g - .5) * .03, dot = (1. - smoothstep(.085, .10, drop)) * (.35 + .65 * smoothstep(.04, .09, drop));
    return saturate(band * (.16 + .34 * wet) * (.7 + .6 * g) + rim * (.22 + .60 * wet) + inner * .25 + dot * .55 + .035 * (1. - smoothstep(.9, 1.1, r)) * g);
}
static float3 encode(float3 c) { c = saturate(c); return select(1.055 * pow(c, 1 / 2.4) - .055, c * 12.92, c <= .0031308); }
fragment float4 sheetF(V v [[stage_in]], bool front [[front_facing]], constant Uniforms &u [[buffer(0)]], texture2d<float> light [[texture(0)]], texture2d<float> text [[texture(1)]]) {
    float3 n = normalize(v.n); bool back = n.z < 0; if (back) n = -n;
    float3 seen = light.sample(smooth, v.uv).rgb, detail = seen * seen * 1.6 / v.rest;                    // what Blender saw, without the light of the resting shape
    float d = ink(text, v.uv) * (back ? .05 : 1.), l = lit(n) * v.shade;
    float3 albedo = u.paper * exp(log(max(u.ink, .006)) * .92 * d);
    if (u.stain > 0) albedo *= exp(log(float3(.30, .13, .035)) * coffee(v.uv) * u.stain * (back ? .15 : .62));
    return float4(encode(albedo * detail * l + .03 * l), 1);
}
vertex V tapeV(uint i [[vertex_id]], const device Vertex *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    V o; o.pos = place(v[i].p, u.stage); o.pos.z -= .004 * o.pos.w; o.n = v[i].n; o.uv = v[i].uv; o.rest = v[i].rest; o.shade = v[i].shade; return o;                   // the tape is always on top of the paper it holds
}
fragment float4 tapeF(V v [[stage_in]], constant Uniforms &u [[buffer(0)]], texture2d<float> tape [[texture(0)]]) {
    float3 n = normalize(v.n); bool under = n.z < 0; if (under) n = -n;
    float4 t = tape.sample(smooth, v.uv); t.rgb *= t.rgb * 1.6; float3 c = t.rgb / max(t.a, .01) * lit(n) / v.rest * (under ? .80 : .92); t.a = mix(t.a, smoothstep(0., .5, t.a), .5); return float4(encode(c) * t.a, t.a);
}
struct Q { float4 pos [[position]]; float2 uv; };
vertex Q quadV(uint i [[vertex_id]]) { float2 p = float2((i << 1) & 2, i & 2); Q o; o.pos = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); return o; }
fragment float4 copyF(Q q [[stage_in]], constant Uniforms &u [[buffer(0)]], texture2d<float> t [[texture(0)]]) { return t.read(uint2(q.pos.xy)) * u.weight; }
// ---- the shadow: the sheet flattened along the light, with its height, then blurred more where it is higher
struct C { float4 pos [[position]]; float h; };
vertex C castV(uint i [[vertex_id]], const device Vertex *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
    float3 p = v[i].p; C o; o.h = max(p.z, 0.); o.pos = place(float3(p.xy + float2(.60, -.733) * o.h, 0), u.stage); o.pos.z = .5; return o;
}
fragment float2 castF(C c [[stage_in]]) { return float2(1, c.h); }
fragment float4 shadowF(Q q [[stage_in]], constant Uniforms &u [[buffer(0)]], texture2d<float> rest [[texture(0)]], texture2d<float> a [[texture(1)]], texture2d<float> b [[texture(2)]], texture2d<float> c [[texture(3)]]) {
    float2 pt = q.uv * u.stage, w = float2(pt.x - u.stage.x / 2 + 500, pt.y), e = min(w, float2(1000, 800) - w); float still = 0, live = 0;
    if (min(e.x, e.y) > 0) { float k = saturate(min(e.x, 800 - w.y) / 60); still = saturate(rest.sample(smooth, w / float2(1000, 800)).r - .03) * .8 * k * k * (3 - 2 * k); }
    if (u.resting < 1) {
        float2 far = c.sample(smooth, q.uv).rg; float h = far.r > .003 ? far.g / far.r : 0, s = 1 + 6 * h;
        float x = a.sample(smooth, q.uv).r, y = b.sample(smooth, q.uv).r;
        float sharp = s < 5 ? mix(x, y, saturate((s - 1.2) / 3.8)) : mix(y, far.r, saturate((s - 5) / 11));
        live = saturate(sharp * .50 / (1 + .18 * h) + far.r * .14 / (1 + h));
    }
    return float4(0, 0, 0, mix(live, still, u.resting));
}
"""
