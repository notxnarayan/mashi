import AppKit
import SwiftUI

/// A straightedge on the glass. Lines started beside it run along it. The pen moves it by its middle and turns it by its ends.
final class Ruler: ObservableObject {
    static let long: CGFloat = 640, wide: CGFloat = 54, end: CGFloat = 90
    @Published var angle: CGFloat = 0           // counted the usual way, up from the right
    @Published var held = false
    @Published var mm: CGFloat = 5              // points to a millimetre on this display
    var center = CGPoint.zero
    enum Part { case middle, end }
    struct Edge {
        let on: CGPoint, along: CGPoint, out: CGPoint
        /// The nearest place on the edge, as far off it as the nib is wide.
        func guide(_ p: CGPoint, off: CGFloat) -> CGPoint {
            let u = (p.x - on.x) * along.x + (p.y - on.y) * along.y
            return CGPoint(x: on.x + along.x * u + out.x * off, y: on.y + along.y * u + out.y * off)
        }
    }
    private var along: CGPoint { CGPoint(x: cos(angle), y: sin(angle)) }
    /// How far along the ruler a point is, and how far to its side.
    func place(_ p: CGPoint) -> (u: CGFloat, v: CGFloat) {
        let d = along, x = p.x - center.x, y = p.y - center.y
        return (x * d.x + y * d.y, -x * d.y + y * d.x)
    }
    func part(at p: CGPoint) -> Part? {
        let (u, v) = place(p)
        guard abs(v) <= Ruler.wide / 2, abs(u) <= Ruler.long / 2 else { return nil }
        return abs(u) > Ruler.long / 2 - Ruler.end ? .end : .middle
    }
    func edge(near p: CGPoint, within: CGFloat) -> Edge? {
        let (u, v) = place(p), gap = abs(v) - Ruler.wide / 2
        guard gap >= 0, gap <= within, abs(u) <= Ruler.long / 2 + 12 else { return nil }
        let d = along, s: CGFloat = v > 0 ? 1 : -1, n = CGPoint(x: -d.y * s, y: d.x * s)
        return Edge(on: CGPoint(x: center.x + n.x * Ruler.wide / 2, y: center.y + n.y * Ruler.wide / 2), along: d, out: n)
    }
    /// Settles on every 15 degrees when it is close.
    static func settle(_ a: CGFloat) -> CGFloat {
        let step = CGFloat.pi / 12, near = (a / step).rounded() * step
        return abs(a - near) < 1.3 * .pi / 180 ? near : a
    }
    /// The angle a person would read off it, 0 to 179.
    var degrees: Int { let d = Int((angle * 180 / .pi).rounded()) % 180; return d < 0 ? d + 180 : d }
}

private struct RulerShape: InsettableShape {
    var angle: CGFloat, less: CGFloat = 0
    func inset(by a: CGFloat) -> RulerShape { var s = self; s.less += a; return s }
    func path(in r: CGRect) -> Path {
        let b = CGRect(x: -Ruler.long / 2, y: -Ruler.wide / 2, width: Ruler.long, height: Ruler.wide).insetBy(dx: less, dy: less)
        return Path(roundedRect: b, cornerRadius: 9 - less, style: .continuous).applying(CGAffineTransform(rotationAngle: -angle).concatenating(CGAffineTransform(translationX: r.midX, y: r.midY)))
    }
}

struct RulerFace: View {
    @ObservedObject var ruler: Ruler
    static let side = Ruler.long + 44
    var body: some View {
        ZStack {
            Color.clear.modifier(Plate(shape: RulerShape(angle: ruler.angle)))
            Canvas { c, s in
                var fine = Path(), main = Path()
                let w = Ruler.wide, start = -Ruler.long / 2 + 14, n = Int((Ruler.long - 28) / ruler.mm)
                for i in 0...n {
                    let x = start + CGFloat(i) * ruler.mm, l: CGFloat = i % 10 == 0 ? 13 : i % 5 == 0 ? 9 : 5
                    for side in [-1.0, 1] as [CGFloat] {
                        let y = side * (w / 2 - 2)
                        if i % 10 == 0 { main.move(to: CGPoint(x: x, y: y)); main.addLine(to: CGPoint(x: x, y: y - side * l)) }
                        else { fine.move(to: CGPoint(x: x, y: y)); fine.addLine(to: CGPoint(x: x, y: y - side * l)) }
                    }
                }
                c.translateBy(x: s.width / 2, y: s.height / 2); c.rotate(by: .radians(-ruler.angle))
                c.stroke(fine, with: .color(Tone.text.opacity(0.42)), lineWidth: 0.75)
                c.stroke(main, with: .color(Tone.text.opacity(0.85)), lineWidth: 1)
                for i in stride(from: 10, through: n, by: 10) {
                    let x = start + CGFloat(i) * ruler.mm
                    guard abs(x) > 30 else { continue }                 // the angle is there
                    c.draw(Text("\(i / 10)").font(.mashi(10)).foregroundStyle(Tone.soft), at: CGPoint(x: x, y: 0))
                }
                c.draw(Text("\(ruler.degrees)°").font(.mashi(13, .medium)).foregroundStyle(ruler.held ? Color.white : Tone.text), at: .zero)
            }
        }
        .frame(width: Self.side, height: Self.side)
    }
}

extension Conductor {
    func toggleRuler() {
        if rulerPanel != nil { hideRuler(); return }
        guard let o = active else { return }
        let b = o.canvas.bounds, s = NSScreen.screens.first { Overlay.id($0) == o.id }
        let real = CGDisplayScreenSize(o.id)
        ruler.mm = real.width > 50 ? min(12, max(2.5, o.pageSize.width / real.width)) : 5
        if !b.insetBy(dx: 40, dy: 40).contains(ruler.center) { ruler.center = CGPoint(x: b.midX.rounded(), y: (o.pane == nil ? s?.visibleFrame.midY ?? b.midY : b.midY).rounded()); ruler.angle = 0 }
        o.canvas.ruler = ruler
        let p = QuietPanel(frame: .zero, level: o.panel.level)
        p.ignoresMouseEvents = true                 // the pen reaches it through the sheet below
        p.contentView = FirstClickHost(rootView: RulerFace(ruler: ruler).environmentObject(state))
        p.alphaValue = 0
        rulerPanel = p; state.rulerOn = true
        placeRuler(); p.orderFrontRegardless(); p.glide(to: p.frame, alpha: 1, 0.18)
    }
    func hideRuler() {
        sheets.forEach { $0.canvas.ruler = nil }
        state.rulerOn = false
        guard let p = rulerPanel else { return }
        rulerPanel = nil
        p.glide(to: p.frame, alpha: 0, 0.14) { p.orderOut(nil) }
    }
    func placeRuler() {
        guard let p = rulerPanel, let o = sheets.first(where: { $0.canvas.ruler != nil }) else { return }
        let d = RulerFace.side
        p.setFrame(NSRect(x: o.origin.x + ruler.center.x - d / 2, y: o.origin.y + ruler.center.y - d / 2, width: d, height: d), display: false)
    }
}
