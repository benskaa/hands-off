// The white dots in the settings window. There are always the same 26,000 of them, and they take the
// shape of whatever you point at. The hand comes from the film; the other shapes are made here.
import AppKit
import MetalKit
import SwiftUI

/// What the dots can look like. Shapes that belong to a switch have one look for on and one for off.
enum Subject: Hashable {
    case hand, wall, burst, cup, check, up
    case eye(Bool), moon(Bool), battery(Bool), padlock(Bool), door(Bool), arrows(Bool)
    case key(String)
}

// MARK: - Shapes

struct Cloud {
    /// Position and light; which way the surface faces and what kind of dot it is.
    struct Dot { var place: SIMD4<Float>; var facing: SIMD4<Float> }
    enum Kind: Float { case solid = 0, steam = 1, even = 2, dust = 3 }

    static let count = 26_000
    /// How far the shapes are from the camera, which is at (0, 0, 0) and looks along -z.
    static let distance: Float = 2.7
    var dots: [Dot]
    /// Turns per second around the axis towards the camera.
    var spin: Float = 0

    private static var made: [Subject: Cloud] = [:]

    static func of(_ subject: Subject) -> Cloud {
        if let cloud = made[subject] { return cloud }
        let cloud = make(subject)
        made[subject] = cloud
        return cloud
    }

    /// One surface: gives a random point on it, which way it faces there, and how much light it gets
    /// on top of the light of the room. Coordinates are about -1 to 1.
    typealias Surface = (inout Random) -> (F3, F3, Float)

    /// A surface with its share of the dots, and the round bars it is made of, if any.
    struct Part { var share: Float; var surface: Surface; var tubes: [Tube] = [] }

    struct Tube {
        var a: F3, b: F3, radius: Float

        /// True if a dot at `p` is inside this tube, or behind it for somebody who looks along `view`.
        func hides(_ p: F3, view: F3) -> Bool {
            // The shortest way between the line of sight, which starts at the dot, and the middle of the tube.
            let u = b - a, w = a - p, uu = dot(u, u), uv = dot(u, view), uw = dot(u, w), vw = dot(view, w)
            let gap = uu - uv * uv
            var k = gap > 1e-9 ? min(max((uv * vw - uw) / gap, 0), 1) : 0
            var s = max(0, uv * k + vw)
            k = uu > 1e-9 ? min(max((uv * s - uw) / uu, 0), 1) : 0
            s = max(0, uv * k + vw)
            let d = w + u * k - view * s
            return dot(d, d) < radius * radius * 0.92
        }
    }

    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Float { Float.random(in: 0..<1, using: &self) }
        mutating func between(_ a: Float, _ b: Float) -> Float { a + (b - a) * unit() }
    }

    /// A shape made of surfaces, each with its share of the dots. `solid` says where you cannot look
    /// through it, so that the far side does not show.
    private static func build(_ parts: [Part], steam: Float = 0, turn: simd_quatf = simd_quatf(angle: 0, axis: F3(0, 1, 0)), size: Float = 0.40, spin: Float = 0, solid: ((F3) -> Bool)? = nil) -> Cloud {
        var random = Random(state: 11)
        let total = parts.reduce(0) { $0 + $1.share }
        let tubes = parts.flatMap(\.tubes)
        let sun = normalize(F3(-0.55, 0.65, 0.55))
        let view = turn.inverse.act(F3(0, 0, 1))
        var dots = [Dot]()
        dots.reserveCapacity(count)
        while dots.count < count {
            if random.unit() < steam {
                let a = random.unit() * 2 * .pi, r = 0.13 * sqrt(random.unit())
                let p = turn.act(F3(cos(a) * r, 0.42, sin(a) * r)) * size
                dots.append(Dot(place: SIMD4(p.x, p.y, p.z - distance, 0.5), facing: SIMD4(0, 0, 1, Kind.steam.rawValue)))
                continue
            }
            var pick = random.unit() * total
            let part = parts.first { pick -= $0.share; return pick <= 0 } ?? parts[parts.count - 1]
            let (p, n, glow) = part.surface(&random)
            let q = turn.act(p) * size, m = turn.act(n)
            guard m.z > -0.05, !tubes.contains(where: { $0.hides(p, view: view) }) else { continue }
            if let solid, (1...40).contains(where: { solid(p + view * (Float($0) * 0.05)) }) { continue }
            let light = powf(max(0, dot(m, sun)), 1.5) * 0.5 + glow
            dots.append(Dot(place: SIMD4(q.x, q.y, q.z - distance, light), facing: SIMD4(m.x, m.y, m.z, Kind.solid.rawValue)))
        }
        return Cloud(dots: dots, spin: spin)
    }

    /// A round bar along a line. Corners and ends are round too, so that the pieces join up.
    private static func bar(_ line: [F3], _ radius: Float, closed: Bool = false, glow: Float = 0.12) -> Part {
        let line = closed ? line + [line[0]] : line
        let tubes = (1..<line.count).map { Tube(a: line[$0 - 1], b: line[$0], radius: radius) }
        var joints = closed ? [] : [line[0], line[line.count - 1]]
        for i in line.indices.dropFirst().dropLast() where length(line[i + 1] - line[i]) > 1e-4 && length(line[i] - line[i - 1]) > 1e-4 {
            if dot(normalize(line[i] - line[i - 1]), normalize(line[i + 1] - line[i])) < 0.9 { joints.append(line[i]) }
        }
        if closed { joints.append(line[0]) }
        var ends: [Float] = [0]
        for tube in tubes { ends.append(ends[ends.count - 1] + length(tube.b - tube.a)) }
        // A ball has as much surface as a bar that is as long as the ball is wide.
        let bars = ends[ends.count - 1], total = bars + Float(joints.count) * 2 * radius
        return Part(share: total * radius * 6, surface: { random in
            let at = random.unit() * total
            if at >= bars {
                let y = random.between(-1, 1), a = random.unit() * 2 * .pi, r = sqrt(1 - y * y), n = F3(cos(a) * r, y, sin(a) * r)
                return (joints[min(Int((at - bars) / (2 * radius)), joints.count - 1)] + n * radius, n, glow)
            }
            let i = min(max(1, ends.firstIndex { $0 >= at } ?? 1), line.count - 1)
            let k = (at - ends[i - 1]) / max(ends[i] - ends[i - 1], 1e-5)
            let along = normalize(line[i] - line[i - 1])
            let side = normalize(cross(abs(along.y) > 0.9 ? F3(1, 0, 0) : F3(0, 1, 0), along)), other = cross(along, side)
            let a = random.unit() * 2 * .pi
            let n = side * cos(a) + other * sin(a)
            return (line[i - 1] + (line[i] - line[i - 1]) * k + n * radius, n, glow)
        }, tubes: tubes)
    }

    private static func ball(_ middle: F3, _ radius: Float, share: Float, glow: Float = 0.1, where keep: @escaping (F3) -> Bool = { _ in true }) -> Part {
        Part(share: share, surface: { random in
            for _ in 0..<40 {
                let y = random.between(-1, 1), a = random.unit() * 2 * .pi, r = sqrt(1 - y * y)
                let n = F3(cos(a) * r, y, sin(a) * r)
                if keep(n * radius) { return (middle + n * radius, n, glow) }
            }
            return (middle, F3(0, 0, -1), 0)
        })
    }

    /// A flat piece facing the camera.
    private static func plate(share: Float, glow: Float, _ point: @escaping (inout Random) -> F3) -> Part {
        Part(share: share, surface: { random in (point(&random), F3(0, 0, 1), glow) })
    }

    /// A tube or cone around the upright axis.
    private static func wall(_ bottom: Float, _ top: Float, from y0: Float, to y1: Float, share: Float, glow: Float = 0, inside: Bool = false) -> Part {
        Part(share: share, surface: { random in
            let k = random.unit(), a = random.unit() * 2 * .pi, r = bottom + (top - bottom) * k, n = F3(cos(a), 0, sin(a))
            return (F3(cos(a) * r, y0 + (y1 - y0) * k, sin(a) * r), inside ? -n : n, glow)
        })
    }

    /// The side between two outlines with the same number of points.
    private static func band(_ front: [F3], _ back: [F3], share: Float, glow: Float) -> Part {
        let middle = front.reduce(F3(0, 0, 0), +) / Float(front.count)
        return Part(share: share, surface: { r in
            let i = Int(r.unit() * Float(front.count)), j = (i + 1) % front.count, k = r.unit()
            let a = front[i] + (front[j] - front[i]) * k, b = back[i] + (back[j] - back[i]) * k
            var n = normalize(cross(front[j] - front[i] + F3(1e-5, 1e-5, 0), back[i] - front[i]))
            if dot(n, F3(a.x - middle.x, a.y - middle.y, 0)) < 0 { n = -n }
            return (a + (b - a) * r.unit(), n, glow)
        })
    }

    private static func arc(_ radius: Float, from: Float, to: Float, middle: F3 = F3(0, 0, 0), flat: Bool = false, steps: Int = 48) -> [F3] {
        (0...steps).map { let a = from + (to - from) * Float($0) / Float(steps); return middle + (flat ? F3(cos(a) * radius, 0, sin(a) * radius) : F3(cos(a) * radius, sin(a) * radius, 0)) }
    }

    private static func roundedBox(_ w: Float, _ h: Float, _ r: Float, z: Float, y: Float = 0) -> [F3] {
        let corners: [(Float, Float, Float)] = [(w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 1), (-w / 2 + r, -h / 2 + r, 2), (w / 2 - r, -h / 2 + r, 3)]
        return corners.flatMap { c in arc(r, from: c.2 * .pi / 2, to: (c.2 + 1) * .pi / 2, middle: F3(c.0, c.1 + y, z), steps: 8) }
    }

    private static func turned(_ yaw: Float, _ pitch: Float, _ roll: Float = 0) -> simd_quatf {
        simd_quatf(angle: pitch, axis: F3(1, 0, 0)) * simd_quatf(angle: yaw, axis: F3(0, 1, 0)) * simd_quatf(angle: roll, axis: F3(0, 0, 1))
    }

    private static func make(_ subject: Subject) -> Cloud {
        switch subject {
        case .hand: return hand(scattered: false)
        case .burst: return hand(scattered: true)
        case .wall: return grid()

        case .eye(true):
            func lid(_ height: Float) -> [F3] { (0...40).map { let x = Float($0) / 20 - 1; return F3(x, height * powf(cos(x * .pi / 2), 0.85), -0.25 * x * x) } }
            let iris = plate(share: 0.75, glow: 0.42) { r in let a = r.unit() * 2 * .pi, d = sqrt(r.between(0.045, 0.168)); return F3(cos(a) * d, sin(a) * d + 0.03, 0.12 - 0.3 * d * d) }
            let lashes = (-2...2).map { i -> Part in
                let x = Float(i) * 0.34, y = 0.66 * powf(cos(x * .pi / 2), 0.85)
                return bar([F3(x, 0.62 / 0.66 * y, -0.25 * x * x), F3(x * 1.28, y + 0.30 - abs(x) * 0.1, -0.2 * x * x)], 0.03)
            }
            return build([bar(lid(0.62), 0.05), bar(lid(-0.52), 0.045), bar(arc(0.43, from: 0, to: 2 * .pi, middle: F3(0, 0.03, 0.08)), 0.035), iris, ball(F3(-0.09, 0.13, 0.12), 0.055, share: 0.08, glow: 1)] + lashes, turn: turned(-0.25, 0.05))
        case .eye(false):
            let lid = (0...40).map { i -> F3 in let x = Float(i) / 20 - 1; return F3(x, 0.05 - 0.4 * powf(cos(x * .pi / 2), 0.85), -0.25 * x * x) }
            let lashes = (-2...2).map { i -> Part in
                let x = Float(i) * 0.36, y = 0.05 - 0.4 * powf(cos(x * .pi / 2), 0.85)
                return bar([F3(x, y, -0.25 * x * x), F3(x * 1.25, y - 0.30 + abs(x) * 0.1, -0.2 * x * x)], 0.03)
            }
            return build([bar(lid, 0.05)] + lashes, turn: turned(-0.25, 0.05))

        case .moon(true):
            let stars = [F3(0.62, 0.55, 0), F3(0.34, 0.12, 0.1), F3(0.80, -0.12, -0.1)].enumerated().map { ball($1, [0.055, 0.035, 0.04][$0], share: 0.05, glow: 0.8) }
            return build([ball(F3(-0.1, 0, 0), 0.85, share: 2, glow: 0.12) { p in p.z > -0.2 && length(F2(p.x - 0.42, p.y - 0.22)) > 0.72 }] + stars, turn: turned(0.1, 0))
        case .moon(false):
            let rays = (0..<10).map { i -> Part in
                let a = Float(i) * .pi / 5, d = F3(cos(a), sin(a), 0)
                return bar([d * 0.72, d * (i % 2 == 0 ? 1.02 : 0.92)], 0.04, glow: 0.35)
            }
            return build([ball(F3(0, 0, 0), 0.5, share: 1.6, glow: 0.25)] + rays, turn: turned(-0.2, 0.1))

        case .battery(let held):
            let level: Float = held ? -0.54 : -0.77, y0: Float = -0.85, y1: Float = 0.72
            func hoop(_ r: Float, _ y: Float) -> [F3] { arc(r, from: 0, to: 2 * .pi, middle: F3(0, y, 0), flat: true) }
            var parts = [wall(0.5, 0.5, from: y0, to: y1, share: 1.3, glow: 0.02), bar(hoop(0.5, y0), 0.025), bar(hoop(0.5, y1), 0.025), bar(hoop(0.2, y1 + 0.03), 0.02), bar(hoop(0.2, y1 + 0.17), 0.02), wall(0.2, 0.2, from: y1, to: y1 + 0.17, share: 0.12, glow: 0.1)]
            parts.append(wall(0.4, 0.4, from: y0 + 0.05, to: level, share: held ? 1.2 : 0.15, glow: 0.75))
            parts.append(Part(share: held ? 0.5 : 0.2, surface: { r in let a = r.unit() * 2 * .pi, d = 0.4 * sqrt(r.unit()); return (F3(cos(a) * d, level, sin(a) * d), F3(0, 1, 0), 0.6) }))
            return build(parts, turn: turned(0, 0.32, -0.12))

        case .padlock(let shut):
            let lift: Float = shut ? 0 : 0.26, r: Float = 0.36
            let bow: [F3] = [F3(r, 0.05, 0), F3(r, 0.42 + lift, 0)] + arc(r, from: 0, to: .pi, middle: F3(0, 0.42 + lift, 0)) + [F3(-r, 0.42 + lift, 0), F3(-r, shut ? 0.05 : 0.40, 0)]
            let face = plate(share: 1.5, glow: 0.16) { r in
                var p = F3(0, 0, 0.2)
                repeat { p.x = r.between(-0.6, 0.6); p.y = r.between(-0.88, 0.08) } while length(F2(p.x, p.y + 0.32)) < 0.12 || (abs(p.x) < 0.045 && p.y < -0.32 && p.y > -0.62)
                return p
            }
            let front = roundedBox(1.26, 1.0, 0.14, z: 0.2, y: -0.4), back = roundedBox(1.26, 1.0, 0.14, z: -0.2, y: -0.4)
            return build([bar(bow, 0.075), face, bar(front, 0.03, closed: true), bar(back, 0.025, closed: true), band(front, back, share: 1.0, glow: 0.02), bar(arc(0.12, from: 0, to: 2 * .pi, middle: F3(0, -0.32, 0.2)), 0.014)],
                         turn: turned(-0.45, 0.16), solid: { abs($0.x) < 0.6 && abs($0.y + 0.4) < 0.47 && abs($0.z) < 0.17 })

        case .key(let name):
            let ink = letters(name)
            let top = roundedBox(1.2, 1.2, 0.22, z: 0.22), base = roundedBox(1.62, 1.62, 0.24, z: -0.28)
            var parts = [bar(top, 0.026, closed: true), bar(base, 0.026, closed: true), band(top, base, share: 1.2, glow: 0.0), plate(share: 0.5, glow: 0.06) { r in F3(r.between(-0.58, 0.58), r.between(-0.58, 0.58), 0.22) }]
            if !ink.isEmpty {
                parts.append(plate(share: 1.3, glow: 0.95) { r in let p = ink[Int(r.unit() * Float(ink.count))]; return F3((p.x + r.unit() / 96 - 0.5) * 0.86, (p.y + r.unit() / 96 - 0.5) * 0.86, 0.24) })
            }
            return build(parts, turn: turned(-0.42, 0.40, 0.05), solid: { let r = 0.56 + (0.20 - $0.z) * 0.4; return abs($0.x) < r && abs($0.y) < r && $0.z < 0.19 && $0.z > -0.26 })

        case .door(let open):
            let w: Float = 1.0, h: Float = 1.8, angle: Float = open ? 1.0 : 0
            func panel(_ x: Float, _ y: Float) -> F3 { F3(-w / 2 + cos(angle) * x, y, -sin(angle) * x) }
            let frame: [F3] = [F3(-w / 2 - 0.07, -h / 2, 0), F3(-w / 2 - 0.07, h / 2 + 0.07, 0), F3(w / 2 + 0.07, h / 2 + 0.07, 0), F3(w / 2 + 0.07, -h / 2, 0)]
            let facing = normalize(F3(sin(angle), 0, cos(angle)))
            var parts = [bar(frame, 0.045), bar([panel(0, -h / 2), panel(0, h / 2), panel(w, h / 2), panel(w, -h / 2)], 0.025, closed: true),
                         bar([panel(0.2, 0.1), panel(0.2, 0.7), panel(0.8, 0.7), panel(0.8, 0.1)], 0.014, closed: true), bar([panel(0.2, -0.7), panel(0.2, -0.1), panel(0.8, -0.1), panel(0.8, -0.7)], 0.014, closed: true),
                         ball(panel(0.88, -0.02) + facing * 0.06, 0.05, share: 0.08, glow: 0.8)]
            parts.append(Part(share: 0.7, surface: { r in (panel(r.unit() * w, r.between(-h / 2, h / 2)), facing, 0.05) }))
            if open { parts.append(Part(share: 1.4, surface: { r in let z = r.unit(); return (F3(r.between(-w / 2, w / 2) * (1 + 0.5 * z), -h / 2, z * 1.1), F3(0, 1, 0), 0.8 * (1 - z)) })) }
            // The wall around the frame, so that the open door does not show above it.
            return build(parts, turn: turned(0.42, 0.2), solid: { $0.z < -0.045 && $0.z > -0.10 && ($0.y > h / 2 || abs($0.x) > w / 2 + 0.02) })

        case .arrows(let on):
            let parts = [Float(0), .pi].flatMap { start -> [Part] in
                let from = start + 0.35, to = start + .pi - 0.25, tip = F3(cos(from), sin(from), 0) * 0.78
                let back = F3(-sin(from), cos(from), 0), out = F3(cos(from), sin(from), 0)
                return [bar(arc(0.78, from: from, to: to), 0.07), bar([tip + back * 0.24 + out * 0.26, tip - back * 0.05, tip + back * 0.24 - out * 0.26], 0.07)]
            }
            return build(parts, turn: turned(-0.2, 0.1), spin: on ? -0.16 : 0)

        case .cup:
            func hoop(_ r: Float, _ y: Float) -> [F3] { arc(r, from: 0, to: 2 * .pi, middle: F3(0, y, 0), flat: true) }
            let handle = [F3(0.40, -0.26, 0)] + (0...30).map { i -> F3 in let a = -Float.pi / 2 + .pi * Float(i) / 30; return F3(0.50 + cos(a) * 0.32, 0.02 + sin(a) * 0.28, 0) } + [F3(0.46, 0.30, 0)]
            return build([
                wall(0.42, 0.56, from: -0.5, to: 0.42, share: 1.8, glow: 0.10), bar(hoop(0.56, 0.42), 0.03), bar(handle, 0.055), bar(hoop(0.42, -0.5), 0.02),
                Part(share: 0.8, surface: { r in let a = r.unit() * 2 * .pi, d = 0.5 * sqrt(r.unit()); return (F3(cos(a) * d, 0.30, sin(a) * d), F3(0, 1, 0), 0.1) }),
                bar(hoop(0.9, -0.5), 0.022), Part(share: 0.5, surface: { r in let a = r.unit() * 2 * .pi, d = sqrt(r.between(0.2, 0.8)); return (F3(cos(a) * d, -0.52 + 0.06 * d, sin(a) * d), normalize(F3(-cos(a) * 0.2, 1, -sin(a) * 0.2)), 0) }),
            ], steam: 0.10, turn: turned(-0.5, 0.42), size: 0.42, solid: { $0.y > -0.48 && $0.y < 0.27 && length(F2($0.x, $0.z)) < 0.40 + ($0.y + 0.5) * 0.15 })

        case .check: return build([bar([F3(-0.7, 0.0, 0), F3(-0.2, -0.5, 0.1), F3(0.8, 0.6, 0)], 0.09)], turn: turned(-0.3, 0.1))
        case .up: return build([bar([F3(0, -0.9, 0), F3(0, 0.85, 0)], 0.075), bar([F3(-0.55, 0.3, 0), F3(0, 0.88, 0), F3(0.55, 0.3, 0)], 0.075)], turn: turned(-0.35, 0.1))
        }
    }

    /// From film 2. The tip of the finger is in the middle, and the arm leaves the window at the top right.
    private static func hand(scattered: Bool) -> Cloud {
        guard let url = Bundle.main.url(forResource: "hand", withExtension: "bin"), let data = try? Data(contentsOf: url), data.count == count * 10 else { return grid() }
        var random = Random(state: 5)
        return Cloud(dots: data.withUnsafeBytes { bytes in
            (0..<count).map { i in
                func short(_ k: Int) -> Float { Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: i * 10 + k, as: Int16.self))) / 32767 * 4.2 }
                func byte(_ k: Int) -> Float { Float(Int8(bitPattern: bytes[i * 10 + k])) / 127 }
                var p = F3(short(0) - 0.30, short(2) - 0.26, short(4)), light = Float(bytes[i * 10 + 9]) / 255 * 2
                var kind = Kind.solid
                if scattered {
                    let away = normalize(F3(random.between(-1, 1), random.between(-1, 1), random.between(-1, 1)) + F3(0.001, 0, 0))
                    p = F3(p.x * 0.4, p.y * 0.4, p.z * 0.3) + away * (0.3 + 0.7 * random.unit()) + F3(0.15, 0, 0)
                    if p.x < -0.5 { p.x = -1 - p.x } // not behind the words
                    light = 0.35 * random.unit() * random.unit(); kind = .dust
                }
                return Dot(place: SIMD4(p.x, p.y, p.z - distance, light), facing: SIMD4(byte(6), byte(7), byte(8), kind.rawValue))
            }
        })
    }

    /// A calm grid behind the note.
    private static func grid() -> Cloud {
        let columns = 17, rows = 25, step: Float = 0.082
        return Cloud(dots: (0..<count).map { i in
            let c = i % (columns * rows), x = Float(c % columns) - Float(columns - 1) / 2, y = Float(c / columns) - Float(rows - 1) / 2
            return Dot(place: SIMD4(x * step, y * step, -distance - 0.5, 0.10), facing: SIMD4(0, 0, 1, Kind.even.rawValue))
        })
    }

    /// Places inside the letters of a key, from 0 to 1 both ways.
    private static func letters(_ text: String) -> [F2] {
        let n = 96
        guard !text.isEmpty, let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        func words(_ size: CGFloat) -> NSAttributedString { NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white]) }
        let wide = words(80).size().width, size = 80 * min(1, CGFloat(n) * 0.94 / wide), box = words(size).size()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        words(size).draw(at: CGPoint(x: (CGFloat(n) - box.width) / 2, y: (CGFloat(n) - box.height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        let pixels = c.data!.bindMemory(to: UInt8.self, capacity: n * n)
        return (0..<n * n).filter { pixels[$0] > 128 }.map { F2(Float($0 % n) / Float(n), 1 - Float($0 / n + 1) / Float(n)) }
    }
}

// MARK: - Drawing

final class DotsKit {
    let device: MTLDevice, queue: MTLCommandQueue, pipe: MTLRenderPipelineState, seeds: MTLBuffer
    let random: [SIMD4<Float>]

    init?(device: MTLDevice) {
        let d = MTLRenderPipelineDescriptor()
        guard let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: dotShaders, options: nil) else { return nil }
        d.vertexFunction = library.makeFunction(name: "dotV")
        d.fragmentFunction = library.makeFunction(name: "dotF")
        let c = d.colorAttachments[0]!
        c.pixelFormat = .bgra8Unorm
        c.isBlendingEnabled = true
        // Dots on top of each other never get brighter than white.
        c.rgbBlendOperation = .max; c.alphaBlendOperation = .max
        c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one
        c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one
        var random = Cloud.Random(state: 3)
        self.random = (0..<Cloud.count).map { _ in SIMD4(random.unit(), random.unit(), random.unit(), random.unit()) }
        guard let pipe = try? device.makeRenderPipelineState(descriptor: d),
              let seeds = device.makeBuffer(bytes: self.random, length: Cloud.count * MemoryLayout<SIMD4<Float>>.stride) else { return nil }
        self.device = device; self.queue = queue; self.pipe = pipe; self.seeds = seeds
    }
}

final class DotsNSView: MTKView, MTKViewDelegate {
    private struct Uniforms {
        var size: F2, middle: F2, pointer: F2, sway: F2
        var time: Float, morph: Float, turnA: Float, turnB: Float, pixels: Float, dim: Float
    }

    /// Where the shapes stand, as a share of the view from the left and from the top.
    var middle = CGPoint(x: 0.5, y: 0.5)
    private var kit: DotsKit?
    private var from: MTLBuffer?, to: MTLBuffer?
    private var now: Cloud?, before: Cloud?
    private var subject: Subject?
    private var morph: Float = 1, clock: Float = 0, dim: Float = 0
    private var turnA: Float = 0, turnB: Float = 0
    private var last: CFTimeInterval?
    private var pointer = F2(9, 9), sway = F2(0, 0)
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init() {
        let device = NSScreen.main.flatMap(NoteView.device) ?? MTLCreateSystemDefaultDevice()
        super.init(frame: .zero, device: device)
        kit = device.flatMap(DotsKit.init)
        delegate = self
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColorMake(0, 0, 0, 1)
        preferredFramesPerSecond = 60
        isPaused = kit == nil
        setAccessibilityElement(false)
    }

    required init(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ next: Subject) {
        guard next != subject, let kit else { return }
        subject = next
        let cloud = Cloud.of(next)
        // Start from where the dots are, also in the middle of another change.
        before = now.map { old in
            guard morph < 1, let before else { return Cloud(dots: old.dots, spin: old.spin) }
            return Cloud(dots: zip(zip(before.dots, old.dots), kit.random).map { pair, r in
                let k = Self.ease(morph, r.x), a = pair.0, b = pair.1
                let p = Self.spun(a.place, turnA) * (1 - k) + Self.spun(b.place, turnB) * k
                let jump = (F3(r.y, r.z, r.w) - 0.5) * sin(k * .pi) * 0.45
                return Cloud.Dot(place: p + SIMD4(jump.x, jump.y, jump.z, 0), facing: k < 0.5 ? a.facing : b.facing)
            })
        } ?? cloud
        turnA = morph < 1 ? 0 : turnB
        turnB = 0
        now = cloud
        morph = calm || before == nil ? 1 : 0
        let length = Cloud.count * MemoryLayout<Cloud.Dot>.stride
        from = kit.device.makeBuffer(bytes: before!.dots, length: length)
        to = kit.device.makeBuffer(bytes: cloud.dots, length: length)
    }

    /// Same sums as in the shader.
    private static func ease(_ morph: Float, _ delay: Float) -> Float { let k = min(max(morph * 1.5 - delay * 0.5, 0), 1); return k * k * (3 - 2 * k) }
    private static func spun(_ p: SIMD4<Float>, _ a: Float) -> SIMD4<Float> { SIMD4(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a), p.z, p.w) }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let kit, let from, let to, let window, window.occlusionState.contains(.visible), bounds.width > 0 else { last = nil; return }
        let time = CACurrentMediaTime(), step = Float(min(time - (last ?? time), 0.05))
        last = time
        preferredFramesPerSecond = calm ? 10 : 60
        if !calm {
            clock += step
            turnA += step * (before?.spin ?? 0) * 2 * .pi
            turnB += step * (now?.spin ?? 0) * 2 * .pi
            let mouse = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            let at = F2(Float(mouse.x / bounds.width) * 2 - 1, Float(mouse.y / bounds.height) * 2 - 1)
            let inside = bounds.contains(mouse)
            pointer = inside ? at : F2(9, 9)
            sway += ((inside ? at : F2(0, 0)) - sway) * min(1, step * 3)
        }
        morph = min(1, morph + step / 0.95)
        dim = calm ? 1 : min(1, dim + step / 0.8)

        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let buffer = kit.queue.makeCommandBuffer(), let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var u = Uniforms(size: F2(Float(bounds.width), Float(bounds.height)), middle: F2(Float(middle.x) * 2 - 1, 1 - Float(middle.y) * 2), pointer: pointer, sway: sway,
                         time: clock, morph: morph, turnA: turnA, turnB: turnB, pixels: Float(drawable.texture.height), dim: dim)
        e.setRenderPipelineState(kit.pipe)
        e.setVertexBuffer(from, offset: 0, index: 0)
        e.setVertexBuffer(to, offset: 0, index: 1)
        e.setVertexBuffer(kit.seeds, offset: 0, index: 2)
        e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 3)
        e.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Cloud.count)
        e.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
}

/// The dots as a SwiftUI view.
struct Dots: NSViewRepresentable {
    let subject: Subject
    var middle = CGPoint(x: 0.5, y: 0.5)

    func makeNSView(context: Context) -> DotsNSView { DotsNSView() }

    func updateNSView(_ view: DotsNSView, context: Context) {
        view.middle = middle
        view.show(subject)
    }

    static func dismantleNSView(_ view: DotsNSView, coordinator: ()) { view.isPaused = true }
}

private let dotShaders = """
#include <metal_stdlib>
using namespace metal;
struct Dot { float4 place; float4 facing; };
struct Uniforms { float2 size, middle, pointer, sway; float time, morph, turnA, turnB, pixels, dim; };
struct V { float4 pos [[position]]; float size [[point_size]]; float b; float wide; };
constant float FAR = 2.7, LENS = 3.732; // 30 degrees from top to bottom

static float2 spun(float2 p, float a) { return float2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a)); }
static float3 wob(float3 p, float t) { return float3(sin(p.y * 3.1 + t * .9 + p.z * 2.3), sin(p.z * 2.7 + t * .7 + p.x * 1.9), sin(p.x * 3.3 + t * .8 + p.y * 2.1)); }

struct Look { float3 p; float b; float size; };
static Look look(Dot d, float turn, float4 r, constant Uniforms &u) {
    Look o; float3 p = d.place.xyz, n = d.facing.xyz; p.xy = spun(p.xy, turn); n.xy = spun(n.xy, turn);
    if (d.facing.w > 2.5) { o.p = p + wob(p * 2., u.time * .5) * .03; o.b = pow(.04 + d.place.w, .4545); o.size = .0040 * (.55 + r.z * .9); return o; }
    if (d.facing.w > 1.5) { o.p = p; o.b = pow(.08 + d.place.w, .4545); o.size = .0085; return o; }
    if (d.facing.w > .5) {
        float k = fract(u.time * .16 + r.x), side = r.y < .33 ? -1. : r.y < .66 ? 0. : 1.;
        p.y += k * (.40 - .06 * abs(side)); p.x = p.x * (1. - .55 * k) + side * .075 + sin(k * 8. - u.time * 1.1 + side * 1.9) * .045 * sqrt(k);
        o.p = p; o.b = pow(.55 * sin(k * 3.1416) * r.z, .4545); o.size = .0040 + .003 * r.w; return o;
    }
    // look around the shape a little when the pointer moves
    float3 c = float3(0, 0, -FAR), q = p - c; float yaw = u.sway.x * .16 + sin(u.time * .5) * .05, pitch = -u.sway.y * .12;
    q.xz = float2(q.x * cos(yaw) + q.z * sin(yaw), -q.x * sin(yaw) + q.z * cos(yaw)); n.xz = float2(n.x * cos(yaw) + n.z * sin(yaw), -n.x * sin(yaw) + n.z * cos(yaw));
    q.yz = float2(q.y * cos(pitch) - q.z * sin(pitch), q.y * sin(pitch) + q.z * cos(pitch)); n.yz = float2(n.y * cos(pitch) - n.z * sin(pitch), n.y * sin(pitch) + n.z * cos(pitch));
    p = q + c + n * (r.x * .006 + .004 * sin(u.time * 3. + r.y * 40.));
    float f = dot(n, normalize(-p)), rim = pow(1. - max(f, 0.), 2.4);
    o.p = p; o.b = smoothstep(-.02, .06, f) * pow(clamp((.05 + rim * .8 + d.place.w * d.place.w * 1.3 + d.place.w * .25) * (.35 + r.y * 1.1), 0., 1.), .4545); o.size = .0050 * (.55 + r.z * .8); return o;
}
vertex V dotV(uint i [[vertex_id]], const device Dot *a [[buffer(0)]], const device Dot *b [[buffer(1)]], const device float4 *seed [[buffer(2)]], constant Uniforms &u [[buffer(3)]]) {
    float4 r = seed[i]; float k = clamp(u.morph * 1.5 - r.x * .5, 0., 1.); k = k * k * (3. - 2. * k);
    Look x = look(a[i], u.turnA, r, u), y = look(b[i], u.turnB, r, u);
    float3 p = mix(x.p, y.p, k) + (r.yzw - .5) * sin(k * 3.1416) * .45 + wob(r.xyz * 4., u.time) * .02 * sin(k * 3.1416);
    float w = max(-p.z, .05), wide = u.size.x / u.size.y; V o;
    float2 at = float2(p.x * LENS / wide, p.y * LENS) / w + u.middle;
    float2 d = at - u.pointer; d.x *= wide; float near = exp(-dot(d, d) * 26.); float2 e = normalize(d + .0001) * near * (.03 + .10 * r.w); e.x /= wide; at += e;
    float s = mix(x.size, y.size, k) * LENS / w * u.pixels / 2., fade = 1.; if (s < 1.6) { fade = s / 1.6; s = 1.6; }
    o.pos = float4(at, .5, 1); o.size = min(s, 24.); o.wide = o.size; o.b = mix(x.b, y.b, k) * fade * u.dim; if (o.b < .01) o.pos = float4(9, 9, 9, 1); return o;
}
fragment float4 dotF(V v [[stage_in]], float2 c [[point_coord]]) {
    float r = length(c - .5) * 2., a = 1. - smoothstep(max(0., 1. - 1.8 / v.wide), 1. + .3 / v.wide, r); return float4(float3(v.b * a), 1);
}
"""
