import AppKit

// All paper and grain is generated once, from fixed seeds. No image assets.

private struct Seeded: RandomNumberGenerator {
    var x: UInt64
    mutating func next() -> UInt64 {
        x &+= 0x9E3779B97F4A7C15
        var z = x
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum Texture {
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    static func context(_ w: Int, _ h: Int, _ space: CGColorSpace = sRGB) -> CGContext {
        CGContext(data: nil, width: max(1, w), height: max(1, h), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            ?? CGContext(data: nil, width: max(1, w), height: max(1, h), bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                         bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    }

    /// Seamless blurred noise, stretched to 0...1.
    private static func noise(_ n: Int, blur: Int, seed: UInt64) -> [Float] {
        var g = Seeded(x: seed)
        var v = (0..<n * n).map { _ in Float.random(in: 0...1, using: &g) }
        for _ in 0..<(blur > 0 ? 2 : 0) {
            var o = v
            for y in 0..<n { for x in 0..<n {
                var t: Float = 0
                for k in -blur...blur { t += v[y * n + (x + k + n) % n] }
                o[y * n + x] = t
            } }
            for y in 0..<n { for x in 0..<n {
                var t: Float = 0
                for k in -blur...blur { t += o[((y + k + n) % n) * n + x] }
                v[y * n + x] = t
            } }
        }
        let lo = v.min()!, hi = v.max()!
        return v.map { ($0 - lo) / max(0.0001, hi - lo) }
    }

    // MARK: Paper

    static let dark = paper(RGB(0x070707), grain: 8, mottle: 4, fibre: RGB(0xFFFFFF), fibreAlpha: 0.030, seed: 11)
    static let light = paper(RGB(0xEFEFEF), grain: 8, mottle: 7, fibre: RGB(0x404040), fibreAlpha: 0.055, seed: 23)

    private static func paper(_ base: RGB, grain: Float, mottle: Float, fibre: RGB, fibreAlpha: CGFloat, seed: UInt64) -> CGImage {
        let n = 512
        let fine = noise(n, blur: 0, seed: seed), mid = noise(n, blur: 1, seed: seed + 1), slow = noise(n, blur: 14, seed: seed + 2)
        let ctx = context(n, n)
        let row = ctx.bytesPerRow, px = ctx.data!.bindMemory(to: UInt8.self, capacity: row * n)
        for y in 0..<n { for x in 0..<n {
            let i = y * n + x
            let d = (fine[i] - 0.5) * grain * 0.7 + (mid[i] - 0.5) * grain + (slow[i] - 0.5) * mottle
            let o = y * row + x * 4
            func c(_ v: Double) -> UInt8 { UInt8(max(0, min(255, Float(v * 255) + d))) }
            px[o] = c(base.b); px[o + 1] = c(base.g); px[o + 2] = c(base.r); px[o + 3] = 255
        } }
        strands(ctx, fibre, fibreAlpha, seed: seed + 9)
        return ctx.makeImage()!
    }

    private static func strands(_ ctx: CGContext, _ fibre: RGB, _ fibreAlpha: CGFloat, seed: UInt64) {
        var g = Seeded(x: seed)
        ctx.setLineCap(.round)
        for _ in 0..<150 {
            let p = CGPoint(x: .random(in: 0...512, using: &g), y: .random(in: 0...512, using: &g))
            let t = CGFloat.random(in: 0...(2 * .pi), using: &g), l = CGFloat.random(in: 8...38, using: &g), k = CGFloat.random(in: -0.7...0.7, using: &g)
            ctx.setStrokeColor(fibre.cg(fibreAlpha * .random(in: 0.4...1.4, using: &g)))
            ctx.setLineWidth(.random(in: 0.7...1.5, using: &g))
            for ox in [-512, 0, 512] as [CGFloat] { for oy in [-512, 0, 512] as [CGFloat] {
                let a = CGPoint(x: p.x + ox, y: p.y + oy)
                ctx.move(to: a)
                ctx.addQuadCurve(to: CGPoint(x: a.x + cos(t) * l, y: a.y + sin(t) * l),
                                 control: CGPoint(x: a.x + cos(t + k) * l * 0.5, y: a.y + sin(t + k) * l * 0.5))
                ctx.strokePath()
            } }
        }
    }

    static func board(_ tone: BoardTone, _ pattern: BoardPattern, size: CGSize, scale: CGFloat, space: CGColorSpace) -> CGImage {
        let ctx = context(Int(size.width * scale), Int(size.height * scale), space)
        ctx.scaleBy(x: scale, y: scale)
        ctx.draw(tone == .dark ? dark : light, in: CGRect(x: 0, y: 0, width: 256, height: 256), byTiling: true)
        let ink = (tone == .dark ? RGB(0xFFFFFF) : RGB(0x202020)), gap: CGFloat = pattern == .lines ? 32 : 28
        ctx.setFillColor(ink.cg(tone == .dark ? 0.20 : 0.28)); ctx.setStrokeColor(ink.cg(tone == .dark ? 0.09 : 0.13)); ctx.setLineWidth(1)
        if pattern == .lines || pattern == .grid {
            for y in stride(from: size.height - gap, to: 0, by: -gap) { ctx.move(to: CGPoint(x: 0, y: y.rounded() + 0.5)); ctx.addLine(to: CGPoint(x: size.width, y: y.rounded() + 0.5)) }
            if pattern == .grid { for x in stride(from: gap, to: size.width, by: gap) { ctx.move(to: CGPoint(x: x + 0.5, y: 0)); ctx.addLine(to: CGPoint(x: x + 0.5, y: size.height)) } }
            ctx.strokePath()
        } else if pattern == .dots {
            for y in stride(from: size.height - gap, to: 0, by: -gap) { for x in stride(from: gap, to: size.width, by: gap) {
                ctx.fillEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
            } }
        }
        return ctx.makeImage()!
    }

    /// The lines or dots of a page, wherever you are looking. Far out, every other one is left away.
    static func marks(_ size: CGSize, _ pattern: BoardPattern, _ s: Sight, home: CGFloat) -> (path: CGPath, gap: CGFloat) {
        let m = CGMutablePath()
        var gap = (pattern == .lines ? 32 : 28) * s.zoom
        while gap < 13 { gap *= 2 }
        guard pattern != .plain else { return (m, gap) }
        func first(_ v: CGFloat) -> CGFloat { let r = v.truncatingRemainder(dividingBy: gap); return r < 0 ? r + gap : r }
        let x0 = first(s.x), y0 = first(home * s.zoom + s.y), half: CGFloat = pattern == .dots ? 0 : 0.5
        for y in stride(from: y0, through: size.height, by: gap) { m.move(to: CGPoint(x: pattern == .dots ? x0 - gap : 0, y: y.rounded() + half)); m.addLine(to: CGPoint(x: size.width + gap, y: y.rounded() + half)) }
        if pattern == .grid { for x in stride(from: x0, through: size.width, by: gap) { m.move(to: CGPoint(x: x.rounded() + 0.5, y: 0)); m.addLine(to: CGPoint(x: x.rounded() + 0.5, y: size.height)) } }
        return (m, gap)
    }
    static func markColour(_ tone: BoardTone, _ pattern: BoardPattern) -> CGColor {
        (tone == .dark ? RGB(0xFFFFFF) : RGB(0x202020)).cg(pattern == .dots ? (tone == .dark ? 0.20 : 0.28) : (tone == .dark ? 0.09 : 0.13))
    }
    static func mark(_ c: CGContext, _ size: CGSize, _ tone: BoardTone, _ pattern: BoardPattern, _ s: Sight, home: CGFloat) {
        let (p, gap) = marks(size, pattern, s, home: home)
        c.saveGState()
        c.setStrokeColor(markColour(tone, pattern)); c.setLineWidth(pattern == .dots ? 2 : 1)
        if pattern == .dots { c.setLineCap(.round); c.setLineDash(phase: 0, lengths: [0.001, gap]) }
        c.addPath(p); c.strokePath()
        c.restoreGState()
    }
    /// The board as it looks from anywhere.
    static func board(_ tone: BoardTone, _ pattern: BoardPattern, size: CGSize, scale: CGFloat, space: CGColorSpace, sight: Sight, home: CGFloat) -> CGImage {
        let plain = board(tone, sight.isHome ? pattern : .plain, size: size, scale: scale, space: space)
        guard !sight.isHome, pattern != .plain else { return plain }
        let c = context(plain.width, plain.height, space)
        c.draw(plain, in: CGRect(x: 0, y: 0, width: plain.width, height: plain.height))
        c.scaleBy(x: scale, y: scale)
        mark(c, size, tone, pattern, sight, home: home)
        return c.makeImage()!
    }
    /// The paper's own colour, without its grain.
    static func ground(_ tone: BoardTone) -> RGB {
        let c = context(1, 1); c.interpolationQuality = .high
        c.draw(tone == .dark ? dark : light, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let p = c.data!.bindMemory(to: UInt8.self, capacity: 4)
        return RGB(r: Double(p[2]) / 255, g: Double(p[1]) / 255, b: Double(p[0]) / 255)
    }

    // MARK: Pencil grain, a mask that is laid over a stroke

    private static let tooth: [Float] = {
        let a = noise(256, blur: 1, seed: 71), b = noise(256, blur: 0, seed: 72)
        return zip(a, b).map { x, y in
            let v = x * 0.8 + y * 0.2
            let t = min(1, max(0, (v - 0.32) / 0.34))
            return t * t * (3 - 2 * t)
        }
    }()
    private static var grains: [Int: CGImage] = [:]
    private static let lock = NSLock()      // strokes are drawn on several cores
    static func grain(_ amount: CGFloat) -> CGImage {
        lock.lock(); defer { lock.unlock() }
        let key = Int((amount * 12).rounded())
        // A new reference each time: CoreGraphics scales an image it has seen often a little differently, and strokes must always come out the same.
        if let g = grains[key] { return g.copy()! }
        let t = Float(key) / 12, ctx = context(256, 256), row = ctx.bytesPerRow
        let px = ctx.data!.bindMemory(to: UInt8.self, capacity: row * 256)
        for y in 0..<256 { for x in 0..<256 {
            let o = y * row + x * 4
            px[o] = 0; px[o + 1] = 0; px[o + 2] = 0
            px[o + 3] = UInt8(255 * (1 - t * (1 - tooth[y * 256 + x])))
        } }
        let g = ctx.makeImage()!
        grains[key] = g
        return g
    }

    // MARK: Airbrush and soft eraser tip

    private static var stamps: [RGB: CGImage] = [:]
    static func stamp(_ c: RGB) -> CGImage {
        lock.lock(); defer { lock.unlock() }
        if let s = stamps[c] { return s }
        if stamps.count > 40 { stamps.removeAll() }
        let ctx = context(256, 256)
        let stops: [CGFloat] = (0...16).map { CGFloat($0) / 16 }
        let cols = stops.map { t in c.cg(pow(cos(t * .pi / 2), 2)) } as CFArray
        let g = CGGradient(colorsSpace: sRGB, colors: cols, locations: stops)!
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: 128, y: 128), startRadius: 0, endCenter: CGPoint(x: 128, y: 128), endRadius: 128, options: [])
        let s = ctx.makeImage()!
        stamps[c] = s
        return s
    }
}
