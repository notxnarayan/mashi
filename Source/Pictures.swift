import AppKit

/// A finished picture of each stroke, drawn once and then only placed. Redrawing a page, picking
/// ink up and moving it are quick because of this, however complicated the strokes are.
enum Pictures {
    final class Picture {
        let image: CGImage, rect: CGRect, scale: CGFloat, space: CGColorSpace
        init(_ i: CGImage, _ r: CGRect, _ s: CGFloat, _ c: CGColorSpace) { image = i; rect = r; scale = s; space = c }
    }
    private static let store: NSCache<Item, Picture> = { let c = NSCache<Item, Picture>(); c.totalCostLimit = 384 << 20; return c }()

    private static func known(_ i: Item, _ scale: CGFloat, _ space: CGColorSpace) -> Picture? {
        guard let p = store.object(forKey: i), p.scale == scale, p.space == space else { return nil }
        return p
    }
    private static func keep(_ p: Picture, for i: Item) { store.setObject(p, forKey: i, cost: p.image.bytesPerRow * p.image.height) }

    private static func make(_ i: Item, _ scale: CGFloat, _ space: CGColorSpace) -> Picture? {
        let b = i.bounds
        guard !b.isNull, b.width > 0, b.height > 0 else { return nil }
        let x0 = floor(b.minX * scale), y0 = floor(b.minY * scale), w = ceil(b.maxX * scale) - x0, h = ceil(b.maxY * scale) - y0
        guard w * h < 24_000_000 else { return nil }       // enlarged far past the screen, so drawn directly
        let r = CGRect(x: x0 / scale, y: y0 / scale, width: w / scale, height: h / scale)
        return paint(Int(w), Int(h), r, scale, space, weight: i.weight) { c, r in i.draw(c, in: r) }.map { Picture($0, r, scale, space) }
    }
    /// A long stroke is drawn in strips, on every core at once, straight into one picture.
    private static func paint(_ w: Int, _ h: Int, _ r: CGRect, _ scale: CGFloat, _ space: CGColorSpace, weight: Int, _ draw: (CGContext, CGRect) -> Void) -> CGImage? {
        let c = Texture.context(w, h, space), strips = min(12, h / 48)
        guard weight > 1200, strips > 1, let bytes = c.data else {
            c.scaleBy(x: scale, y: scale); c.translateBy(x: -r.minX, y: -r.minY)
            draw(c, r)
            return c.makeImage()
        }
        nonisolated(unsafe) let base = bytes
        nonisolated(unsafe) let draw = draw
        let line = c.bytesPerRow, info = c.bitmapInfo.rawValue, bits = c.bitsPerComponent
        DispatchQueue.concurrentPerform(iterations: strips) { n in
            let top = h * n / strips, end = h * (n + 1) / strips
            guard let p = CGContext(data: base + top * line, width: w, height: end - top, bitsPerComponent: bits, bytesPerRow: line, space: space, bitmapInfo: info) else { return }
            p.translateBy(x: 0, y: -CGFloat(h - end))
            p.scaleBy(x: scale, y: scale); p.translateBy(x: -r.minX, y: -r.minY)
            draw(p, CGRect(x: r.minX, y: r.minY + CGFloat(h - end) / scale, width: r.width, height: CGFloat(end - top) / scale))
        }
        return c.makeImage()
    }
    /// Rubbing out only takes away, so the new picture is the old one with the latest mark cut from it,
    /// however many marks there were before.
    static func rub(_ pairs: [(Item, Item)], with e: Item) {
        guard !pairs.isEmpty else { return }
        let n = e.weight
        nonisolated(unsafe) let pairs = pairs
        DispatchQueue.concurrentPerform(iterations: pairs.count) { k in
            let (a, b) = pairs[k]
            guard let p = store.object(forKey: a) else { return }
            let i = paint(p.image.width, p.image.height, p.rect, p.scale, p.space, weight: n) { c, r in
                c.saveGState(); c.interpolationQuality = .none; c.clip(to: r); c.draw(p.image, in: p.rect); c.restoreGState()
                c.saveGState(); c.clip(to: r); e.draw(c, in: r); c.restoreGState()
            }
            if let i { keep(Picture(i, p.rect, p.scale, p.space), for: b) }
        }
    }

    /// Draws whatever is missing, on every core at once. The result holds on to all of them.
    @discardableResult static func prepare(_ items: [Item], _ scale: CGFloat, _ space: CGColorSpace) -> [Picture?] {
        var out = items.map { known($0, scale, space) }
        let missing = out.indices.filter { out[$0] == nil }
        guard !missing.isEmpty else { return out }
        var made = [Picture?](repeating: nil, count: missing.count)
        made.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let b = b
            DispatchQueue.concurrentPerform(iterations: missing.count) { n in b[n] = make(items[missing[n]], scale, space) }
        }
        for (n, i) in missing.enumerated() { out[i] = made[n]; if let p = made[n] { keep(p, for: items[i]) } }
        return out
    }
    #if SELFTEST
    static func forget() { store.removeAllObjects() }
    #endif
    static func ready(_ items: [Item], _ scale: CGFloat, _ space: CGColorSpace) -> Bool { items.allSatisfy { known($0, scale, space) != nil } }

    /// A stroke moved by whole pixels looks exactly the same, so its picture moves with it.
    static func carry(_ a: Item, to b: Item, _ m: CGAffineTransform) {
        guard m.a == 1, m.b == 0, m.c == 0, m.d == 1, let p = store.object(forKey: a) else { return }
        let x = m.tx * p.scale, y = m.ty * p.scale
        guard abs(x - x.rounded()) < 0.001, abs(y - y.rounded()) < 0.001 else { return }
        keep(Picture(p.image, p.rect.offsetBy(dx: m.tx, dy: m.ty), p.scale, p.space), for: b)
    }

    /// While zooming: whatever picture there is, stretched to fit.
    static func stretch(_ items: [Item], _ c: CGContext, in r: CGRect) {
        c.saveGState()
        c.interpolationQuality = .low
        for i in items where i.bounds.intersects(r) { if let p = store.object(forKey: i) { c.draw(p.image, in: p.rect) } else { i.draw(c, in: r) } }
        c.restoreGState()
    }

    /// `shift` is for a zoomed page: how many whole pixels it has been moved by.
    static func draw(_ items: [Item], _ c: CGContext, in r: CGRect, _ scale: CGFloat, _ space: CGColorSpace, shift: CGPoint? = nil) {
        let here = items.filter { $0.bounds.intersects(r) }, pics = prepare(here, scale, space)
        c.saveGState()
        c.clip(to: r); c.interpolationQuality = .none
        if let shift {
            // Placed by pixel, since zoomed coordinates would land a hair off.
            let back = c.ctm.inverted()
            for (i, p) in zip(here, pics) {
                guard let p else { i.draw(c, in: r); continue }
                c.saveGState(); c.concatenate(back)
                c.draw(p.image, in: CGRect(x: (p.rect.minX * scale).rounded() + shift.x.rounded(), y: (p.rect.minY * scale).rounded() + shift.y.rounded(), width: CGFloat(p.image.width), height: CGFloat(p.image.height)))
                c.restoreGState()
            }
            c.restoreGState(); return
        }
        for (i, p) in zip(here, pics) { if let p { c.draw(p.image, in: p.rect) } else { i.draw(c, in: r) } }
        c.restoreGState()
    }
}
