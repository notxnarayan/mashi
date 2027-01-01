import AppKit

// Vector strokes in, crisp ink out. Everything is Core Graphics in screen points.

struct Sample { var p: CGPoint; var r: CGFloat; var a: CGFloat }

struct InkStyle {
    enum Nib { case round, chisel(CGFloat), spray(CGFloat) }   // angle in radians / flow
    var color: RGB
    var opacity: CGFloat = 1
    var texture: CGFloat = 0
    var nib: Nib = .round
    var erases = false
    var grain = CGAffineTransform.identity   // keeps the paper grain fixed to ink that is moved
}

enum ItemKind {
    case ink(InkStyle, [Sample])
    case shape(ShapeKind, ShapeSettings, CGPoint, CGPoint, CGAffineTransform)
    case cut(CGPath)
    case photo(Photo, CGRect, CGAffineTransform)
    case text(Note, CGAffineTransform)
}

/// A picture on the page. Its file form is made once and shared by every copy and undo step.
final class Photo {
    let image: CGImage
    private var made: Data?
    private let lock = NSLock()
    init(_ i: CGImage, data: Data? = nil) { image = i; made = data }
    convenience init?(data: Data) {
        guard let s = CGImageSourceCreateWithData(data as CFData, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        self.init(i, data: data)
    }
    var data: Data {
        lock.lock(); defer { lock.unlock() }
        if let made { return made }
        let d = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) ?? Data()
        made = d
        return d
    }
}

/// One stroke or shape. Eraser marks are kept with the ink they cut, so they travel with it.
final class Item {
    let id: Int                     // survives moving, recolouring and undo
    let kind: ItemKind
    let cuts: [Item]
    let born: TimeInterval
    let bounds: CGRect
    private static var count = 0

    init(_ kind: ItemKind, cuts: [Item] = [], id: Int? = nil, born: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        self.kind = kind; self.cuts = cuts; self.born = born
        if let id { self.id = id; Item.count = max(Item.count, id) } else { Item.count += 1; self.id = Item.count }
        switch kind {
        case .ink(let st, let s): bounds = Ink.bounds(s[...], st)
        case .shape(let k, let st, let a, let b, let t): bounds = ShapeInk.bounds(k, st, a, b).applying(t)
        case .cut(let p): bounds = p.boundingBoxOfPath.insetBy(dx: -2, dy: -2)
        case .photo(_, let r, let t): bounds = r.applying(t).insetBy(dx: -1, dy: -1)
        case .text(let n, let t): bounds = n.box.insetBy(dx: -n.style.size * 0.15, dy: -2).applying(t).insetBy(dx: -1, dy: -1)
        }
    }

    /// The same ink, not a piece of it: only its cuts differ.
    func isAll(of o: Item) -> Bool {
        guard case .ink(_, let a) = kind, case .ink(_, let b) = o.kind else { return bounds == o.bounds }
        return a.count == b.count && bounds == o.bounds
    }
    /// How much there is to draw.
    var weight: Int { var n = 0; if case .ink(_, let s) = kind { n = s.count }; return cuts.reduce(n) { $0 + $1.weight } }

    func draw(_ ctx: CGContext, in clip: CGRect) {
        let r = bounds.intersection(clip)
        guard !r.isNull, !r.isEmpty else { return }
        let mine = cuts.filter { $0.bounds.intersects(r) }
        if mine.isEmpty { ink(ctx, r); return }
        ctx.saveGState()
        ctx.clip(to: r)
        ctx.beginTransparencyLayer(in: r, auxiliaryInfo: nil)
        ink(ctx, r)
        for c in mine { c.ink(ctx, r) }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
    private func ink(_ ctx: CGContext, _ r: CGRect) {
        switch kind {
        case .ink(let st, let s): Ink.draw(ctx, s, st, clip: r)
        case .shape(let k, let st, let a, let b, let t): ShapeInk.draw(ctx, k, st, a, b, t, clip: r)
        case .cut(let p):
            ctx.saveGState(); ctx.setBlendMode(.clear); ctx.addPath(p); ctx.fillPath(); ctx.restoreGState()
        case .photo(let i, let b, let t):
            ctx.saveGState(); ctx.clip(to: r); ctx.concatenate(t); ctx.interpolationQuality = .high; ctx.draw(i.image, in: b); ctx.restoreGState()
        case .text(let n, let t): ctx.saveGState(); ctx.clip(to: r); n.draw(ctx, t); ctx.restoreGState()
        }
    }

    func hit(_ q: CGPoint, _ radius: CGFloat) -> Bool {
        guard bounds.insetBy(dx: -radius, dy: -radius).contains(q), !cuts.contains(where: { $0.covers(q) }) else { return false }
        switch kind {
        case .ink(_, let s):
            for i in s.indices {
                let a = s[max(0, i - 1)], b = s[i]
                if q.distance(toSegment: a.p, b.p) <= max(a.r, b.r) + radius { return true }
            }
            return false
        case .shape(let k, let st, let a, let b, let t):
            let p = ShapeInk.path(k, st, a, b), z = max(0.01, t.scale), l = q.applying(t.inverted())
            if st.fill != .outline, !k.isOpen, p.contains(l) { return true }
            return p.copy(strokingWithWidth: st.size + radius * 2 / z, lineCap: .round, lineJoin: .round, miterLimit: 4).contains(l)
        case .cut: return false
        case .photo(_, let r, let t): let z = radius / max(0.01, t.scale); return r.insetBy(dx: -z, dy: -z).contains(q.applying(t.inverted()))
        case .text(let n, let t): let z = radius / max(0.01, t.scale); return n.box.insetBy(dx: -z, dy: -z).contains(q.applying(t.inverted()))
        }
    }

    // MARK: Erasing

    private var isSoft: Bool { if case .ink(let st, _) = kind, case .spray = st.nib { return true }; return false }

    /// Which pieces of this stroke lie near a point, so an erasure is not searched from end to end each time.
    private struct Near {
        var cell: CGFloat = 24, cells: [Int64: [Int32]] = [:]
        func key(_ x: CGFloat, _ y: CGFloat) -> Int64 { Int64(Int32(clamping: Int(floor(x / cell)))) << 32 | Int64(UInt32(bitPattern: Int32(clamping: Int(floor(y / cell))))) }
        func at(_ q: CGPoint) -> [Int32] { cells[key(q.x, q.y)] ?? [] }
    }
    private lazy var near: Near = {
        guard case .ink(_, let s) = kind else { return Near() }
        var n = Near(); n.cell = max(16, (s.map(\.r).max() ?? 0))
        for i in s.indices {
            let a = s[max(0, i - 1)], b = s[i], r = min(a.r, b.r)
            var x = floor((min(a.p.x, b.p.x) - r) / n.cell) * n.cell + n.cell / 2
            while x - n.cell / 2 <= max(a.p.x, b.p.x) + r {
                var y = floor((min(a.p.y, b.p.y) - r) / n.cell) * n.cell + n.cell / 2
                while y - n.cell / 2 <= max(a.p.y, b.p.y) + r { n.cells[n.key(x, y), default: []].append(Int32(i)); y += n.cell }
                x += n.cell
            }
        }
        return n
    }()

    /// For a hard erasure: is this point fully rubbed out?
    func covers(_ q: CGPoint) -> Bool {
        guard bounds.contains(q) else { return false }
        switch kind {
        case .ink(let st, let s):
            guard st.erases, !isSoft else { return false }
            for i in near.at(q) {
                let a = s[max(0, Int(i) - 1)], b = s[Int(i)]
                if q.distance(toSegment: a.p, b.p) <= min(a.r, b.r) - 0.4 { return true }
            }
            return false
        case .cut(let p): return p.contains(q)
        case .shape, .photo, .text: return false
        }
    }

    /// What is left after an erasure. Nothing if it is all gone, several pieces if it was cut through.
    func erased(by e: Item) -> [Item] {
        guard bounds.intersects(e.bounds) else { return [self] }
        let all = cuts + [e], hard = all.filter { !$0.isSoft }
        func gone(_ p: CGPoint) -> Bool { hard.contains { $0.covers(p) } }
        switch kind {
        case .cut: return [self]
        case .photo, .text:
            let (r, t) = frame!
            var probes: [CGPoint] = trace.points
            for x in 0..<12 { for y in 0..<12 {
                let u = (CGFloat(x) + 0.5) / 12, v = (CGFloat(y) + 0.5) / 12
                probes.append(CGPoint(x: r.minX + r.width * u, y: r.minY + r.height * v).applying(t))
            } }
            return !e.isSoft && probes.allSatisfy(gone) ? [] : [Item(kind, cuts: all, id: id, born: born)]
        case .shape(let k, let st, let a, let b, let t):
            var probes = trace.points
            if st.fill != .outline, !k.isOpen {
                let p = ShapeInk.path(k, st, a, b), r = p.boundingBoxOfPath
                for x in 0..<9 { for y in 0..<9 {
                    let q = CGPoint(x: r.minX + r.width * (CGFloat(x) + 0.5) / 9, y: r.minY + r.height * (CGFloat(y) + 0.5) / 9)
                    if p.contains(q) { probes.append(q.applying(t)) }
                } }
            }
            return !e.isSoft && probes.allSatisfy(gone) ? [] : [Item(kind, cuts: all, id: id, born: born)]
        case .ink(let st, let s):
            if e.isSoft { return [Item(kind, cuts: all, id: id, born: born)] }
            let ring: [CGPoint] = (0..<8).map { let t = CGFloat($0) * .pi / 4; return CGPoint(x: cos(t), y: sin(t)) }
            let seen = s.map { q in
                !gone(q.p) || ring.contains { !gone(CGPoint(x: q.p.x + $0.x * q.r, y: q.p.y + $0.y * q.r)) }
            }
            var out: [Item] = [], i = 0
            while i < s.count {
                guard seen[i] else { i += 1; continue }
                var j = i
                while j + 1 < s.count, seen[j + 1] { j += 1 }
                // One rubbed-out sample either side, so the eraser's own edge shapes the end.
                let part = Array(s[max(0, i - 1)...min(s.count - 1, j + 1)]), box = Ink.bounds(part[...], st)
                out.append(Item(.ink(st, part), cuts: all.filter { $0.bounds.intersects(box) }, id: out.isEmpty ? id : nil, born: born))
                i = j + 1
            }
            return out
        }
    }

    /// Things that are simply a box with something in it.
    private var frame: (CGRect, CGAffineTransform)? {
        switch kind { case .photo(_, let r, let t): (r, t); case .text(let n, let t): (n.box, t); default: nil }
    }

    // MARK: Changing

    func moved(_ m: CGAffineTransform, fresh: Bool = false) -> Item {
        let k: ItemKind
        switch kind {
        case .ink(var st, let s):
            if case .chisel(let a) = st.nib { st.nib = .chisel(atan2(sin(a) * m.d + cos(a) * m.b, cos(a) * m.a + sin(a) * m.c)) }
            st.grain = st.grain.concatenating(m)
            let z = m.scale
            k = .ink(st, s.map { Sample(p: $0.p.applying(m), r: $0.r * z, a: $0.a) })
        case .shape(let q, let st, let a, let b, let t): k = .shape(q, st, a, b, t.concatenating(m))
        case .photo(let i, let r, let t): k = .photo(i, r, t.concatenating(m))
        case .text(let n, let t): k = .text(n, t.concatenating(m))
        case .cut(let p): var m = m; k = .cut(p.copy(using: &m) ?? p)
        }
        return Item(k, cuts: cuts.map { $0.moved(m, fresh: fresh) }, id: fresh ? nil : id, born: born)
    }
    func recoloured(_ c: RGB) -> Item {
        switch kind {
        case .ink(var st, let s): st.color = c; return Item(.ink(st, s), cuts: cuts, id: id, born: born)
        case .shape(let k, var st, let a, let b, let t): st.color = c; return Item(.shape(k, st, a, b, t), cuts: cuts, id: id, born: born)
        case .text(let n, let t): var s = n.style; s.color = c; return Item(.text(Note(n.text, s, width: n.width), t), cuts: cuts, id: id, born: born)
        case .cut, .photo: return self
        }
    }
    func thickened(_ f: CGFloat) -> Item {
        switch kind {
        case .ink(let st, let s): return Item(.ink(st, s.map { Sample(p: $0.p, r: min(120, max(0.3, $0.r * f)), a: $0.a) }), cuts: cuts, id: id, born: born)
        case .shape(let k, var st, let a, let b, let t): st.size = min(60, max(0.5, st.size * f)); return Item(.shape(k, st, a, b, t), cuts: cuts, id: id, born: born)
        case .text(let n, let t):
            var s = n.style; s.size = min(400, max(6, s.size * f))
            return Item(.text(Note(n.text, s, width: n.width * s.size / n.style.size), t), cuts: cuts, id: id, born: born)
        case .cut, .photo: return self
        }
    }
    var color: RGB? {
        switch kind { case .ink(let s, _): s.color; case .shape(_, let s, _, _, _): s.color; case .text(let n, _): n.style.color; case .cut, .photo: nil }
    }

    // MARK: A light outline of the visible ink, used by the lasso

    struct Trace { var points: [CGPoint]; var reach: CGFloat; var length: CGFloat }
    lazy var trace: Trace = {
        var pts: [CGPoint] = [], reach: CGFloat = 1
        switch kind {
        case .ink(_, let s):
            let step = max(1, s.count / 90)
            pts = stride(from: 0, to: s.count, by: step).map { s[$0].p }
            if let l = s.last { pts.append(l.p) }
            reach = s.map(\.r).reduce(0, +) / CGFloat(max(1, s.count))
        case .shape(let k, let st, let a, let b, let t):
            pts = ShapeInk.path(k, st, a, b).spaced(90).map { $0.applying(t) }
            reach = CGFloat(st.size) / 2 * t.scale
        case .cut: break
        case .photo, .text:
            let (r, t) = frame!
            pts = CGPath(rect: r, transform: nil).spaced(60).map { $0.applying(t) }
            for x in 1..<6 { for y in 1..<6 { let u = CGFloat(x) / 6, v = CGFloat(y) / 6; pts.append(CGPoint(x: r.minX + r.width * u, y: r.minY + r.height * v).applying(t)) } }
        }
        if !cuts.isEmpty { pts = pts.filter { q in !cuts.contains { $0.covers(q) } } }
        var l: CGFloat = 0
        for i in pts.indices.dropFirst() { l += pts[i].distance(pts[i - 1]) }
        return Trace(points: pts, reach: reach, length: max(l, reach * 2))
    }()
}

extension CGAffineTransform { var scale: CGFloat { sqrt(abs(a * d - b * c)) } }

extension CGPath {
    /// Points at even spacing along the path.
    func spaced(_ n: Int) -> [CGPoint] {
        var line: [CGPoint] = [], start = CGPoint.zero
        applyWithBlock { e in
            let p = e.pointee.points, last = line.last ?? .zero
            switch e.pointee.type {
            case .moveToPoint: start = p[0]; line.append(p[0])
            case .addLineToPoint: line.append(p[0])
            case .addQuadCurveToPoint:
                for i in 1...12 { let t = CGFloat(i) / 12, u = 1 - t
                    line.append(CGPoint(x: u * u * last.x + 2 * u * t * p[0].x + t * t * p[1].x, y: u * u * last.y + 2 * u * t * p[0].y + t * t * p[1].y)) }
            case .addCurveToPoint:
                for i in 1...12 { let t = CGFloat(i) / 12, u = 1 - t, a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                    line.append(CGPoint(x: a * last.x + b * p[0].x + c * p[1].x + d * p[2].x, y: a * last.y + b * p[0].y + c * p[1].y + d * p[2].y)) }
            case .closeSubpath: line.append(start)
            @unknown default: break
            }
        }
        guard line.count > 1 else { return line }
        let total = zip(line, line.dropFirst()).reduce(0) { $0 + $1.0.distance($1.1) }, step = max(0.01, total / CGFloat(n))
        var out = [line[0]], need = step
        for (a, b) in zip(line, line.dropFirst()) {
            let d = a.distance(b); var at = need
            while at <= d { out.append(CGPoint(x: a.x + (b.x - a.x) * at / d, y: a.y + (b.y - a.y) * at / d)); at += step }
            need = at - d
        }
        return out
    }
}

extension CGPoint {
    static func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
    func distance(_ o: CGPoint) -> CGFloat { hypot(x - o.x, y - o.y) }
    func distance(toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy
        guard l > 0 else { return distance(a) }
        let t = min(1, max(0, ((x - a.x) * dx + (y - a.y) * dy) / l))
        return distance(CGPoint(x: a.x + t * dx, y: a.y + t * dy))
    }
}

// MARK: Ink

enum Ink {
    static func bounds(_ s: ArraySlice<Sample>, _ st: InkStyle) -> CGRect {
        guard let f = s.first else { return .null }
        var x0 = f.p.x, x1 = x0, y0 = f.p.y, y1 = y0, r = f.r
        for q in s { x0 = min(x0, q.p.x); x1 = max(x1, q.p.x); y0 = min(y0, q.p.y); y1 = max(y1, q.p.y); r = max(r, q.r) }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).insetBy(dx: -r - 2, dy: -r - 2)
    }

    /// Part of a run of samples that shows in a tile.
    private struct Part { var run: Int, lo: Int, hi: Int }
    private struct Run { var level: Int, range: ClosedRange<Int> }
    private static let levels: CGFloat = 28

    static func draw(_ ctx: CGContext, _ s: [Sample], _ st: InkStyle, clip: CGRect) {
        guard !s.isEmpty else { return }
        if case .spray(let flow) = st.nib { spray(ctx, s, st, flow, clip); return }
        let varied = !st.erases && s.contains { $0.a < 0.985 }
        var runs: [Run] = []
        if varied {
            var i = 0
            while i < s.count {
                let l = Int((s[i].a * levels).rounded())
                var j = i
                while j + 1 < s.count, Int((s[j + 1].a * levels).rounded()) == l { j += 1 }
                runs.append(Run(level: l, range: max(0, i - 1)...min(s.count - 1, j + 1)))
                i = j + 1
            }
        } else { runs = [Run(level: 0, range: 0...(s.count - 1))] }
        let all = runs.indices.map { Part(run: $0, lo: runs[$0].range.lowerBound, hi: runs[$0].range.upperBound) }
        ctx.saveGState()
        ctx.clip(to: clip)
        defer { ctx.restoreGState() }
        // Filling a shape that crosses itself hundreds of times takes seconds, so a long stroke is drawn
        // in tiles that lie exactly on pixels, each with only the ink that shows in it.
        let m = ctx.ctm
        if s.count > 300, ctx.width > 0, m.b == 0, m.c == 0, m.a > 0, m.d > 0 {
            let view = clip.intersection(bounds(s[...], st)).applying(m).integral
            guard !view.isNull, view.width > 0, view.height > 0 else { return }
            tile(ctx, s, st, runs, all, varied, view, m.inverted(), nil)
        } else { fill(ctx, s, st, runs, all, varied, clip, nil) }
    }

    private static func tile(_ ctx: CGContext, _ s: [Sample], _ st: InkStyle, _ runs: [Run], _ from: [Part], _ varied: Bool, _ px: CGRect, _ back: CGAffineTransform, _ under: Int?) {
        let r = px.applying(back)
        var parts: [Part] = [], n = 0, under = under
        for p in from {
            let first = runs[p.run].range.lowerBound
            var i = p.lo
            while i <= p.hi {
                guard touches(s[i == first ? i : i - 1], s[i], r) else { i += 1; continue }
                let lo = i
                while i < p.hi, touches(s[i], s[i + 1], r) { i += 1 }
                parts.append(Part(run: p.run, lo: lo, hi: i)); n += i - lo + 1
                i += 1
            }
        }
        if n > 60, let l = covering(s, st, runs, parts, r, back.a, under) {
            // Ink this strong lies over the whole tile, so nothing fainter shows.
            under = l
            parts = varied ? parts.filter { runs[$0.run].level > l } : []
            n = parts.reduce(0) { $0 + $1.hi - $1.lo + 1 }
        }
        guard n > 0 || under != nil else { return }
        if n <= 140 || max(px.width, px.height) <= 24 { fill(ctx, s, st, runs, parts, varied, r, under); return }
        var a = px, b = px
        if px.width >= px.height { let w = (px.width / 2).rounded(); a.size.width = w; b.origin.x += w; b.size.width -= w }
        else { let h = (px.height / 2).rounded(); a.size.height = h; b.origin.y += h; b.size.height -= h }
        tile(ctx, s, st, runs, parts, varied, a, back, under); tile(ctx, s, st, runs, parts, varied, b, back, under)
    }
    /// The strongest level that hides everything beneath it in a tile.
    private static func covering(_ s: [Sample], _ st: InkStyle, _ runs: [Run], _ parts: [Part], _ r: CGRect, _ pixel: CGFloat, _ than: Int?) -> Int? {
        guard case .round = st.nib else { return nil }
        var best: Int?, c = CGPoint(x: r.midX, y: r.midY), half = hypot(r.width, r.height) / 2
        c = CGPoint(x: c.x, y: c.y); half += 2 * pixel
        for p in parts {
            let run = runs[p.run], l = run.level
            if l <= (best ?? than ?? -1) { continue }
            for i in p.lo...p.hi where s[i].r * 0.9 > half {
                let q = s[i]
                guard q.p.distance(c) + half < q.r * 0.9, i - 3 >= run.range.lowerBound, i + 3 <= run.range.upperBound else { continue }
                // Only in the middle of a run, and where its width is steady.
                guard s[run.range.lowerBound].p.distance(q.p) > q.r, s[run.range.upperBound].p.distance(q.p) > q.r else { continue }
                guard (i - 3...i + 3).allSatisfy({ abs(s[$0].r - q.r) < q.r * 0.03 }) else { continue }
                best = l; break
            }
        }
        return best
    }

    private static func fill(_ ctx: CGContext, _ s: [Sample], _ st: InkStyle, _ runs: [Run], _ parts: [Part], _ varied: Bool, _ clip: CGRect, _ under: Int?) {
        func shape(_ parts: some Sequence<Part>) -> CGPath {
            let m = CGMutablePath()
            for p in parts { let r = runs[p.run].range; add(to: m, s, max(r.lowerBound, p.lo - 2)...min(r.upperBound, p.hi + 1), st.nib, clip) }
            return m
        }
        ctx.saveGState()
        ctx.clip(to: clip)
        defer { ctx.restoreGState() }
        if st.erases {
            ctx.setBlendMode(.clear)
            if under != nil { ctx.fill(clip) } else { ctx.addPath(shape(parts)); ctx.fillPath() }
            return
        }
        if !varied && st.texture <= 0.01 {
            ctx.setFillColor(st.color.cg(st.opacity))
            if under != nil { ctx.fill(clip) } else { ctx.addPath(shape(parts)); ctx.fillPath() }
            return
        }
        ctx.setAlpha(st.opacity)
        ctx.beginTransparencyLayer(in: clip, auxiliaryInfo: nil)
        ctx.setAlpha(1)
        if varied {
            // Paint from faintest to strongest, replacing rather than adding, so a stroke
            // that crosses itself keeps its darkest value and never doubles up.
            ctx.setBlendMode(.copy)
            if let l = under, l > 0 { ctx.setFillColor(st.color.cg(CGFloat(l) / levels)); ctx.fill(clip) }
            var by: [Int: [Part]] = [:]
            for p in parts { by[runs[p.run].level, default: []].append(p) }
            for l in by.keys.sorted() where l > 0 {
                let m = shape(by[l]!)
                if m.isEmpty { continue }
                ctx.setFillColor(st.color.cg(CGFloat(l) / levels))
                ctx.addPath(m); ctx.fillPath()
            }
        } else {
            ctx.setFillColor(st.color.cg())
            if under != nil { ctx.fill(clip) } else { ctx.addPath(shape(parts)); ctx.fillPath() }
        }
        if st.texture > 0.01 {
            ctx.setBlendMode(.destinationIn)
            ctx.concatenate(st.grain)
            ctx.draw(Texture.grain(st.texture), in: CGRect(x: 0, y: 0, width: 128, height: 128), byTiling: true)
        }
        ctx.endTransparencyLayer()
    }

    #if SELFTEST
    /// The way it used to be drawn, to compare with.
    static func plain(_ ctx: CGContext, _ s: [Sample], _ st: InkStyle, clip: CGRect) {
        guard !s.isEmpty else { return }
        if case .spray(let flow) = st.nib { spray(ctx, s, st, flow, clip); return }
        let varied = s.contains { $0.a < 0.985 }
        ctx.saveGState()
        ctx.clip(to: clip)
        defer { ctx.restoreGState() }
        if st.erases {
            ctx.setBlendMode(.clear)
            ctx.addPath(path(s, st.nib, clip: clip)); ctx.fillPath()
            return
        }
        if !varied && st.texture <= 0.01 {
            ctx.setFillColor(st.color.cg(st.opacity))
            ctx.addPath(path(s, st.nib, clip: clip)); ctx.fillPath()
            return
        }
        ctx.setAlpha(st.opacity)
        ctx.beginTransparencyLayer(in: clip, auxiliaryInfo: nil)
        ctx.setAlpha(1)
        if varied {
            // Paint from faintest to strongest, replacing rather than adding, so a stroke
            // that crosses itself keeps its darkest value and never doubles up.
            let levels: CGFloat = 28
            var runs: [Int: [ClosedRange<Int>]] = [:]
            var i = 0
            while i < s.count {
                let l = Int((s[i].a * levels).rounded())
                var j = i
                while j + 1 < s.count, Int((s[j + 1].a * levels).rounded()) == l { j += 1 }
                runs[l, default: []].append(max(0, i - 1)...min(s.count - 1, j + 1))
                i = j + 1
            }
            ctx.setBlendMode(.copy)
            for l in runs.keys.sorted() where l > 0 {
                let m = CGMutablePath()
                for r in runs[l]! { add(to: m, s, r, st.nib, clip) }
                if m.isEmpty { continue }
                ctx.setFillColor(st.color.cg(CGFloat(l) / levels))
                ctx.addPath(m); ctx.fillPath()
            }
        } else {
            ctx.setFillColor(st.color.cg())
            ctx.addPath(path(s, st.nib, clip: clip)); ctx.fillPath()
        }
        if st.texture > 0.01 {
            ctx.setBlendMode(.destinationIn)
            ctx.concatenate(st.grain)
            ctx.draw(Texture.grain(st.texture), in: CGRect(x: 0, y: 0, width: 128, height: 128), byTiling: true)
        }
        ctx.endTransparencyLayer()
    }

    #endif

    private static func spray(_ ctx: CGContext, _ s: [Sample], _ st: InkStyle, _ flow: CGFloat, _ clip: CGRect) {
        let stamp = Texture.stamp(st.erases ? RGB(0) : st.color)
        ctx.saveGState()
        ctx.clip(to: clip)
        if st.erases { ctx.setBlendMode(.destinationOut) }
        else { ctx.setAlpha(st.opacity); ctx.beginTransparencyLayer(in: clip, auxiliaryInfo: nil) }
        for q in s where q.a > 0.004 {
            let b = CGRect(x: q.p.x - q.r, y: q.p.y - q.r, width: q.r * 2, height: q.r * 2)
            guard b.intersects(clip) else { continue }
            ctx.setAlpha(flow * q.a)
            ctx.draw(stamp, in: b)
        }
        if !st.erases {
            if st.texture > 0.01 {
                ctx.setAlpha(1); ctx.setBlendMode(.destinationIn)
                ctx.concatenate(st.grain)
            ctx.draw(Texture.grain(st.texture), in: CGRect(x: 0, y: 0, width: 128, height: 128), byTiling: true)
            }
            ctx.endTransparencyLayer()
        }
        ctx.restoreGState()
    }

    static func path(_ s: [Sample], _ nib: InkStyle.Nib, clip: CGRect = .infinite) -> CGPath {
        let m = CGMutablePath()
        if !s.isEmpty { add(to: m, s, 0...(s.count - 1), nib, clip) }
        return m
    }

    /// The union of the nib swept along the samples. Every piece winds the same way, so a
    /// single non-zero fill gives one flat, seamless shape.
    private static func add(to m: CGMutablePath, _ s: [Sample], _ range: ClosedRange<Int>, _ nib: InkStyle.Nib, _ clip: CGRect) {
        if case .chisel(let angle) = nib {
            for i in range {
                let a = s[max(range.lowerBound, i - 1)], b = s[i]
                guard touches(a, b, clip) else { continue }
                if i == range.lowerBound && range.count > 1 { continue }
                m.addLines(between: hull(rect(a, angle) + rect(b, angle))); m.closeSubpath()
            }
            return
        }
        var lastDir: CGFloat?
        for i in range {
            let b = s[i]
            guard i > range.lowerBound else { if touches(b, b, clip) { circle(m, b) }; continue }
            let a = s[i - 1]
            let dx = b.p.x - a.p.x, dy = b.p.y - a.p.y, d = hypot(dx, dy)
            guard d > 0.0001 else { if touches(b, b, clip) { circle(m, b) }; continue }
            let dir = atan2(dy, dx)
            let visible = touches(a, b, clip)
            if let l = lastDir, visible {
                var t = abs(dir - l); if t > .pi { t = 2 * .pi - t }
                if t * a.r > 0.2 { circle(m, a) }
            }
            lastDir = dir
            if visible {
                let nx = -dy / d, ny = dx / d
                // Reach back under the previous piece, or the joins show as hairlines.
                let e = i - 1 > range.lowerBound ? min(0.8, a.r * 0.3) / d : 0
                let a = Sample(p: CGPoint(x: a.p.x - dx * e, y: a.p.y - dy * e), r: a.r, a: a.a)
                m.move(to: CGPoint(x: a.p.x - nx * a.r, y: a.p.y - ny * a.r))
                m.addLine(to: CGPoint(x: b.p.x - nx * b.r, y: b.p.y - ny * b.r))
                m.addLine(to: CGPoint(x: b.p.x + nx * b.r, y: b.p.y + ny * b.r))
                m.addLine(to: CGPoint(x: a.p.x + nx * a.r, y: a.p.y + ny * a.r))
                m.closeSubpath()
                if i == range.upperBound { circle(m, b) }
            }
        }
    }

    private static func touches(_ a: Sample, _ b: Sample, _ clip: CGRect) -> Bool {
        let r = max(a.r, b.r) * 1.05 + 1
        return min(a.p.x, b.p.x) - r <= clip.maxX && max(a.p.x, b.p.x) + r >= clip.minX
            && min(a.p.y, b.p.y) - r <= clip.maxY && max(a.p.y, b.p.y) + r >= clip.minY
    }

    private static let units: [Int: [CGPoint]] = Dictionary(uniqueKeysWithValues: [12, 24, 48, 80].map { n in
        (n, (0..<n).map { let t = CGFloat($0) / CGFloat(n) * 2 * .pi; return CGPoint(x: cos(t), y: sin(t)) })
    })
    private static func circle(_ m: CGMutablePath, _ s: Sample) {
        let n = s.r < 2 ? 12 : s.r < 10 ? 24 : s.r < 35 ? 48 : 80
        m.addLines(between: units[n]!.map { CGPoint(x: s.p.x + $0.x * s.r, y: s.p.y + $0.y * s.r) })
        m.closeSubpath()
    }
    private static func rect(_ s: Sample, _ angle: CGFloat) -> [CGPoint] {
        let c = cos(angle), n = sin(angle), w = s.r, h = max(0.6, s.r * 0.22)
        return [(-w, -h), (w, -h), (w, h), (-w, h)].map { CGPoint(x: s.p.x + $0.0 * c - $0.1 * n, y: s.p.y + $0.0 * n + $0.1 * c) }
    }
    private static func hull(_ pts: [CGPoint]) -> [CGPoint] {
        let p = pts.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat { (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x) }
        func half(_ q: [CGPoint]) -> [CGPoint] {
            var h: [CGPoint] = []
            for x in q { while h.count > 1, cross(h[h.count - 2], h[h.count - 1], x) <= 0 { h.removeLast() }; h.append(x) }
            return Array(h.dropLast())
        }
        return half(p) + half(p.reversed())
    }
}

/// Turns raw pen points into evenly spaced, smoothed samples while the stroke is being made.
final class StrokeBuilder {
    let style: InkStyle
    private let maxR: CGFloat, sizeP: CGFloat, alphaP: CGFloat, follow: CGFloat
    private var pos = CGPoint.zero, target = CGPoint.zero, press: CGFloat = 0
    private var nodes: [Sample] = []
    private(set) var samples: [Sample] = []
    private(set) var tail: [Sample] = []
    private var carry: CGFloat = 0
    private var wide: CGFloat = 1, faint: CGFloat = 1       // from leaning the pen over

    init(style: InkStyle, size: Double, pressureSize: Double, pressureOpacity: Double, smoothing: Double) {
        self.style = style
        maxR = CGFloat(size) / 2; sizeP = CGFloat(pressureSize); alphaP = CGFloat(pressureOpacity)
        follow = 1 - CGFloat(min(1, max(0, smoothing))) * 0.9
    }
    var all: [Sample] { samples + tail }

    private var node: Sample {
        Sample(p: pos, r: max(0.3, maxR * (1 - sizeP * (1 - press)) * wide), a: (1 - alphaP * (1 - press)) * faint)
    }

    /// Returns the area that needs repainting.
    @discardableResult func add(_ p: CGPoint, _ pressure: CGFloat, lean: CGFloat = 0) -> CGRect {
        target = p
        if lean > 0 || wide != 1 {
            let k = nodes.isEmpty ? 1 : 0.3 as CGFloat
            wide += (1 + lean * 2.6 - wide) * k; faint += (1 - lean * 0.45 - faint) * k
        }
        if nodes.isEmpty {
            pos = p; press = pressure * 0.6
            nodes = [node]; tail = [node]
            return Ink.bounds(tail[...], style)
        }
        press += (pressure - press) * 0.45
        pos.x += (p.x - pos.x) * follow; pos.y += (p.y - pos.y) * follow
        return push()
    }

    private func push() -> CGRect {
        var dirty = Ink.bounds(tail[...], style)
        let n = node
        if n.p.distance(nodes.last!.p) < 0.35 {
            if nodes.count == 1 { nodes[0].r = max(nodes[0].r, n.r); nodes[0].a = max(nodes[0].a, n.a); tail = nodes }
            return dirty.union(Ink.bounds(tail[...], style))
        }
        nodes.append(n)
        let c = nodes.count, from = samples.count
        let end = middle(nodes[c - 2], n)
        if c == 2 { samples.append(nodes[0]); curve(nodes[0], middle(nodes[0], end), end) }
        else { curve(middle(nodes[c - 3], nodes[c - 2]), nodes[c - 2], end) }
        tail = [samples.last ?? end, n]
        if case .spray = style.nib { tail = [] }
        dirty = dirty.union(Ink.bounds(samples[max(0, from - 1)...], style)).union(Ink.bounds(tail[...], style))
        return dirty
    }

    private func middle(_ a: Sample, _ b: Sample) -> Sample { Sample(p: .mid(a.p, b.p), r: (a.r + b.r) / 2, a: (a.a + b.a) / 2) }

    private func curve(_ a: Sample, _ k: Sample, _ b: Sample) {
        let len = (a.p.distance(k.p) + k.p.distance(b.p) + a.p.distance(b.p)) / 2
        func at(_ t: CGFloat) -> Sample {
            let u = 1 - t, x = u * u, y = 2 * u * t, z = t * t
            return Sample(p: CGPoint(x: x * a.p.x + y * k.p.x + z * b.p.x, y: x * a.p.y + y * k.p.y + z * b.p.y),
                          r: x * a.r + y * k.r + z * b.r, a: x * a.a + y * k.a + z * b.a)
        }
        guard len > 0.01 else { return }
        if case .spray = style.nib {     // constant spacing, or build-up would depend on hand speed
            let step = max(0.8, k.r * 0.16)
            var d = step - carry
            while d <= len { samples.append(at(d / len)); d += step }
            carry = len - (d - step)
            return
        }
        let n = max(1, Int((len / min(4, max(0.8, k.r * 0.2))).rounded(.up)))
        for i in 1...n { samples.append(at(CGFloat(i) / CGFloat(n))) }
    }

    /// Lets the smoothed line catch up with the pen tip.
    func finish() -> CGRect {
        var dirty = CGRect.null
        if follow < 0.95 {
            for _ in 0..<12 where pos.distance(target) > 0.6 {
                pos.x += (target.x - pos.x) * max(0.35, follow); pos.y += (target.y - pos.y) * max(0.35, follow)
                dirty = dirty.union(push())
            }
        }
        if samples.isEmpty { samples = tail } else if let l = tail.last { samples.append(l) }
        tail = []
        return dirty.union(Ink.bounds(samples.suffix(3), style))
    }
}

// MARK: Shapes

enum ShapeInk {
    static func constrain(_ k: ShapeKind, _ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        if k.isOpen {
            let step = CGFloat.pi / 12, t = (atan2(dy, dx) / step).rounded() * step, d = hypot(dx, dy)
            return CGPoint(x: a.x + cos(t) * d, y: a.y + sin(t) * d)
        }
        let m = max(abs(dx), abs(dy))
        return CGPoint(x: a.x + (dx < 0 ? -m : m), y: a.y + (dy < 0 ? -m : m))
    }

    static func path(_ k: ShapeKind, _ st: ShapeSettings, _ a: CGPoint, _ b: CGPoint) -> CGPath {
        let m = CGMutablePath()
        let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        switch k {
        case .line, .arrow, .doubleArrow: m.move(to: a); m.addLine(to: b)
        case .rectangle: m.addRect(r)
        case .ellipse: m.addEllipse(in: r)
        case .triangle:
            m.addLines(between: [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.midX, y: r.maxY)]); m.closeSubpath()
        case .diamond:
            m.addLines(between: [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]); m.closeSubpath()
        case .star:
            m.addLines(between: (0..<10).map { i in
                let t = CGFloat.pi / 2 + CGFloat(i) * .pi / 5, q: CGFloat = i % 2 == 0 ? 1 : 0.42
                return CGPoint(x: r.midX + cos(t) * q * r.width / 2, y: r.midY + sin(t) * q * r.height / 2)
            }); m.closeSubpath()
        }
        return m
    }

    private static func heads(_ k: ShapeKind, _ st: ShapeSettings, _ a: CGPoint, _ b: CGPoint) -> CGPath? {
        guard k == .arrow || k == .doubleArrow, a.distance(b) > 1 else { return nil }
        let l = min(a.distance(b) * 0.6, 9 + st.size * 2.6), m = CGMutablePath()
        func head(_ tip: CGPoint, _ from: CGPoint) {
            let t = atan2(tip.y - from.y, tip.x - from.x) + .pi
            m.move(to: CGPoint(x: tip.x + cos(t + 0.5) * l, y: tip.y + sin(t + 0.5) * l))
            m.addLine(to: tip)
            m.addLine(to: CGPoint(x: tip.x + cos(t - 0.5) * l, y: tip.y + sin(t - 0.5) * l))
        }
        head(b, a)
        if k == .doubleArrow { head(a, b) }
        return m
    }

    /// The outline as one line, the way a pen would draw it without lifting.
    static func line(_ k: ShapeKind, width: CGFloat, _ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
        var st = ShapeSettings(); st.size = Double(width)
        func corners(_ p: CGPath) -> [CGPoint] { var c: [CGPoint] = []; p.applyWithBlock { if $0.pointee.type == .moveToPoint || $0.pointee.type == .addLineToPoint { c.append($0.pointee.points[0]) } }; return c }
        let p = path(k, st, a, b)
        if k == .ellipse {
            let r = p.boundingBoxOfPath, n = max(72, Int((r.width + r.height) / 2))
            return (0...n).map { let t = CGFloat($0 % n) / CGFloat(n) * 2 * .pi; return CGPoint(x: r.midX + cos(t) * r.width / 2, y: r.midY + sin(t) * r.height / 2) }
        }
        let c = corners(p)
        guard k.isOpen else { return c + [c[0]] }
        guard let h = heads(k, st, a, b).map(corners) else { return c }
        return (k == .doubleArrow ? [h[3], a, h[5]] : []) + [a, b, h[0], b, h[2]]
    }

    static func bounds(_ k: ShapeKind, _ st: ShapeSettings, _ a: CGPoint, _ b: CGPoint) -> CGRect {
        let pad = k == .arrow || k == .doubleArrow ? st.size * 3.6 + 12 : st.size * 2.2 + 3
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).insetBy(dx: -pad, dy: -pad)
    }

    static func draw(_ ctx: CGContext, _ k: ShapeKind, _ st: ShapeSettings, _ a: CGPoint, _ b: CGPoint,
                     _ t: CGAffineTransform = .identity, clip: CGRect) {
        let p = path(k, st, a, b), w = CGFloat(st.size)
        ctx.saveGState()
        ctx.clip(to: clip)
        ctx.setAlpha(st.opacity)
        ctx.beginTransparencyLayer(in: clip, auxiliaryInfo: nil)
        ctx.concatenate(t)
        ctx.setAlpha(1)
        if !k.isOpen, st.fill != .outline {
            ctx.setFillColor(st.color.cg(st.fill == .solid ? 1 : 0.22)); ctx.addPath(p); ctx.fillPath()
        }
        ctx.setBlendMode(.copy)
        ctx.setStrokeColor(st.color.cg()); ctx.setLineWidth(w); ctx.setLineJoin(.round); ctx.setLineCap(.round)
        if let h = heads(k, st, a, b) { ctx.addPath(h); ctx.strokePath() }
        switch st.line {
        case .solid: break
        case .dashed: ctx.setLineDash(phase: 0, lengths: [w * 2.5 + 4, w * 2 + 4])
        case .dotted: ctx.setLineDash(phase: 0, lengths: [0.01, w * 1.9 + 1])
        }
        ctx.addPath(p); ctx.strokePath()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}

// MARK: Words

/// Words laid out once. Notes never change, so every copy and undo step can share one.
final class Note {
    let text: String, style: TextSettings, width: CGFloat      // the width lines break at
    let size: CGSize
    let words: NSAttributedString
    init(_ t: String, _ s: TextSettings, width w: CGFloat) {
        text = t; style = s; width = w
        words = NSAttributedString(string: t, attributes: Note.look(s))
        let b = words.boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: Note.how)
        size = CGSize(width: ceil(b.width), height: ceil(max(b.height, Note.line(s))))
    }
    static let how: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
    static func font(_ s: TextSettings) -> NSFont {
        let f = NSFont.systemFont(ofSize: s.size, weight: s.bold ? .bold : .regular)
        let kind: NSFontDescriptor.SystemDesign = switch s.face { case .plain: .default; case .serif: .serif; case .mono: .monospaced }
        return f.fontDescriptor.withDesign(kind).flatMap { NSFont(descriptor: $0, size: s.size) } ?? f
    }
    static func look(_ s: TextSettings) -> [NSAttributedString.Key: Any] { [.font: font(s), .foregroundColor: s.color.ns] }
    static func line(_ s: TextSettings) -> CGFloat { ceil(NSLayoutManager().defaultLineHeight(for: font(s))) }
    /// The first line starts at the top of this, which is where its own coordinates begin.
    var box: CGRect { CGRect(x: 0, y: -size.height, width: size.width, height: size.height) }

    func draw(_ ctx: CGContext, _ t: CGAffineTransform) {
        ctx.saveGState()
        ctx.concatenate(t)
        ctx.setShouldSmoothFonts(false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        words.draw(with: CGRect(x: 0, y: -size.height, width: width, height: size.height), options: Note.how)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }
}
