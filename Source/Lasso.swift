import AppKit

// MARK: Working out what was meant

/// Strokes that were drawn together and touch each other are treated as one doodle. The loop is
/// then read generously for a doodle it mostly surrounds, and strictly for everything else.
enum SmartLasso {
    static func pick(_ items: [Item], _ loop: [CGPoint]) -> Set<Int> {
        let path = CGMutablePath(); path.addLines(between: loop); path.closeSubpath()
        let area = path.boundingBoxOfPath
        let near = items.filter { $0.bounds.intersects(area.insetBy(dx: -80, dy: -80)) && !$0.trace.points.isEmpty }
        let inside = near.map { i in
            i.bounds.intersects(area) ? CGFloat(i.trace.points.filter { path.contains($0) }.count) / CGFloat(i.trace.points.count) : 0
        }
        let group = groups(near)
        var share: [Int: (inside: CGFloat, all: CGFloat)] = [:]
        for (n, i) in near.enumerated() {
            let l = i.trace.length, o = share[group[n]] ?? (0, 0)
            share[group[n]] = (o.inside + l * inside[n], o.all + l)
        }

        var chosen = Set(near.indices.filter { inside[$0] >= 0.6 })
        // A doodle that is mostly inside comes along whole, including the ear that pokes out.
        for n in near.indices where !chosen.contains(n) {
            let g = share[group[n]]!, whole = g.inside / g.all
            if whole >= 0.7, inside[n] > 0.04 || near[n].trace.length < g.all * 0.2 { chosen.insert(n) }
        }
        // Something half inside belongs if it is joined to what is already chosen.
        for n in near.indices where !chosen.contains(n) && inside[n] >= 0.35 {
            if chosen.contains(where: { joined(near[$0], near[n]) }) { chosen.insert(n) }
        }
        if chosen.isEmpty, let best = inside.max(), best >= 0.25 {
            chosen = Set(near.indices.filter { inside[$0] >= max(0.25, best * 0.7) })
        }
        return Set(chosen.map { near[$0].id })
    }

    /// The whole doodle under a tap.
    static func doodle(at p: CGPoint, in items: [Item]) -> Set<Int> {
        guard let top = items.last(where: { $0.hit(p, 7) }) else { return [] }
        let g = groups(items), mine = g[items.firstIndex { $0 === top }!]
        return Set(items.indices.filter { g[$0] == mine }.map { items[$0].id })
    }

    private static func groups(_ items: [Item]) -> [Int] {
        var up = Array(items.indices)
        func root(_ i: Int) -> Int { var i = i; while up[i] != i { up[i] = up[up[i]]; i = up[i] }; return i }
        for a in items.indices { for b in items.indices where b > a && root(a) != root(b) {
            if joined(items[a], items[b]) { up[root(a)] = root(b) }
        } }
        return items.indices.map(root)
    }

    private static func joined(_ a: Item, _ b: Item) -> Bool {
        let reach: CGFloat = 26
        if holds(a, b) || holds(b, a) { return true }
        guard a.bounds.insetBy(dx: -reach, dy: -reach).intersects(b.bounds) else { return false }
        let pause = abs(a.born - b.born)
        let small = min(max(a.bounds.width, a.bounds.height), max(b.bounds.width, b.bounds.height))
        let gap = distance(a.trace, b.trace)
        if gap <= 3 { return pause < 30 || a.color == b.color }          // touching
        return pause < 3 && gap <= min(reach, 8 + small * 0.15)           // same burst of drawing, close by
    }

    /// Details drawn inside an outline soon after it, like eyes in a face. An outline that comes
    /// afterwards is a box round something, not part of it.
    private static func holds(_ outer: Item, _ inner: Item) -> Bool {
        guard outer.id < inner.id, inner.born - outer.born < 20, outer.bounds.contains(inner.bounds) else { return false }
        let o = outer.trace.points
        guard o.count > 5, o[0].distance(o[o.count - 1]) < outer.trace.length * 0.2 else { return false }
        let p = CGMutablePath(); p.addLines(between: o); p.closeSubpath()
        return inner.trace.points.allSatisfy { p.contains($0) }
    }

    private static func distance(_ a: Item.Trace, _ b: Item.Trace) -> CGFloat {
        var d = CGFloat.infinity
        guard !a.points.isEmpty, !b.points.isEmpty else { return d }
        for p in a.points { for i in b.points.indices {
            d = min(d, p.distance(toSegment: b.points[max(0, i - 1)], b.points[i]))
        } }
        return d - a.reach - b.reach
    }
}

// MARK: The frame around a selection

/// A box with its own rotation, so the handles turn with the drawing.
struct Pose {
    var rect: CGRect
    var t = CGAffineTransform.identity

    enum Grip: Equatable { case move, turn, corner(Int) }

    var corners: [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)].map { $0.applying(t) }
    }
    var center: CGPoint { CGPoint(x: rect.midX, y: rect.midY).applying(t) }
    func knob(in page: CGRect) -> (from: CGPoint, at: CGPoint) {
        let c = corners, top = CGPoint.mid(c[2], c[3]), low = CGPoint.mid(c[0], c[1])
        func out(_ m: CGPoint, _ o: CGPoint) -> CGPoint { let d = max(0.01, m.distance(o)); return CGPoint(x: m.x + (m.x - o.x) / d * 26, y: m.y + (m.y - o.y) / d * 26) }
        let k = out(top, low)
        return page.insetBy(dx: 12, dy: 12).contains(k) ? (top, k) : (low, out(low, top))
    }
    func grip(at p: CGPoint, in page: CGRect) -> Grip? {
        if knob(in: page).at.distance(p) < 15 { return .turn }
        let near = corners.enumerated().min { $0.element.distance(p) < $1.element.distance(p) }!
        if near.element.distance(p) < 13 { return .corner(near.offset) }
        let q = p.applying(t.inverted()), pad = 6 / max(0.01, t.scale)
        return rect.insetBy(dx: -pad, dy: -pad).contains(q) ? .move : nil
    }
    /// The change made by dragging a grip from one point to another.
    func change(_ g: Grip, from a: CGPoint, to b: CGPoint, snap: Bool) -> CGAffineTransform {
        switch g {
        case .move: return CGAffineTransform(translationX: b.x - a.x, y: b.y - a.y)
        case .turn:
            let c = center, now = atan2(t.b, t.a)
            var turn = atan2(b.y - c.y, b.x - c.x) - atan2(a.y - c.y, a.x - c.x)
            let step: CGFloat = snap ? .pi / 12 : .pi / 2, nearest = ((now + turn) / step).rounded() * step
            if snap || abs(now + turn - nearest) < 0.05 { turn = nearest - now }     // settles when straight
            return CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(rotationAngle: turn)).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
        case .corner(let i):
            let o = corners[(i + 2) % 4], dx = corners[i].x - o.x, dy = corners[i].y - o.y, l = max(1, hypot(dx, dy))
            let s = max(12 / l, 1 + ((b.x - a.x) * dx + (b.y - a.y) * dy) / (l * l))
            return CGAffineTransform(translationX: -o.x, y: -o.y).concatenating(CGAffineTransform(scaleX: s, y: s)).concatenating(CGAffineTransform(translationX: o.x, y: o.y))
        }
    }
    var flip: CGAffineTransform {
        let m = CGAffineTransform(translationX: -rect.midX, y: 0).concatenating(CGAffineTransform(scaleX: -1, y: 1)).concatenating(CGAffineTransform(translationX: rect.midX, y: 0))
        return t.inverted().concatenating(m).concatenating(t)
    }
}

/// Everything drawn on top of the ink while something is selected. While you drag, the picked-up
/// ink is a single layer, so it stays smooth however much is selected.
final class SelectionLayers {
    let root = CALayer()
    private let carried = CALayer(), halo = CALayer(), ink = CALayer()
    private let under = CAShapeLayer(), line = CAShapeLayer(), grips = CAShapeLayer()
    static let blue = RGB(0x4DA3FF)

    init(on host: CALayer) {
        root.zPosition = 10
        carried.anchorPoint = .zero
        [halo, ink].forEach { $0.anchorPoint = .zero; carried.addSublayer($0) }
        for l in [under, line] { l.fillColor = nil; l.lineJoin = .round }
        under.strokeColor = CGColor(gray: 0, alpha: 0.55); under.lineWidth = 2.6
        line.strokeColor = CGColor(gray: 1, alpha: 0.95); line.lineWidth = 1.1
        grips.fillColor = CGColor(gray: 1, alpha: 1); grips.strokeColor = CGColor(gray: 0, alpha: 0.7); grips.lineWidth = 1
        [carried, under, line, grips].forEach(root.addSublayer)
        host.addSublayer(root)
    }
    func remove() { root.removeFromSuperlayer() }

    static func still(_ f: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); f(); CATransaction.commit() }

    func show(_ p: Pose, moving m: CGAffineTransform = .identity, page: CGRect, sight: CGAffineTransform) {
        var q = p; q.t = p.t.concatenating(m).concatenating(sight)
        let box = CGMutablePath(), g = CGMutablePath(), k = q.knob(in: page)
        box.addLines(between: q.corners); box.closeSubpath()
        box.move(to: k.from); box.addLine(to: k.at)
        for c in q.corners { g.addEllipse(in: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)) }
        g.addEllipse(in: CGRect(x: k.at.x - 6, y: k.at.y - 6, width: 12, height: 12))
        SelectionLayers.still {
            carried.setAffineTransform(m.concatenating(sight))
            under.path = box; line.path = box; grips.path = g
        }
    }
    func setHalo(_ items: [Item], _ r: CGRect, scale: CGFloat, space: CGColorSpace) {
        let i = SelectionLayers.picture(r, 1, space) { c in       // a soft glow needs no more detail
            for i in items {
                switch i.kind {
                case .ink(var st, let s):
                    st.color = SelectionLayers.blue; st.texture = 0; st.opacity = 1
                    guard case .chisel = st.nib else { SelectionLayers.outline(c, s); break }
                    Ink.draw(c, s.map { Sample(p: $0.p, r: $0.r + 3, a: 1) }, st, clip: r)
                case .shape(let k, var st, let a, let b, let t):
                    st.color = SelectionLayers.blue; st.line = .solid; st.fill = .outline; st.opacity = 1; st.size += 6 / Double(max(0.05, t.scale))
                    ShapeInk.draw(c, k, st, a, b, t, clip: r)
                case .cut: break
                case .text(let n, let t):
                    let m = CGMutablePath(); m.addRoundedRect(in: n.box.insetBy(dx: -3, dy: -1), cornerWidth: 4, cornerHeight: 4, transform: t)
                    c.addPath(m); c.setFillColor(SelectionLayers.blue.cg()); c.fillPath()
                case .photo(_, let b, let t):
                    let m = CGMutablePath(); m.addRect(b, transform: t)
                    c.addPath(m); c.setStrokeColor(SelectionLayers.blue.cg()); c.setLineWidth(6); c.strokePath()
                }
            }
        }
        SelectionLayers.still { halo.contents = i; halo.frame = r; halo.opacity = 0.38 }
    }
    func setInk(_ items: [Item], _ r: CGRect, scale: CGFloat, space: CGColorSpace) {
        let fits = sqrt(40_000_000 / max(1, r.width * r.height))       // a zoomed-in giant is carried a little softer
        let i = SelectionLayers.picture(r, min(scale, fits), space) { c in
            if fits < scale { for i in items { i.draw(c, in: r) } } else { Pictures.draw(items, c, in: r, scale, space) }
        }
        SelectionLayers.still { ink.contents = i; ink.frame = r; ink.opacity = SelectionLayers.waiting }
    }
    /// The picked-up ink is ready before you grab it, so it follows from the first moment.
    func lift() { SelectionLayers.still { ink.opacity = 1 } }
    /// Too faint to see, but enough that its picture already sits in graphics memory.
    private static let waiting: Float = 0.002
    /// After a plain move the same pictures are still right, just somewhere else.
    func settle(by m: CGAffineTransform) {
        SelectionLayers.still {
            for l in [halo, ink] { l.frame = l.frame.offsetBy(dx: m.tx, dy: m.ty) }
            ink.opacity = SelectionLayers.waiting
        }
    }

    /// A plain line a little wider than the stroke. Far quicker than the exact shape, and only a glow.
    private static func outline(_ c: CGContext, _ s: [Sample]) {
        c.setStrokeColor(blue.cg()); c.setLineCap(.round); c.setLineJoin(.round)
        var i = 0
        while i < s.count {
            let w = (s[i].r / 1.5).rounded() * 1.5
            var j = i
            while j + 1 < s.count, (s[j + 1].r / 1.5).rounded() * 1.5 == w { j += 1 }
            c.setLineWidth((w + 3) * 2)
            c.move(to: s[i].p); c.addLine(to: s[i].p)
            var last = s[i].p
            for k in stride(from: i + 1, through: min(j + 1, s.count - 1), by: 1) where s[k].p.distance(last) > 1.5 || k == min(j + 1, s.count - 1) { c.addLine(to: s[k].p); last = s[k].p }
            c.strokePath()
            i = j + 1
        }
    }

    private static func picture(_ r: CGRect, _ scale: CGFloat, _ space: CGColorSpace, _ f: (CGContext) -> Void) -> CGImage? {
        guard r.width > 0, r.height > 0, r.width < 20000, r.height < 20000 else { return nil }
        let c = Texture.context(Int(r.width * scale), Int(r.height * scale), space)
        c.scaleBy(x: scale, y: scale); c.translateBy(x: -r.minX, y: -r.minY)
        f(c)
        return c.makeImage()
    }
}

// MARK: Selecting and changing

extension CanvasView {
    var picked: [Item] { page.items.filter { selection.contains($0.id) } }
    private func box(_ i: [Item]) -> CGRect { i.reduce(CGRect.null) { $0.union($1.bounds) } }

    func select(_ ids: Set<Int>) {
        finishDrop()
        selection = ids
        if ids.isEmpty { deselect(); return }
        pose = Pose(rect: box(picked).insetBy(dx: -5, dy: -5))
        refreshSelection()
    }
    func deselect() {
        finishDrop()
        let had = marks != nil
        selection = []; marks?.remove(); marks = nil
        if had || state.selected > 0 { onSelection(nil) }
    }
    /// Redraws the highlight and frame after the selected ink changed.
    func refreshSelection() {
        let p = picked
        selection = Set(p.map(\.id))
        guard !p.isEmpty, let layer else { deselect(); return }
        let m = marks ?? SelectionLayers(on: layer)
        marks = m
        // Edges on whole pixels, so the carried ink lies exactly where it was.
        let k = inkDetail, b = box(p), whole = sight.isHome ? b.integral
            : CGRect(x: floor(b.minX * k) / k, y: floor(b.minY * k) / k, width: ceil(b.width * k + 1) / k, height: ceil(b.height * k + 1) / k)
        m.setInk(p, whole, scale: k, space: inkSpace)
        m.setHalo(p, b.insetBy(dx: -5, dy: -5).integral, scale: inkScale, space: inkSpace)
        m.show(pose, page: bounds, sight: sight.t)
        onSelection(seen)
    }
    /// After undo and the like the old frame may no longer fit.
    func reframeSelection() {
        guard !selection.isEmpty else { return }
        select(selection.intersection(page.items.map(\.id)))
    }

    func liftSelection() {
        marks?.lift()
        lifted = selection
        rebuild(box(picked))
        onSelection(nil)
    }
    func dropSelection(_ m: CGAffineTransform) {
        let before = box(picked)
        if !m.isIdentity {
            page.remember()
            page.items = page.items.map { i in
                guard selection.contains(i.id) else { return i }
                let n = i.moved(m); Pictures.carry(i, to: n, m); return n
            }
            pose.t = pose.t.concatenating(m)
        }
        let p = picked, scale = inkDetail, space = inkSpace
        unfinished = before.union(box(p))
        onChange()
        if Pictures.ready(p, scale, space) { finishDrop(moved: m); return }
        // Turned or resized ink is drawn afresh in the background. Until then the carried picture stays put.
        DispatchQueue.global(qos: .userInteractive).async {
            Pictures.prepare(p, scale, space)
            DispatchQueue.main.async { [weak self] in
                guard let s = self, s.unfinished != nil, s.picked.elementsEqual(p, by: ===) else { return }
                s.finishDrop()
            }
        }
    }
    func finishDrop(moved m: CGAffineTransform? = nil) {
        guard let r = unfinished else { return }
        unfinished = nil; lifted = []
        rebuild(r)
        guard let m, m.a == 1, m.b == 0, m.c == 0, m.d == 1, let marks else { refreshSelection(); return }
        marks.settle(by: m); marks.show(pose, page: bounds, sight: sight.t); onSelection(seen)
    }

    private func change(_ tag: String?, _ f: (Item) -> Item) {
        finishDrop()
        guard !selection.isEmpty, !isDrawing else { return }
        let before = box(picked)
        page.remember(tag)
        page.items = page.items.map { selection.contains($0.id) ? f($0) : $0 }
        rebuild(before.union(box(picked)))
        refreshSelection(); onChange()
    }
    func recolourSelection(_ c: RGB) { change("colour") { $0.recoloured(c) } }
    func thickenSelection(_ up: Bool) { change("thickness") { $0.thickened(up ? 1.15 : 1 / 1.15) } }
    func flipSelection() { let f = pose.flip; change(nil) { $0.moved(f) } }
    func deleteSelection() {
        finishDrop()
        guard !selection.isEmpty, !isDrawing else { return }
        let r = box(picked)
        page.remember()
        page.items.removeAll { selection.contains($0.id) }
        deselect(); rebuild(r); onChange()
    }
    func duplicateSelection() {
        finishDrop()
        guard !selection.isEmpty, !isDrawing else { return }
        let k = inkDetail, d = (22 / sight.zoom * k).rounded() / k, shift = CGAffineTransform(translationX: d, y: -d)
        let copies = picked.map { i -> Item in let n = i.moved(shift, fresh: true); Pictures.carry(i, to: n, shift); return n }
        page.remember()
        page.items += copies
        pose.t = pose.t.concatenating(shift)
        selection = Set(copies.map(\.id))
        rebuild(box(copies)); refreshSelection(); onChange()
    }
    /// Puts something new on the page, already selected.
    func add(_ items: [Item]) {
        finishDrop()
        guard !isDrawing, !items.isEmpty else { return }
        page.endStep(); page.remember()
        page.items += items
        rebuild(box(items)); select(Set(items.map(\.id))); onChange()
    }
    func restack(front: Bool) {
        finishDrop()
        guard !selection.isEmpty, !isDrawing else { return }
        let p = picked, rest = page.items.filter { !selection.contains($0.id) }
        page.remember()
        page.items = front ? rest + p : p + rest
        rebuild(box(p)); refreshSelection(); onChange()
    }
    func toggle(at p: CGPoint) {
        guard let i = page.items.last(where: { $0.hit(p, 7 / sight.zoom) }) else { return }
        select(selection.symmetricDifference([i.id]))
    }
}
