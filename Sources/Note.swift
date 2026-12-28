import AppKit
import Combine
import MetalKit

/// The note on one display: the live 3D sheet while it moves, a still picture while it hangs.
/// The picture costs nothing to keep up, so the note does not use the graphics card or the battery.
final class NoteView: NSView, MTKViewDelegate {
    /// The part of the screen the hanging note and its shadow take up, in points.
    private static let window = CGSize(width: 1000, height: 800)
    /// The paper as it hangs, measured from the middle of the top of the view. The pointer fades the note here.
    static let paper = NSRect(x: -375, y: -635, width: 750, height: 610)

    private enum Phase {
        case hidden, resting
        /// Rolling down. `backwards` means it was hidden again before it was all the way open.
        case showing(backwards: Bool)
        /// Coming off. `from` is set if it was still swinging.
        case hiding(from: Pose?)
    }

    private let model: NoteModel
    /// 1 on a display. Smaller for the note in the settings window.
    private let zoom: CGFloat
    /// The settings window always shows the user's own note, and changes the paper with a new sheet.
    private let isPreview: Bool
    /// The old sheet is on its way out, because the user picked another paper.
    private var replacing = false
    /// The paper that is up now.
    private var colorName = ""
    private let still = CALayer()
    private var phase = Phase.hidden
    private var stage: PaperStage?
    private var live: MTKView?
    private var watch: AnyCancellable?
    /// Seconds into the movement, and when the last picture was drawn.
    private var time: Float = 0, last: CFTimeInterval?
    /// Shown again while it came off. Before the tape is loose the sheet goes back; after that it falls first and a new one follows.
    private var showNext = false
    private var gone: (() -> Void)?
    /// Finishes a movement that cannot be drawn, for example because the display is off.
    private var deadline: Timer?

    init(model: NoteModel, zoom: CGFloat = 1, isPreview: Bool = false) {
        self.model = model
        self.zoom = zoom
        self.isPreview = isPreview
        super.init(frame: .zero)
        wantsLayer = true
        still.isHidden = true
        still.contentsGravity = .resize
        layer?.addSublayer(still)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        // The model tells before it changes, so look at it a moment later. Several changes at once become one.
        watch = model.objectWillChange.debounce(for: .milliseconds(15), scheduler: RunLoop.main).sink { [weak self] in self?.refresh() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Get the graphics card ready in the background, so that the first note does not stutter.
    static func prepare() {
        let devices = NSScreen.screens.compactMap(device)
        DispatchQueue.global(qos: .userInitiated).async { for device in devices { _ = PaperKit.shared(for: device, assets: assets) } }
    }

    private static let assets = Bundle.main.resourceURL!.appendingPathComponent("Paper")

    /// The graphics card that drives the display already. Asking for the fastest one would wake it up on Macs with two.
    static func device(for screen: NSScreen) -> MTLDevice? {
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        return id.flatMap { CGDirectDisplayCopyCurrentMetalDevice($0) } ?? MTLCreateSystemDefaultDevice()
    }

    /// True when nothing of the note is left on the display.
    var isGone: Bool { if case .hidden = phase { return true } else { return false } }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The note only shows itself. Clicks are for whatever is around it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var text: String { isPreview ? model.text : model.shown }
    /// The size of the view, in the points the note is measured in.
    private var room: CGSize { CGSize(width: bounds.width / zoom, height: bounds.height / zoom) }

    // MARK: Up and down

    /// Roll the note down. Does nothing if it hangs there already.
    func show() {
        gone = nil
        switch phase {
        case .resting, .showing(backwards: false): return
        case .showing(backwards: true): phase = .showing(backwards: false); setDeadline()
        case .hiding: showNext = true
        case .hidden: start(.showing(backwards: false))
        }
    }

    /// Rip the note off. `gone` is called when it has left the screen, but not if it is shown again before that.
    func hide(gone: @escaping () -> Void) {
        self.gone = gone
        showNext = false
        replacing = false
        switch phase {
        case .hidden: finish()
        case .hiding: return
        case .resting: start(.hiding(from: nil))
        case .showing where live == nil: finish()
        case .showing:
            // Not open yet: roll up again. Open but still swinging: rip it off from where it is.
            if time < Motion.landed { phase = .showing(backwards: true) } else { let now = Motion.show(time); phase = .hiding(from: now); time = 0 }
            setDeadline()
        }
    }

    /// Away at once, without a movement.
    func remove() {
        gone = nil
        clear()
    }

    private func start(_ next: Phase) {
        prepareStage()
        guard !reduceMotion, let stage, let screen = window?.screen else { return fade(next) }
        phase = next
        time = 0
        last = nil
        refreshPaper()

        let view = MTKView(frame: bounds, device: stage.kit.device)
        view.autoresizingMask = [.width, .height]
        view.delegate = self
        view.colorPixelFormat = .bgra8Unorm
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.layer?.isOpaque = false
        view.autoResizeDrawable = false
        // As sharp as the graphics card can draw in time. Nobody sees the difference in a moving sheet.
        let fps = stage.kit.device.hasUnifiedMemory && !stage.kit.device.name.contains("Intel") ? screen.maximumFramesPerSecond : 60
        view.preferredFramesPerSecond = fps
        let points = Double(bounds.width * bounds.height) / 1e6
        let scale = min(Double(screen.backingScaleFactor), max(0.75, sqrt(budget(fps) / stage.kit.cost / points)))
        view.drawableSize = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        // The first picture has to come on in the same moment as the still one goes off.
        view.presentsWithTransaction = true
        addSubview(view)
        live?.removeFromSuperview()
        live = view
        setDeadline()
    }

    /// How long one picture may take to draw, shared by the displays.
    private func budget(_ fps: Int) -> Double { 0.66 / Double(max(fps, 30)) / Double(max(NSScreen.screens.count, 1)) }

    private func setDeadline() {
        deadline?.invalidate()
        let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in self?.finish() }
        RunLoop.main.add(timer, forMode: .common)
        deadline = timer
    }

    /// The movement is over: the note hangs, or it is gone.
    private func finish() {
        if case .showing(backwards: false) = phase { return hang() }
        let gone = self.gone, again = showNext
        self.gone = nil
        clear()
        if again { start(.showing(backwards: false)) } else { gone?() }
    }

    private func hang() {
        phase = .resting
        refresh()
        // In one go, so that there is never a picture without a note.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        still.opacity = 1
        still.isHidden = false
        stop()
        CATransaction.commit()
    }

    private func clear() {
        phase = .hidden
        showNext = false
        replacing = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        still.isHidden = true
        still.contents = nil
        stop()
        CATransaction.commit()
    }

    private func stop() {
        deadline?.invalidate()
        deadline = nil
        live?.isPaused = true
        live?.removeFromSuperview()
        live = nil
        stage?.rest()
    }

    /// For Reduce Motion, and for Macs that cannot draw the sheet: a plain fade.
    private func fade(_ next: Phase) {
        let up: Bool
        if case .showing = next { up = true } else { up = false }
        phase = up ? .resting : .hiding(from: nil)
        time = Motion.ripped
        if up {
            refreshPaper() // the new paper, or a preview would think it still has to change it
            refresh()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        still.isHidden = false
        still.opacity = up ? 1 : 0
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = up ? 0 : 1
        fade.toValue = up ? 1 : 0
        fade.duration = 0.25
        still.add(fade, forKey: "fade")
        guard !up else { return }
        deadline?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: false) { [weak self] _ in self?.finish() }
        RunLoop.main.add(timer, forMode: .common)
        deadline = timer
    }

    // MARK: The moving sheet

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard view === live, let stage else { return }
        let now = CACurrentMediaTime()
        // A late picture makes the movement slower instead of making it jump.
        let step = Float(min(now - (last ?? now), 1 / 20))
        let first = last == nil
        last = now

        let pose: (Float) -> Pose
        switch phase {
        case .showing(let backwards):
            time += backwards ? -step * 1.6 : step
            guard backwards ? time > 0 : time < Motion.showLength else { return finish() }
            pose = Motion.show
        case .hiding(let from):
            if showNext && !replacing && time < Motion.ripped {
                time -= step
                if time <= 0 { showNext = false; return hang() }
            } else {
                time += showNext ? step * 2 : step
            }
            guard time < Motion.hideLength(height: Float(room.height) / 70) else { return finish() }
            pose = { t in
                guard let from, t < 0.25 else { return Motion.hide(t) }
                return Pose.mix(from, Motion.hide(t), ease(t, 0, 0.25))
            }
        case .hidden, .resting: return
        }

        guard let drawable = view.currentDrawable, let buffer = stage.kit.queue.makeCommandBuffer() else { return }
        let fps = view.preferredFramesPerSecond, kit = stage.kit
        let pixels = Double(drawable.texture.width * drawable.texture.height) / 1e6
        // Several moments on top of each other are motion blur, for half of the time a picture is up.
        let count = max(1, min(6, Int(budget(fps) / (kit.cost * pixels))))
        let open = 0.5 / Float(fps), t = max(time, 0)
        stage.draw((0..<count).map { pose(t + open * Float($0) / Float(count)) }, into: drawable.texture, stage: room, buffer: buffer)
        buffer.addCompletedHandler { done in
            let took = (done.gpuEndTime - done.gpuStartTime) / pixels / Double(count)
            guard took > 0, took < 1 else { return }
            DispatchQueue.main.async { kit.cost += (took - kit.cost) * 0.15 }
        }
        if first {
            buffer.commit()
            buffer.waitUntilScheduled()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            drawable.present()
            still.isHidden = true
            CATransaction.commit()
            view.presentsWithTransaction = false
        } else {
            buffer.present(drawable)
            buffer.commit()
        }
    }

    // MARK: The still picture

    private func prepareStage() {
        guard let screen = window?.screen ?? NSScreen.main, let device = Self.device(for: screen) else { stage = nil; return }
        if stage?.kit.device.registryID != device.registryID {
            stage = PaperKit.shared(for: device, assets: Self.assets).map { PaperStage(kit: $0) }
        }
    }

    private func refreshPaper() {
        setAccessibilityValue(text)
        if !replacing { colorName = model.colorName }
        guard let stage else { return }
        stage.paper = PaperColor.named(colorName).sheet
        stage.stain = model.coffeeRing ? 1 : 0
        stage.ink = InkColor.named(model.inkName).ink
        stage.kit.write(text, fontName: FontStyle.named(model.styleName).resolvedName)
    }

    /// New words, colours or a new display.
    func refresh() {
        guard let scale = window?.backingScaleFactor else { return }
        if case .hidden = phase { return }
        if case .resting = phase, isPreview, !colorName.isEmpty, colorName != model.colorName {
            replacing = true
            showNext = true
            return start(.hiding(from: nil))
        }
        if live == nil { prepareStage() }
        refreshPaper()
        guard case .resting = phase else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let size = CGSize(width: Self.window.width * zoom, height: Self.window.height * zoom)
        still.frame = NSRect(x: (bounds.midX - size.width / 2).rounded(), y: bounds.maxY - size.height, width: size.width, height: size.height)
        still.contentsScale = scale
        still.contents = picture(scale: scale * zoom) ?? plainPicture(scale: scale * zoom)
        CATransaction.commit()
    }

    /// Drawn once by the graphics card, always as sharp as the display.
    private func picture(scale: CGFloat) -> CGImage? {
        guard let stage else { return nil }
        defer { stage.rest() }
        let w = Int(Self.window.width * scale), h = Int(Self.window.height * scale), device = stage.kit.device
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let texture = device.makeTexture(descriptor: d), let buffer = stage.kit.queue.makeCommandBuffer() else { return nil }
        stage.draw([Pose()], into: texture, stage: Self.window, buffer: buffer)
        if d.storageMode == .managed, let blit = buffer.makeBlitCommandEncoder() { blit.synchronize(resource: texture); blit.endEncoding() }
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.error == nil, let context = Self.canvas(w, h) else { return nil }
        texture.getBytes(context.data!, bytesPerRow: context.bytesPerRow, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return context.makeImage()
    }

    /// The same note without light and grain, for a Mac or a virtual machine without Metal.
    private func plainPicture(scale: CGFloat) -> CGImage? {
        guard let c = Self.canvas(Int(Self.window.width * scale), Int(Self.window.height * scale)) else { return nil }
        func color(_ v: SIMD3<Float>, _ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(v.x), green: CGFloat(v.y), blue: CGFloat(v.z), alpha: alpha) }
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: Self.window.width / 2, y: Self.window.height - 50)
        c.rotate(by: 5 * .pi / 180)
        let sheet = CGRect(x: -350, y: -560, width: 700, height: 560)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 6 * scale, height: -14 * scale), blur: 24 * scale, color: CGColor(gray: 0, alpha: 0.35))
        c.setFillColor(color(PaperColor.named(colorName).sheet))
        c.fill(sheet)
        c.restoreGState()
        if model.coffeeRing {
            c.setStrokeColor(CGColor(srgbRed: 0.42, green: 0.24, blue: 0.10, alpha: 0.35))
            c.setLineWidth(9)
            c.strokeEllipse(in: CGRect(x: 154, y: -546, width: 176, height: 176))
        }
        if let letters = Lettering.draw(text, fontName: FontStyle.named(model.styleName).resolvedName, scale: 2)?.makeImage() {
            c.saveGState()
            c.clip(to: sheet, mask: letters)
            c.setFillColor(color(InkColor.named(model.inkName).ink))
            c.fill(sheet)
            c.restoreGState()
        }
        c.rotate(by: -8 * .pi / 180)
        c.setFillColor(CGColor(gray: 1, alpha: 0.8))
        c.fill(CGRect(x: -108, y: -40, width: 216, height: 86))
        return c.makeImage()
    }

    private static func canvas(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        refresh()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        refresh()
    }
}
