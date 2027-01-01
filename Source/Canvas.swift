import AppKit

/// One sheet of drawing with its own history.
final class Page {
    var items: [Item] = [] { didSet { rev += 1 } }
    private(set) var rev = 0               // goes up with every change, so unchanged pages need no saving
    var key = UUID().uuidString            // names the page on disk
    var sight = Sight() { didSet { if sight != oldValue { rev += 1 } } }
    var moves = false                      // board pages can be moved and zoomed
    var near: Sight?                       // where the small board is looking, counted from its upper left corner
    private var past: [[Item]] = [], future: [[Item]] = []
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    struct Snapshot { var items: [Item], past: [[Item]], future: [[Item]]; var key = "", sight = Sight() }
    var snapshot: Snapshot { Snapshot(items: items, past: past, future: future, key: key, sight: sight) }
    init() {}
    init(_ s: Snapshot) { items = s.items; past = s.past; future = s.future; sight = s.sight; if !s.key.isEmpty { key = s.key } }
    private var tag: String?
    /// Call before a change. Repeats of the same tagged change, like dragging through colours, are one step.
    func remember(_ t: String? = nil) {
        if let t, t == tag { return }
        tag = t
        past.append(items); future = []; if past.count > 300 { past.removeFirst() }
    }
    func endStep() { tag = nil }
    /// Both return the area that looks different afterwards.
    func undo() -> CGRect { guard let p = past.popLast() else { return .null }; future.append(items); return swap(p) }
    func redo() -> CGRect { guard let f = future.popLast() else { return .null }; past.append(items); return swap(f) }
    private func swap(_ n: [Item]) -> CGRect {
        tag = nil
        let a = Set(items.map(ObjectIdentifier.init)), b = Set(n.map(ObjectIdentifier.init))
        var r = (items.filter { !b.contains(ObjectIdentifier($0)) } + n.filter { !a.contains(ObjectIdentifier($0)) }).reduce(CGRect.null) { $0.union($1.bounds) }
        if r.isNull { r = .infinite }            // same ink in a different order
        items = n
        return r
    }
}

final class CanvasView: NSView {
    var page = Page() { willSet { finishNote(); deselect() } didSet { cancel(); rebuild(); changed() } }
    var selection: Set<Int> = []
    var pose = Pose(rect: .zero)
    var marks: SelectionLayers?
    var lifted: Set<Int> = []             // being dragged, so left out of the page picture
    var unfinished: CGRect?               // put down, but its new picture is still being drawn
    var onSelection: (Pose?) -> Void = { _ in }
    /// Whether a non-tablet pointer may draw right now.
    var mouseMayDraw: () -> Bool = { true }
    var onChange: () -> Void = {}
    var onBegin: () -> Void = {}
    var onEnd: () -> Void = {}
    var onPressure: (Double) -> Void = { _ in }
    var onSight: () -> Void = {}
    /// A pen button held down: a circle menu follows the pen until it is let go.
    var onMenu: (NSEvent.Phase, CGPoint) -> Void = { _, _ in }
    var onUndo: () -> Void = {}
    var note: NoteEditor?, editing: Item?          // words being typed, and the note they replace
    var onTyping: (Bool) -> Void = { _ in }
    var ruler: Ruler?, onRuler: () -> Void = {}
    private var guide: Ruler.Edge?, guideOff: CGFloat = 0
    let laser = LaserTrail()
    enum Hand { case away, held, once }
    var hand = Hand.away { didSet { if hand != oldValue { aim() } } }      // moving the board instead of drawing

    private enum Live {
        case none
        case ink(StrokeBuilder, fading: PenSettings?)
        case shape(ShapeKind, ShapeSettings, CGPoint, CGPoint)
        case strokes(CGPoint, touched: Bool)
        case area([CGPoint], selects: Bool)
        case grab(Pose.Grip, from: CGPoint, CGAffineTransform)
        case snapped(Snap.Found, ShapeSettings, from: CGPoint)
        case pan(from: CGPoint, Sight)
        case laser
        case ruler(Ruler.Part, from: CGPoint, center: CGPoint, angle: CGFloat)
    }
    private var live = Live.none
    private var bitmap: CGContext?
    private var gliding: Timer?
    private(set) var image: CGImage?
    var state: AppState { .shared }
    private var hover = CGPoint.zero
    private var speed = SpeedPress(), side = PenButton.nothing
    private var trail: [CGPoint] = [], rest: (at: CGPoint, since: TimeInterval) = (.zero, 0), resting: Timer?
    private var rough = false              // zooming: the last picture is stretched until it settles
    private let floating = CALayer()       // that picture, scaled by the graphics chip
    private var base = Sight(), renewing = false
    private var settling: DispatchWorkItem?

    var isDrawing: Bool { if case .none = live { return false }; return true }
    var inkSpace: CGColorSpace { bitmap?.colorSpace ?? Texture.sRGB }
    var inkScale: CGFloat { window?.backingScaleFactor ?? 2 }

    // Ink is kept in page coordinates. While a stroke is being made it is in screen coordinates.
    var sight: Sight { sight(of: page) }
    /// Set on the small board: how high the page is on the whole screen. Its upper left corner is the page's too.
    var pageHeight: CGFloat?
    var home: Sight { pageHeight.map { Sight(y: bounds.height - $0) } ?? Sight() }
    func sight(of p: Page) -> Sight {
        guard pageHeight != nil else { return p.sight }
        guard let n = p.near else { return home }
        return Sight(zoom: n.zoom, x: n.x, y: n.y + bounds.height)
    }
    /// Opening a page here shows all that is on it: at its real size if it fits, else from further away.
    func greet(_ p: Page) {
        guard pageHeight != nil, p.moves else { return }
        let ink = p.items.reduce(CGRect.null) { $0.union($1.bounds) }, view = bounds.applying(sight(of: p).t.inverted())
        guard p.near == nil || p.near.map({ $0.zoom == 1 && $0.x == 0 && $0.y == -pageHeight! }) == true else { return }
        let s = ink.isNull || view.insetBy(dx: -4, dy: -4).contains(ink) ? home : whole(p.items)
        p.near = Sight(zoom: s.zoom, x: s.x, y: s.y - bounds.height)
    }
    var inkDetail: CGFloat { inkScale * sight.zoom }
    var seen: Pose { var p = pose; p.t = pose.t.concatenating(sight.t); return p }
    func onPage(_ p: CGPoint) -> CGPoint { sight.isHome ? p : p.applying(sight.t.inverted()) }
    private func kept(_ i: Item) -> Item { sight.isHome ? i : i.moved(sight.t.inverted()) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }
    required init?(coder: NSCoder) { nil }
    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); allocate() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); allocate() }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); allocate() }

    private func allocate() {
        guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
        let w = Int(bounds.width * inkScale), h = Int(bounds.height * inkScale)
        let space = window?.colorSpace?.cgColorSpace ?? Texture.sRGB
        if let b = bitmap, b.width == w, b.height == h, b.colorSpace == space { return }
        bitmap = Texture.context(w, h, space)
        bitmap?.scaleBy(x: inkScale, y: inkScale)
        layTiles()
        rebuild()
    }

    // MARK: Painting

    // The sheet is made of small pictures, and only those with something new are sent to the screen. Left to
    // itself macOS asks for the whole screen again every hundred or so changes, which shows as a stutter.
    private final class Tile { let rect: CGRect, layer = CALayer(); var ctx: CGContext?, dirty = CGRect.null; init(_ r: CGRect) { rect = r } }
    private var tiles: [Tile] = [], sheet = CALayer(), asking = false
    static let tileSide: CGFloat = 256
    /// How many pictures have been sent, and how many hold anything.
    private(set) var sent = 0
    var filled: Int { tiles.filter { $0.ctx != nil }.count }

    #if SELFTEST
    /// What the small pictures show together.
    var shown: CGImage {
        let k = inkScale, c = Texture.context(Int(bounds.width * k), Int(bounds.height * k), inkSpace)
        for t in tiles { if let i = t.layer.contents { c.draw(i as! CGImage, in: t.rect.applying(CGAffineTransform(scaleX: k, y: k))) } }
        return c.makeImage()!
    }
    #endif
    override var wantsUpdateLayer: Bool { true }
    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set { if newValue, !asking { for t in tiles { t.dirty = t.rect } }; ask(newValue) }
    }
    override func setNeedsDisplay(_ r: NSRect) {
        // macOS turns one kind of request into the other, so only the first is counted.
        if asking { super.setNeedsDisplay(r); return }
        guard !r.isNull else { return }
        var any = false
        for t in tiles { let d = r.intersection(t.rect); if !d.isNull, !d.isEmpty { t.dirty = t.dirty.union(d); any = true } }
        if any { ask(true) }
    }
    private func ask(_ on: Bool) { let was = asking; asking = true; super.needsDisplay = on; asking = was }
    private func layTiles() {
        SelectionLayers.still {
            sheet.sublayers?.forEach { $0.removeFromSuperlayer() }; tiles = []
            sheet.frame = bounds; sheet.zPosition = -1
            if sheet.superlayer !== layer { layer?.insertSublayer(sheet, at: 0) }
            for y in stride(from: 0, to: bounds.height, by: CanvasView.tileSide) { for x in stride(from: 0, to: bounds.width, by: CanvasView.tileSide) {
                let t = Tile(CGRect(x: x, y: y, width: CanvasView.tileSide, height: CanvasView.tileSide).intersection(bounds))
                t.layer.frame = t.rect; t.layer.contentsScale = inkScale; t.layer.contentsGravity = .bottomLeft
                sheet.addSublayer(t.layer); tiles.append(t)
            } }
        }
        needsDisplay = true
    }
    override func updateLayer() {
        let k = inkScale, idle = !isDrawing, space = inkSpace
        var work: [(tile: Tile, area: CGRect)] = []
        SelectionLayers.still {
            for t in tiles where !t.dirty.isNull {
                let d = t.dirty; t.dirty = .null
                // Nothing here at all, so nothing to keep or to show.
                if idle, rough || image == nil || !page.items.contains(where: { onScreen($0.bounds).intersects(t.rect) }) {
                    if t.ctx != nil { t.ctx = nil; t.layer.contents = nil; sent += 1 }
                    continue
                }
                let whole = t.ctx == nil
                // Whole pixels, so an edge is never drawn half twice.
                let px = d.applying(CGAffineTransform(scaleX: k, y: k)).integral
                work.append((t, whole ? t.rect : px.applying(CGAffineTransform(scaleX: 1 / k, y: 1 / k)).intersection(t.rect)))
            }
            guard !work.isEmpty else { return }
            var made = [CGImage?](repeating: nil, count: work.count)
            func make(_ n: Int) -> CGImage? {
                let (t, r) = work[n]
                if t.ctx == nil {
                    let c = Texture.context(Int((t.rect.width * k).rounded()), Int((t.rect.height * k).rounded()), space)
                    c.scaleBy(x: k, y: k); c.translateBy(x: -t.rect.minX, y: -t.rect.minY); t.ctx = c
                }
                show(t.ctx!, r)
                return t.ctx!.makeImage()
            }
            if work.count < 4 { for n in work.indices { made[n] = make(n) } }
            else {
                // Much of the screen at once, as when the board moves: all cores together. They only read.
                nonisolated(unsafe) let make = make
                made.withUnsafeMutableBufferPointer { b in nonisolated(unsafe) let b = b; DispatchQueue.concurrentPerform(iterations: b.count) { b[$0] = make($0) } }
            }
            for (n, w) in work.enumerated() { w.tile.layer.contents = made[n] }
            sent += work.count
        }
    }
    private func show(_ ctx: CGContext, _ r: CGRect) {
        guard !r.isEmpty else { return }
        ctx.saveGState()
        ctx.clip(to: r)
        // Copied, not blended, and only the part that changed.
        let k = inkScale, px = CGRect(x: r.minX * k, y: (bounds.height - r.maxY) * k, width: r.width * k, height: r.height * k).integral
        if let part = page.items.isEmpty || rough ? nil : image?.cropping(to: px) {
            ctx.interpolationQuality = .none
            ctx.setBlendMode(.copy)
            ctx.draw(part, in: CGRect(x: px.minX / k, y: bounds.height - px.maxY / k, width: CGFloat(part.width) / k, height: CGFloat(part.height) / k))
            ctx.setBlendMode(.normal)
        } else { ctx.clear(r) }
        ctx.setShouldAntialias(true)
        switch live {
        case .ink(let b, _): Ink.draw(ctx, b.all, b.style, clip: r)
        case .shape(let k, let st, let a, let b): ShapeInk.draw(ctx, k, st, a, b, clip: r)
        case .snapped(let f, let st, _): ShapeInk.draw(ctx, f.kind, st, f.a, f.b, f.t, clip: r)
        case .area(let pts, _) where pts.count > 1:
            ctx.addLines(between: pts); ctx.closePath()
            let p = ctx.path!
            ctx.setFillColor(CGColor(gray: 0.5, alpha: 0.18)); ctx.fillPath()
            for (c, phase) in [(CGColor(gray: 0.1, alpha: 0.8), 0), (CGColor(gray: 0.95, alpha: 0.9), 5)] as [(CGColor, CGFloat)] {
                ctx.addPath(p); ctx.setStrokeColor(c); ctx.setLineWidth(1.2); ctx.setLineDash(phase: phase, lengths: [5, 5]); ctx.strokePath()
            }
        default: break
        }
        ctx.restoreGState()
    }

    /// Redraws stored ink from its vectors, everywhere or only inside one area.
    func rebuild(_ area: CGRect? = nil) {
        guard let c = bitmap else { return }
        let area = rough ? nil : area
        if rough { rough = false; SelectionLayers.still { floating.removeFromSuperlayer(); floating.contents = nil } }
        let r = (area.map(onScreen) ?? bounds).intersection(bounds).integral
        guard !r.isNull, !r.isEmpty else { return }
        c.saveGState()
        c.clip(to: r); c.clear(r)
        paint(lifted.isEmpty && editing == nil ? page.items : page.items.filter { !lifted.contains($0.id) && $0 !== editing }, c, r)
        c.restoreGState()
        image = c.makeImage()
        setNeedsDisplay(r)
    }
    private func onScreen(_ r: CGRect) -> CGRect { sight.isHome || r.isInfinite || r.isNull ? r : r.applying(sight.t).insetBy(dx: -1, dy: -1) }
    /// Puts ink into the page picture, where you are looking.
    private func paint(_ items: [Item], _ c: CGContext, _ r: CGRect) {
        if sight.isHome { Pictures.draw(items, c, in: r, inkScale, inkSpace); return }
        c.saveGState()
        c.concatenate(sight.t)
        let there = r.applying(sight.t.inverted()).insetBy(dx: -1 / sight.zoom, dy: -1 / sight.zoom)
        Pictures.draw(items, c, in: there, inkDetail, inkSpace, shift: CGPoint(x: sight.x * inkScale, y: sight.y * inkScale))
        c.restoreGState()
    }

    // MARK: Moving about on the board

    func look(_ s: Sight) {
        guard page.moves else { return }
        let was = sight
        let to = s.snapped(inkScale)
        if pageHeight != nil { page.near = Sight(zoom: to.zoom, x: to.x, y: to.y - bounds.height) } else { page.sight = to }
        guard was != sight else { return }
        if !rough {
            rough = true; base = was
            SelectionLayers.still {
                floating.contents = page.items.isEmpty ? nil : image; floating.zPosition = 5; floating.magnificationFilter = .linear; floating.minificationFilter = .linear
                layer?.addSublayer(floating)
            }
            needsDisplay = true
        }
        if rough { float(); renew() } else { rebuild() }
        marks?.show(pose, page: bounds, sight: sight.t)
        if !selection.isEmpty { onSelection(rough || isDrawing ? nil : seen) }
        onSight()
        settling?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.settle() }
        settling = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }
    private func float() { SelectionLayers.still { floating.frame = bounds.applying(base.t.inverted()).applying(sight.t) } }
    /// Keeps the stretched picture from getting too old: what comes into view is filled in while you still zoom.
    private func renew() {
        guard !renewing, base != sight, let b = bitmap else { return }
        renewing = true
        let at = sight, k = inkScale, view = bounds, items = page.items, w = b.width, h = b.height, space = inkSpace, of = page
        DispatchQueue.global(qos: .userInteractive).async {
            let c = Texture.context(w, h, space)
            c.scaleBy(x: k, y: k); c.concatenate(at.t)
            Pictures.stretch(items, c, in: view.applying(at.t.inverted()))
            let i = c.makeImage()
            DispatchQueue.main.async { [weak self] in
                guard let s = self else { return }
                s.renewing = false
                guard s.rough, s.page === of else { return }
                s.base = at; SelectionLayers.still { s.floating.contents = i }
                s.float(); s.renew()
            }
        }
    }
    /// Once the zoom rests, everything in view is drawn afresh in the background and swapped in.
    private func settle() {
        guard rough else { if !selection.isEmpty, !isDrawing { onSelection(seen) }; onChange(); return }
        let at = sight, k = inkDetail, space = inkSpace, view = bounds.applying(at.t.inverted()), items = page.items.filter { $0.bounds.intersects(view) }
        DispatchQueue.global(qos: .userInteractive).async {
            let ready = Pictures.prepare(items, k, space)
            DispatchQueue.main.async { [weak self] in
                guard let s = self, s.rough, s.sight == at else { return }
                withExtendedLifetime(ready) { s.rebuild() }
                if !s.selection.isEmpty { s.refreshSelection() }
                s.onChange()
            }
        }
    }
    /// Glides there. Tapping again while it moves carries on from wherever it is.
    func glide(to end: Sight) {
        gliding?.invalidate()
        let start = sight, t0 = CACurrentMediaTime(), long = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.01 : 0.2
        gliding = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
            guard let s = self else { t.invalidate(); return }
            let x = min(1, (CACurrentMediaTime() - t0) / long), k = CGFloat(1 - pow(1 - x, 3))
            if x >= 1 { t.invalidate(); s.look(end); return }
            let z = start.zoom * pow(end.zoom / start.zoom, k), m = end.zoom == start.zoom ? k : (z - start.zoom) / (end.zoom - start.zoom)
            s.look(Sight(zoom: z, x: start.x + (end.x - start.x) * m, y: start.y + (end.y - start.y) * m))
        }
        RunLoop.main.add(gliding!, forMode: .common)
    }
    private func still() { gliding?.invalidate(); gliding = nil }
    /// The closest look that has everything in it.
    var whole: Sight { whole(page.items) }
    private func whole(_ items: [Item]) -> Sight {
        let b = items.reduce(CGRect.null) { $0.union($1.bounds) }
        guard !b.isNull, b.width > 0, b.height > 0 else { return home }
        let m = pageHeight == nil ? 160 : bounds.height * 0.12
        let z = min(1, max(Sight.range.lowerBound, min((bounds.width - m) / b.width, (bounds.height - m) / b.height)))
        return Sight(zoom: z, x: bounds.midX - b.midX * z, y: bounds.midY - b.midY * z)
    }
    override func scrollWheel(with e: NSEvent) {
        guard page.moves, !isDrawing else { super.scrollWheel(with: e); return }
        still()
        if e.modifierFlags.contains(.command) || e.modifierFlags.contains(.control) {
            look(sight.zoomed(to: sight.zoom * exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.006 : 0.06)), at: place(e)))
        } else {
            let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12
            look(Sight(zoom: sight.zoom, x: sight.x + e.scrollingDeltaX * k, y: sight.y - e.scrollingDeltaY * k))
        }
    }
    override func magnify(with e: NSEvent) {
        guard page.moves, !isDrawing else { return }
        still(); look(sight.zoomed(to: sight.zoom * (1 + e.magnification), at: place(e)))
    }
    override func smartMagnify(with e: NSEvent) { if page.moves, !isDrawing { glide(to: sight == home ? whole : home) } }

    /// Adds something that is already in screen coordinates.
    func place(_ i: Item) { page.endStep(); commit(kept(i)) }
    private func commit(_ item: Item) {
        page.remember()
        page.items.append(item)
        if let c = bitmap { paint([item], c, bounds); image = c.makeImage() }
        setNeedsDisplay(onScreen(item.bounds))
        changed()
    }
    private func erase(_ e: Item) {
        var changed = false, same: [(Item, Item)] = []
        let left = page.items.flatMap { i -> [Item] in
            let o = i.erased(by: e)
            if o.count != 1 || o[0] !== i { changed = true }
            if o.count == 1, o[0] !== i, o[0].isAll(of: i) { same.append((i, o[0])) }
            return o
        }
        Pictures.rub(same, with: e)
        if changed { page.remember(); page.items = left }
        rebuild(e.bounds); self.changed()
    }
    private func changed() { onChange() }

    // MARK: Commands

    func undo() { finishNote(); finishDrop(); guard !isDrawing, page.canUndo else { return }; rebuild(page.undo()); reframeSelection(); changed() }
    func redo() { finishNote(); finishDrop(); guard !isDrawing, page.canRedo else { return }; rebuild(page.redo()); reframeSelection(); changed() }
    func clearAll() {
        cancel(); deselect()
        layer?.sublayers?.filter { $0.name == "fade" }.forEach { $0.removeFromSuperlayer() }
        guard !page.items.isEmpty else { return }
        page.remember(); page.items = []; rebuild(); changed()
    }
    func cancel() {
        finishNote()
        finishDrop()
        still(); resting?.invalidate(); resting = nil; side = .nothing
        if rough { rebuild() }
        if !lifted.isEmpty { live = .none; dropSelection(.identity) }
        live = .none; needsDisplay = true
    }

    // MARK: Drawing

    private func begin(_ p: CGPoint, _ pressure: Double, erase: Bool, _ touch: Touch = Touch()) {
        finishDrop(); still()
        if rough { rebuild() }
        onBegin()
        // Tapping away from a note ends it. Any other tool then carries straight on.
        if note != nil { finishNote(); if state.tool == .text, !erase { return } }
        page.endStep()
        let s = state.s
        let tool = erase ? Tool.eraser(s.lastEraser) : s.tool
        guide = nil
        if let r = ruler {
            if let part = r.part(at: p) { r.held = true; live = .ruler(part, from: p, center: r.center, angle: r.angle); return }
            guideOff = 0
            switch tool {
            case .pen(let k): guideOff = CGFloat(state.pen(k).size) / 2; guide = r.edge(near: p, within: 16 + guideOff)
            case .shape(let k) where k.isOpen: guideOff = CGFloat(s.shape.size) / 2; guide = r.edge(near: p, within: 16 + guideOff)
            case .eraser(.precise), .eraser(.soft): guideOff = CGFloat(s.eraser.size) / 2; guide = r.edge(near: p, within: 16 + guideOff)
            default: break
            }
        }
        let p = guide?.guide(p, off: guideOff) ?? p
        if tool != .lasso { deselect() }
        let pr = CGFloat(s.curve.map(pressure))
        switch tool {
        case .pen(let k):
            var v = state.pen(k)
            if k == .highlighter, s.tilt, let t = touch.turn { v.angle += Double(t) * 180 / .pi }
            let b = CanvasView.builder(k, v)
            live = .ink(b, fading: k == .fading ? v : nil)
            setNeedsDisplay(b.add(p, pr, lean: lean(touch)))
            if s.snapShapes || Tour.shared.step == .circle, k != .fading, k != .airbrush { watchForRest(p) }
        case .shape(let k): live = .shape(k, s.shape, p, p)
        case .text: if let w = words(at: p) { rewrite(w) } else { write(at: p) }
        case .laser: live = .laser; if let l = layer { laser.begin(p, s.laser, in: l, scale: inkScale) }
        case .eraser(.stroke): live = .strokes(p, touched: false); eraseStrokes(to: p)
        case .eraser(.area): live = .area([p], selects: false)
        case .lasso:
            if !selection.isEmpty, state.refining { live = .area([p], selects: true); return }
            if !selection.isEmpty, let g = seen.grip(at: p, in: bounds) { live = .grab(g, from: onPage(p), .identity); liftSelection(); return }
            deselect()
            live = .area([p], selects: true)
        case .eraser(let k):
            var st = InkStyle(color: RGB(0)); st.erases = true
            if k == .soft { st.nib = .spray(CGFloat(s.eraser.strength) * 0.5) }
            let b = StrokeBuilder(style: st, size: s.eraser.size, pressureSize: s.eraser.pressureSize,
                                  pressureOpacity: k == .soft ? 0.6 : 0, smoothing: 0.1)
            live = .ink(b, fading: nil)
            setNeedsDisplay(b.add(p, pr))
        }
    }

    static func builder(_ k: PenKind, _ v: PenSettings) -> StrokeBuilder {
        var st = InkStyle(color: v.color)
        st.opacity = CGFloat(v.opacity)
        if [.pen, .pencil, .brush].contains(k) { st.texture = CGFloat(v.texture) }
        if k == .highlighter { st.nib = .chisel(CGFloat(v.angle) * .pi / 180) }
        if k == .airbrush { st.nib = .spray(CGFloat(v.flow) * 0.6) }
        return StrokeBuilder(style: st, size: v.size, pressureSize: v.pressureSize,
                             pressureOpacity: k == .fading ? 0 : v.pressureOpacity, smoothing: v.smoothing)
    }

    /// Leaning the pen over shades with its side, for tools where that means something.
    private func lean(_ t: Touch) -> CGFloat {
        guard t.lean > 0, state.s.tilt, case .pen(let k) = state.s.tool, k == .pencil || k == .brush else { return 0 }
        return CGFloat(t.lean)
    }
    /// When the pen rests at the end of a rough shape, the clean one takes its place.
    private func watchForRest(_ p: CGPoint) {
        trail = [p]; rest = (p, CACurrentMediaTime())
        resting?.invalidate()
        resting = Timer(timeInterval: 0.05, repeats: true) { [weak self] t in
            guard let s = self, case .ink(let b, _) = s.live else { t.invalidate(); return }
            guard CACurrentMediaTime() - s.rest.since > 0.42 else { return }
            s.rest.since = .infinity                 // asked once for each rest
            guard let f = Snap.read(s.trail) else { return }
            t.invalidate()
            let all = b.all, wide = all.map(\.r).reduce(0, +) / CGFloat(max(1, all.count)) * 2
            var st = ShapeSettings()
            st.color = b.style.color; st.opacity = Double(b.style.opacity); st.size = min(60, max(1, Double(wide)))
            s.live = .snapped(f, st, from: s.rest.at); s.needsDisplay = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        RunLoop.main.add(resting!, forMode: .common)
    }

    private func move(_ p: CGPoint, _ pressure: Double, _ flags: NSEvent.ModifierFlags, _ touch: Touch = Touch()) {
        let p = guide?.guide(p, off: guideOff) ?? p
        switch live {
        case .none: return
        case .ink(let b, _):
            setNeedsDisplay(b.add(p, CGFloat(state.s.curve.map(pressure)), lean: lean(touch)))
            if resting != nil {
                trail.append(p)
                if rest.at.distance(p) > 3.5 { rest = (p, CACurrentMediaTime()) }
            }
        case .snapped(var f, let st, let from):
            guard f.kind.isOpen, from.distance(p) > 7 else { return }      // the end of a line can still be placed
            f.b = flags.contains(.shift) ? ShapeInk.constrain(f.kind, f.a, p) : p
            live = .snapped(f, st, from: from); needsDisplay = true
        case .pan(let from, let was): look(Sight(zoom: was.zoom, x: was.x + p.x - from.x, y: was.y + p.y - from.y))
        case .shape(let k, let st, let a, let old):
            let q = flags.contains(.shift) != st.regular ? ShapeInk.constrain(k, a, p) : p
            live = .shape(k, st, a, q)
            setNeedsDisplay(ShapeInk.bounds(k, st, a, old).union(ShapeInk.bounds(k, st, a, q)))
        case .strokes: eraseStrokes(to: p)
        case .laser: laser.add(p)
        case .ruler(let part, let from, let c, let a):
            guard let r = ruler else { return }
            if part == .middle {
                let b = bounds.insetBy(dx: 30, dy: 30)
                r.center = CGPoint(x: min(b.maxX, max(b.minX, c.x + p.x - from.x)), y: min(b.maxY, max(b.minY, c.y + p.y - from.y)))
            } else {
                let turned = remainder(atan2(p.y - c.y, p.x - c.x) - atan2(from.y - c.y, from.x - c.x), 2 * .pi)
                r.angle = Ruler.settle(a + turned)
            }
            onRuler()
        case .area(var pts, let selects):
            guard pts.last!.distance(p) > 2 else { return }
            pts.append(p); live = .area(pts, selects: selects); needsDisplay = true
        case .grab(let g, let from, _):
            let p = onPage(p), k = inkDetail
            var m = from.distance(p) * sight.zoom < 1.5 ? .identity : pose.change(g, from: from, to: p, snap: flags.contains(.shift))
            if g == .move { m.tx = (m.tx * k).rounded() / k; m.ty = (m.ty * k).rounded() / k }     // whole pixels stay sharp
            live = .grab(g, from: from, m)
            marks?.show(pose, moving: m, page: bounds, sight: sight.t)
        }
    }

    private func end() {
        let was = live
        resting?.invalidate(); resting = nil; guide = nil
        switch was {
        case .none: return
        case .ink(let b, let fading):
            let d = b.finish()
            live = .none
            if let v = fading { fade(b.samples, b.style, v); setNeedsDisplay(Ink.bounds(b.samples[...], b.style)) }
            else if b.style.erases { erase(kept(Item(.ink(b.style, b.samples)))); setNeedsDisplay(d) }
            else { commit(kept(Item(.ink(b.style, b.samples)))); setNeedsDisplay(d); if b.samples.count > 5 { Tour.shared.drew(snapped: false) } }
        case .shape(let k, let st, let a, let b):
            live = .none
            if a.distance(b) > 2 { commit(kept(Item(.shape(k, st, a, b, .identity)))) } else { needsDisplay = true }
        case .snapped(let f, let st, _): live = .none; commit(kept(Item(.shape(f.kind, st, f.a, f.b, f.t)))); needsDisplay = true; Tour.shared.drew(snapped: true)
        case .pan:
            live = .none; if hand == .once { hand = .away } else { aim() }
            if !selection.isEmpty { onSelection(seen) }
        case .strokes: live = .none
        case .laser: live = .none; laser.end()
        case .ruler: live = .none; ruler?.held = false
        case .area(let pts, let selects):
            live = .none; needsDisplay = true
            let far = pts.map { $0.distance(pts[0]) }.max() ?? 0
            if selects { finishLasso(pts, tap: far < 8) }
            else if pts.count > 2, !page.items.isEmpty {
                let m = CGMutablePath(); m.addLines(between: pts); m.closeSubpath()
                erase(kept(Item(.cut(m))))
            }
        case .grab(_, _, let m): live = .none; dropSelection(m)
        }
        onEnd()
    }

    private func finishLasso(_ pts: [CGPoint], tap: Bool) {
        let pts = pts.map(onPage)
        if state.refining, !selection.isEmpty {
            if tap { toggle(at: pts[0]) } else { select(selection.union(SmartLasso.pick(page.items, pts))) }
        } else {
            select(tap ? SmartLasso.doodle(at: pts[0], in: page.items) : SmartLasso.pick(page.items, pts))
        }
    }

    private func eraseStrokes(to p: CGPoint) {
        guard case .strokes(let from, var touched) = live else { return }
        let r = CGFloat(state.s.eraser.size) / 2 * 0.8, n = max(1, Int(from.distance(p) / max(2, r / 2)))
        var gone = CGRect.null
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n), q = CGPoint(x: from.x + (p.x - from.x) * t, y: from.y + (p.y - from.y) * t)
            let hits = page.items.filter { $0.hit(onPage(q), r / sight.zoom) }
            guard !hits.isEmpty else { continue }
            if !touched { page.remember(); touched = true }
            page.items.removeAll { x in hits.contains { $0 === x } }
            for h in hits { gone = gone.union(h.bounds) }
        }
        live = .strokes(p, touched: touched)
        if !gone.isNull { rebuild(gone); changed() }
    }

    private func fade(_ s: [Sample], _ st: InkStyle, _ v: PenSettings) {
        let l = CAShapeLayer()
        l.name = "fade"
        l.path = Ink.path(s, st.nib)
        l.fillColor = st.color.cg(st.opacity)
        l.contentsScale = inkScale
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer?.addSublayer(l)
        CATransaction.commit()
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1; a.toValue = 0; a.duration = v.fadeTime
        a.beginTime = CACurrentMediaTime() + v.fadeAfter
        a.timingFunction = CAMediaTimingFunction(name: .easeIn)
        a.fillMode = .both; a.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        l.add(a, forKey: "fade")
        CATransaction.commit()
    }

    // MARK: Events

    static func isPen(_ e: NSEvent) -> Bool { Stylus.shared.isPen(e) }
    private func place(_ e: NSEvent) -> CGPoint {
        if e.window != nil { return convert(e.locationInWindow, from: nil) }
        guard let window else { return .zero }
        return convert(window.convertPoint(fromScreen: e.locationInWindow), from: nil)
    }
    private func pressure(_ e: NSEvent, _ t: Touch, floor: Double = 0) -> Double {
        if let p = t.pressure { onPressure(max(floor, p)); return max(floor, p) }
        guard t.isPen || state.s.speedWidth else { return 0.7 }
        return max(floor, speed.next(place(e), e.timestamp))
    }
    // A stroke belongs to whichever started it. The other one can neither bend it nor end it.
    private var byPen = true, lastOwn = 0.0
    private func own(_ e: NSEvent) -> Bool { guard isDrawing else { return true }; if CanvasView.isPen(e) == byPen { lastOwn = CACurrentMediaTime(); return true }; return false }
    /// The other one was let go. If nothing more comes from the one drawing, its own release was lost.
    private func doubt() {
        let since = lastOwn
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let s = self, s.isDrawing, s.lastOwn == since, !Stage.real || NSEvent.pressedMouseButtons == 0 else { return }
            s.end(); s.onPressure(0)
        }
    }
    private func down(_ e: NSEvent, erase: Bool) {
        let t = Stylus.shared.read(e)
        guard !isDrawing, t.isPen || mouseMayDraw() || !erase && ruler?.part(at: place(e)) != nil else { if note != nil { finishNote() }; return }
        byPen = t.isPen; lastOwn = CACurrentMediaTime()
        if hand != .away, page.moves { grabPage(e); return }
        // Twice on words with the lasso opens them.
        if e.clickCount == 2, state.tool == .lasso, !erase, let w = words(at: place(e)) { rewrite(w); return }
        speed = SpeedPress()
        begin(place(e), pressure(e, t, floor: erase ? 0.5 : 0), erase: erase || t.eraser, t)
    }
    private func drag(_ e: NSEvent, floor: Double) {
        guard isDrawing, own(e) else { return }
        let t = Stylus.shared.read(e)
        move(place(e), pressure(e, t, floor: floor), e.modifierFlags, t)
    }
    private func grabPage(_ e: NSEvent) { still(); onBegin(); live = .pan(from: place(e), sight); NSCursor.closedHand.show() }
    override func mouseDown(with e: NSEvent) { down(e, erase: false) }
    override func mouseDragged(with e: NSEvent) { hover = place(e); drag(e, floor: 0) }
    override func mouseUp(with e: NSEvent) { guard own(e) else { doubt(); return }; end(); onPressure(0) }
    override func rightMouseDown(with e: NSEvent) { press(state.s.penButton, e) }
    override func rightMouseDragged(with e: NSEvent) { hold(e) }
    override func rightMouseUp(with e: NSEvent) { letGo(e) }
    override func otherMouseDown(with e: NSEvent) { press(state.s.otherButton, e) }
    override func otherMouseDragged(with e: NSEvent) { hold(e) }
    override func otherMouseUp(with e: NSEvent) { letGo(e) }

    // The buttons on the pen's barrel
    private func press(_ b: PenButton, _ e: NSEvent) {
        guard !isDrawing, side == .nothing else { return }
        switch b {
        case .erase: down(e, erase: true)
        case .hand: if page.moves, CanvasView.isPen(e) || mouseMayDraw() { byPen = CanvasView.isPen(e); lastOwn = CACurrentMediaTime(); grabPage(e) }
        case .menu: if CanvasView.isPen(e) || mouseMayDraw() { side = .menu; onMenu(.began, screen(e)) }
        case .undo: if CanvasView.isPen(e) || mouseMayDraw() { onUndo() }
        case .nothing: break
        }
    }
    private func hold(_ e: NSEvent) { if side == .menu { onMenu(.changed, screen(e)) } else { drag(e, floor: 0.5) } }
    private func letGo(_ e: NSEvent) {
        if side == .menu { side = .nothing; onMenu(.ended, screen(e)) } else { guard own(e) else { doubt(); return }; end() }
        onPressure(0)
    }
    private func screen(_ e: NSEvent) -> CGPoint { window?.convertPoint(toScreen: convert(place(e), to: nil)) ?? .zero }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    private func aim() { if hand != .away, page.moves { NSCursor.openHand.show() } else { Pointer.current().show() } }
    override func cursorUpdate(with event: NSEvent) { aim() }
    override func mouseEntered(with event: NSEvent) { aim() }
    override func mouseMoved(with event: NSEvent) {
        // Moving with nothing pressed: the release was lost.
        if isDrawing { if own(event) { end(); onPressure(0) }; return }
        if hand != .away, page.moves || ruler?.part(at: place(event)) != nil { NSCursor.openHand.show() }
        else if ruler?.part(at: place(event)) != nil { NSCursor.openHand.show() }
        else if state.tool == .lasso, !selection.isEmpty, !state.refining, seen.grip(at: place(event), in: bounds) == .move { NSCursor.openHand.show() }
        else { Pointer.current().show() }
    }
}

/// A ring the size of the nib, used as the real system cursor so it never lags.
enum Pointer {
    private static func dot(_ s: LaserSettings) -> NSCursor {
        let key = "laser \(s.color) \(s.size)"
        if let l = last, l.key == key { return l.cursor }
        let d = CGFloat(s.size), side = ceil(d * 2.2) + 4, c = side / 2
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            for (k, a) in [(2.0, 0.2), (1.5, 0.25), (1, 1), (0.4, 1)] as [(CGFloat, CGFloat)] {
                (k < 1 ? LaserTrail.hot(s.color).ns : s.color.ns.withAlphaComponent(a)).setFill()
                NSBezierPath(ovalIn: NSRect(x: c - d * k / 2, y: c - d * k / 2, width: d * k, height: d * k)).fill()
            }
            return true
        }
        let cur = NSCursor(image: img, hotSpot: NSPoint(x: c, y: c))
        last = (key, cur)
        return cur
    }
    private static var last: (key: String, cursor: NSCursor)?
    static func current() -> NSCursor {
        let st = AppState.shared
        var d = CGFloat(st.size), cross = false
        if st.tool == .text { return .iBeam }
        if st.tool == .laser { return dot(st.s.laser) }
        switch st.tool {
        case .shape, .eraser(.area), .lasso: cross = true
        case .pen: break
        case .eraser, .text, .laser: break
        }
        d = min(120, max(5, d))
        let key = "\(cross) \(Int(d * 2))"
        if let l = last, l.key == key { return l.cursor }
        let side = cross ? 23 : ceil(d) + 5, c = side / 2
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let p = NSBezierPath()
            if cross {
                p.move(to: NSPoint(x: c, y: 2)); p.line(to: NSPoint(x: c, y: side - 2))
                p.move(to: NSPoint(x: 2, y: c)); p.line(to: NSPoint(x: side - 2, y: c))
            } else { p.appendOval(in: NSRect(x: c - d / 2, y: c - d / 2, width: d, height: d)) }
            NSColor(white: 0.08, alpha: 0.65).setStroke(); p.lineWidth = 2.6; p.stroke()
            NSColor(white: 1, alpha: 0.95).setStroke(); p.lineWidth = 1.1; p.stroke()
            return true
        }
        let cur = NSCursor(image: img, hotSpot: NSPoint(x: c, y: c))
        last = (key, cur)
        return cur
    }

    /// macOS only lets the front app change the cursor. This lets the overlay do it without
    /// taking focus from the app underneath. If a macOS update drops it, the arrow is shown instead.
    static func allowInBackground() {
        typealias Main = @convention(c) () -> Int32
        typealias SetProp = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let h = dlopen(nil, RTLD_LAZY), let a = dlsym(h, "CGSMainConnectionID"), let b = dlsym(h, "CGSSetConnectionProperty") else { return }
        let id = unsafeBitCast(a, to: Main.self)()
        _ = unsafeBitCast(b, to: SetProp.self)(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}
