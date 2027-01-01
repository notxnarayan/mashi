import AppKit
import CoreText

// Draws the app icon: an M cut from a block, മ (the first letter of മഷി) standing behind it, and the pointer that draws.
// Flat colours and hard edges only. The letters come from the font the app carries.
@main enum MakeIcon {
    static func main() {
        let out = CommandLine.arguments[1]
        for (n, s) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
            let px = n * s, g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            g.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
            final(g, tile: night, back: 0x35596E, right: 0x3A7FA0, down: 0x1F4F68, arrow: blueArrow, m: big, ma: behind, p: tip)
            try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(n)x\(n)\(s == 2 ? "@2x" : "").png"))
        }
    }
}
private let night = 0x12181E
private let X: CTFont = {
    let all = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: FileManager.default.currentDirectoryPath + "/Fonts/BalooChettan2.ttc") as CFURL) as! [CTFontDescriptor]
    return CTFontCreateWithFontDescriptor(all.first { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String == "BalooChettan2-ExtraBold" }!, 800, nil)
}()
private let big = M(162, 176, 462), behind = Ma(384, 392, 478).subtracting(CGPath(rect: CGRect(x: 300, y: 300, width: 150, height: 262), transform: nil), using: .winding), tip = pointer(652, 394, 12.6), blueArrow = (0x86C0DA, 0x3F85A5, 0x24566F)
private func M(_ x: Double, _ y: Double, _ w: Double) -> CGPath { Mark.glyph(X, "M", CGRect(x: x, y: y, width: w, height: w)) }
private func Ma(_ x: Double, _ y: Double, _ w: Double) -> CGPath { Mark.glyph(X, "മ", CGRect(x: x, y: y, width: w, height: w)) }
private func fill(_ g: CGContext, _ p: CGPath, _ c: Int) { g.addPath(p); g.setFillColor(Mark.c(c)); g.fillPath() }
private func grow(_ p: CGPath, _ w: CGFloat) -> CGPath { p.union(p.copy(strokingWithWidth: w * 2, lineCap: .round, lineJoin: .round, miterLimit: 4), using: .winding) }
/// The letter as a block: one flat colour for its side, hard edges, no shine.
private func block(_ p: CGPath, _ d: CGFloat) -> CGPath { var o = p; for i in stride(from: CGFloat(4), through: d, by: 4) { var t = CGAffineTransform(translationX: i, y: -i); o = o.union(p.copy(using: &t)!, using: .winding) }; return o }
private func pointer(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) -> CGPath { Mark.arrow(CGPoint(x: x, y: y), s) }
private func flatten(_ p: CGPath) -> [[CGPoint]] { var all: [[CGPoint]] = [], q: [CGPoint] = []; p.applyWithBlock { e in let e = e.pointee, n = e.points; switch e.type { case .moveToPoint: if q.count > 1 { all.append(q) }; q = [n[0]]; case .addLineToPoint: q.append(n[0]); case .addQuadCurveToPoint: let a = q.last!; for k in 1...16 { let t = CGFloat(k) / 16, u = 1 - t; q.append(CGPoint(x: u * u * a.x + 2 * u * t * n[0].x + t * t * n[1].x, y: u * u * a.y + 2 * u * t * n[0].y + t * t * n[1].y)) }; case .addCurveToPoint: let a = q.last!; for k in 1...20 { let t = CGFloat(k) / 20, u = 1 - t; q.append(CGPoint(x: u*u*u*a.x + 3*u*u*t*n[0].x + 3*u*t*t*n[1].x + t*t*t*n[2].x, y: u*u*u*a.y + 3*u*u*t*n[0].y + 3*u*t*t*n[1].y + t*t*t*n[2].y)) }; case .closeSubpath: if let f = q.first { q.append(f) }; @unknown default: break } }; if q.count > 1 { all.append(q) }; return all }
/// Cut from a block: what faces right is one tone, what faces down another.
private func cut(_ g: CGContext, _ p: CGPath, _ d: CGFloat, right: Int, down: Int, face: Int) {
    fill(g, block(p, d), down)
    for q in flatten(p) { var area: CGFloat = 0; for i in 1..<q.count { area += q[i - 1].x * q[i].y - q[i].x * q[i - 1].y }; let w: CGFloat = area > 0 ? 1 : -1
        let m = CGMutablePath(); for i in 1..<q.count { let a = q[i - 1], b = q[i], nx = (b.y - a.y) * w, ny = -(b.x - a.x) * w; if nx > 0, nx > -ny * 1.15, nx - ny > 0 { m.addLines(between: [a, b, CGPoint(x: b.x + d, y: b.y - d), CGPoint(x: a.x + d, y: a.y - d)]); m.closeSubpath() } }
        g.addPath(m); g.setFillColor(Mark.c(right)); g.setStrokeColor(Mark.c(right)); g.setLineWidth(1); g.drawPath(using: .fillStroke) }
    fill(g, p, face) }
private func final(_ g: CGContext, tile: Int, back: Int, right: Int, down: Int, arrow: (Int, Int, Int), m: CGPath, ma: CGPath, p: CGPath, d: CGFloat = 40, pd: CGFloat = 18) {
    g.saveGState(); g.addPath(Mark.sq); g.clip(); g.setFillColor(Mark.c(tile)); g.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024)); fill(g, ma, back); fill(g, grow(block(m, d), 18), tile); cut(g, m, d, right: right, down: down, face: 0xFFFFFF); fill(g, grow(block(p, pd), 18), tile); cut(g, p, pd, right: arrow.1, down: arrow.2, face: arrow.0); g.restoreGState() }
private enum Mark {
    static func c(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }

    static func fit(_ p: CGPath, _ box: CGRect) -> CGPath { let b = p.boundingBoxOfPath, k = min(box.width / b.width, box.height / b.height); var t = CGAffineTransform(translationX: box.midX, y: box.midY).scaledBy(x: k, y: k).translatedBy(x: -b.midX, y: -b.midY); return p.copy(using: &t)! }

    static func glyph(_ font: CTFont, _ s: String, _ box: CGRect) -> CGPath {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font])), run = (CTLineGetGlyphRuns(l) as! [CTRun])[0]; var g = CGGlyph(); CTRunGetGlyphs(run, CFRange(location: 0, length: 1), &g)
        return fit(CTFontCreatePathForGlyph(font, g, nil)!, box)
    }
    static let sq = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)

    /// The pointer everybody knows, its tip at a point.
    static func arrow(_ at: CGPoint, _ s: CGFloat) -> CGPath {
        let q: [(CGFloat, CGFloat)] = [(0, 0), (0, -17), (3.9, -13.4), (6.6, -19.6), (9.5, -18.3), (6.9, -12.3), (12.1, -12.1)], m = CGMutablePath(); m.addLines(between: q.map { CGPoint(x: at.x + $0.0 * s, y: at.y + $0.1 * s) }); m.closeSubpath()
        return m.union(m.copy(strokingWithWidth: s * 1.3, lineCap: .round, lineJoin: .round, miterLimit: 4), using: .winding)
    }
}
