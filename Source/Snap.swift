import CoreGraphics

/// Works out which clean shape a rough stroke was meant to be, or that it was not meant as one.
enum Snap {
    struct Found { var kind: ShapeKind, a: CGPoint, b: CGPoint, t = CGAffineTransform.identity }

    static func read(_ raw: [CGPoint]) -> Found? {
        let p = even(raw, 96)
        guard p.count > 20 else { return nil }
        let xs = p.map(\.x), ys = p.map(\.y), size = hypot(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        guard size > 24 else { return nil }
        let length = zip(p, p.dropFirst()).reduce(0) { $0 + $1.0.distance($1.1) }
        if let l = line(p, length) { return l }
        if let a = arrow(p, length) { return a }
        guard p[0].distance(p[p.count - 1]) < min(length * 0.2, size * 0.36) else { return nil }
        return closed(p, size, length)
    }

    // MARK: Open

    private static func bend(_ p: ArraySlice<CGPoint>) -> CGFloat {
        let a = p.first!, b = p.last!
        return (p.map { $0.distance(toSegment: a, b) }.max() ?? 0) / max(1, a.distance(b))
    }
    /// Nearly level or upright lines become exactly so.
    private static func level(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let t = atan2(b.y - a.y, b.x - a.x), q = (t / (.pi / 2)).rounded() * .pi / 2
        guard abs(t - q) < 0.075 else { return b }
        let d = a.distance(b)
        return CGPoint(x: a.x + (cos(q) * d).rounded(), y: a.y + (sin(q) * d).rounded())
    }
    private static func line(_ p: [CGPoint], _ length: CGFloat) -> Found? {
        let a = p[0], b = p[p.count - 1]
        guard a.distance(b) > length * 0.93, bend(p[...]) < 0.055 else { return nil }
        return Found(kind: .line, a: a, b: level(a, b))
    }
    /// A straight shaft, then a head drawn without lifting: back along one side, and often the other.
    private static func arrow(_ p: [CGPoint], _ length: CGFloat) -> Found? {
        let a = p[0], far = p.indices.max { p[$0].distance(a) < p[$1].distance(a) }!
        guard far > 10, far < p.count - 4 else { return nil }
        let tip = p[far], shaft = a.distance(tip), rest = p[far...]
        let head = zip(rest, rest.dropFirst()).reduce(0) { $0 + $1.0.distance($1.1) }
        guard bend(p[0...far]) < 0.07, head > shaft * 0.09, head < shaft * 1.7 else { return nil }
        let reach = rest.map { $0.distance(tip) }.max()!, side = rest.map { $0.distance(toSegment: a, tip) }.max()!
        guard reach < shaft * 0.55, side > shaft * 0.035, side > 4 else { return nil }
        return Found(kind: .arrow, a: a, b: level(a, tip))
    }

    // MARK: Closed

    private static func closed(_ p: [CGPoint], _ size: CGFloat, _ length: CGFloat) -> Found? {
        // Every shape is tried at every angle. The upright version is kept unless turning clearly helps.
        var best: (score: CGFloat, found: Found)?
        func offer(_ s: CGFloat, _ f: Found) { if s < (best?.score ?? .infinity) { best = (s, f) } }
        let c = middle(p)
        for step in 0..<18 {
            let turn = CGFloat(step) * .pi / 36 - .pi / 4 + .pi / 36        // -40° ... 45°
            let t = about(c, turn), q = p.map { $0.applying(t.inverted()) }
            let r = frame(q), cost: CGFloat = abs(turn) < 0.13 ? 1 : 1.3
            guard r.width > 8, r.height > 8 else { continue }
            let near = abs(turn) < 0.13, use = near ? CGAffineTransform.identity : t
            let box = near ? frame(p) : r
            func square(_ within: CGFloat) -> CGRect {
                guard abs(box.width / box.height - 1) < within else { return box }
                let s = (box.width + box.height) / 2
                return CGRect(x: box.midX - s / 2, y: box.midY - s / 2, width: s, height: s)
            }
            func give(_ k: ShapeKind, _ miss: CGFloat, _ extra: CGFloat, _ b: CGRect, _ m: CGAffineTransform) {
                offer(miss / size * cost * extra, Found(kind: k, a: CGPoint(x: b.minX, y: b.minY), b: CGPoint(x: b.maxX, y: b.maxY), t: m))
            }
            let round = square(0.16)
            // A circle looks the same turned, so it never needs to be.
            give(.ellipse, off(q, ellipse(r)), 1, round, round.width == round.height ? .identity : use)
            give(.rectangle, off(q, corners(r)), 1, square(0.09), use)
            if near { give(.diamond, off(q, [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]), 1, square(0.09), use) }
            // Triangles point up, down or sideways.
            for k in 0..<4 {
                let m = about(CGPoint(x: r.midX, y: r.midY), CGFloat(k) * .pi / 2), v = q.map { $0.applying(m.inverted()) }, b = frame(v)
                let tri = [CGPoint(x: b.minX, y: b.minY), CGPoint(x: b.maxX, y: b.minY), CGPoint(x: b.midX, y: b.maxY)]
                give(.triangle, off(v, tri), 1.05, b, m.concatenating(t))
            }
        }
        guard let b = best, b.score < 0.034 else { return nil }
        return b.found
    }

    private static func about(_ c: CGPoint, _ turn: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(CGAffineTransform(rotationAngle: turn)).concatenating(CGAffineTransform(translationX: c.x, y: c.y))
    }
    private static func middle(_ p: [CGPoint]) -> CGPoint { let r = frame(p); return CGPoint(x: r.midX, y: r.midY) }
    private static func frame(_ p: [CGPoint]) -> CGRect {
        let x = p.map(\.x), y = p.map(\.y)
        return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!)
    }
    private static func corners(_ r: CGRect) -> [CGPoint] { [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)] }
    private static func ellipse(_ r: CGRect) -> [CGPoint] {
        (0..<40).map { let t = CGFloat($0) / 40 * 2 * .pi; return CGPoint(x: r.midX + cos(t) * r.width / 2, y: r.midY + sin(t) * r.height / 2) }
    }
    /// How far the stroke strays from an outline, and the outline from the stroke, on average.
    private static func off(_ p: [CGPoint], _ o: [CGPoint]) -> CGFloat {
        let a = p.reduce(0) { s, q in s + o.indices.map { q.distance(toSegment: o[$0], o[($0 + 1) % o.count]) }.min()! } / CGFloat(p.count)
        // Corners the stroke never reached count against the shape.
        let few = o.count > 8 ? stride(from: 0, to: o.count, by: 5).map { o[$0] } : o
        let b = few.reduce(0) { s, q in s + p.map { q.distance($0) }.min()! } / CGFloat(few.count)
        return a + b * 0.28
    }

    static func even(_ p: [CGPoint], _ n: Int) -> [CGPoint] {
        guard p.count > 1 else { return p }
        let m = CGMutablePath(); m.addLines(between: p)
        return m.spaced(n)
    }
}

/// A clean shape, drawn by the pen that drew the rough one: the same grain, nib, width and strength.
struct Tidied {
    var found: Snap.Found { didSet { kind = Tidied.made(found, style, pen) } }
    private(set) var kind: ItemKind
    private let style: InkStyle, pen: Sample

    init(_ f: Snap.Found, like rough: [Sample], _ st: InkStyle) {
        let n = CGFloat(max(1, rough.count))
        found = f; style = st
        pen = Sample(p: .zero, r: max(0.5, rough.map(\.r).reduce(0, +) / n), a: rough.map(\.a).reduce(0, +) / n)
        kind = Tidied.made(f, st, pen)
    }

    func draw(_ ctx: CGContext, clip: CGRect) {
        switch kind {
        case .ink(let st, let s): Ink.draw(ctx, s, st, clip: clip)
        case .shape(let k, let st, let a, let b, let t): ShapeInk.draw(ctx, k, st, a, b, t, clip: clip)
        default: break
        }
    }

    private static func made(_ f: Snap.Found, _ st: InkStyle, _ pen: Sample) -> ItemKind {
        if case .round = st.nib, st.texture <= 0.01, pen.a > 0.985 {      // an even line is the same either way
            return .shape(f.kind, ShapeSettings(color: st.color, size: Double(min(60, pen.r * 2)), opacity: Double(st.opacity)), f.a, f.b, f.t)
        }
        let line = ShapeInk.line(f.kind, width: pen.r * 2, f.a, f.b).map { $0.applying(f.t) }, step = max(1.5, pen.r * 0.5)
        var s = [Sample(p: line[0], r: pen.r, a: pen.a)]
        for (a, b) in zip(line, line.dropFirst()) {
            let n = max(1, Int((a.distance(b) / step).rounded(.up)))
            for i in 1...n { let t = CGFloat(i) / CGFloat(n); s.append(Sample(p: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), r: pen.r, a: pen.a)) }
        }
        return .ink(st, s)
    }
}
