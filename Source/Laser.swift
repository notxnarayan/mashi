import AppKit

/// A light that follows the pen and leaves nothing behind. It never touches the page or its history.
final class LaserTrail {
    private struct Spot { var p: CGPoint, at: TimeInterval }
    private var spots: [Spot] = [], timer: Timer?, held = false
    private var look = LaserSettings()
    private let glow = CAShapeLayer(), core = CAShapeLayer(), heart = CAShapeLayer()
    var isLit: Bool { !spots.isEmpty }
    var count: Int { spots.count }

    init() { for l in [glow, core, heart] { l.zPosition = 30; l.actions = ["path": NSNull(), "fillColor": NSNull(), "opacity": NSNull()] } }

    func begin(_ p: CGPoint, _ s: LaserSettings, in host: CALayer, scale: CGFloat) {
        look = s; held = true
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for l in [glow, core, heart] where l.superlayer !== host { host.addSublayer(l) }
        for l in [glow, core, heart] { l.contentsScale = scale }
        glow.fillColor = s.color.cg(0.28); core.fillColor = s.color.cg()
        // Hot in the middle, as a real one is.
        heart.fillColor = LaserTrail.hot(s.color).cg()
        CATransaction.commit()
        // A gap in time keeps two strokes apart.
        spots.append(Spot(p: CGPoint(x: CGFloat.nan, y: 0), at: CACurrentMediaTime()))
        add(p)
        guard timer == nil else { return }
        timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.show() }
        RunLoop.main.add(timer!, forMode: .common)
    }
    static func hot(_ c: RGB) -> RGB { RGB(r: c.r * 0.35 + 0.65, g: c.g * 0.35 + 0.65, b: c.b * 0.35 + 0.65) }
    func add(_ p: CGPoint) {
        if let l = spots.last, !l.p.x.isNaN, l.p.distance(p) < 1 { spots[spots.count - 1].at = CACurrentMediaTime() } else { spots.append(Spot(p: p, at: CACurrentMediaTime())) }
        show()
    }
    func end() { held = false }
    func stop() {
        timer?.invalidate(); timer = nil; spots = []; held = false
        for l in [glow, core, heart] { l.removeFromSuperlayer(); l.path = nil }
    }
    private func show() {
        let now = CACurrentMediaTime(), life = look.stays, fade = 0.45
        if held, let l = spots.indices.last { spots[l].at = now }         // the tip stays lit while it is down
        spots.removeAll { now - $0.at > life + fade }
        guard spots.contains(where: { !$0.p.x.isNaN }) else { stop(); return }
        let wide = CGMutablePath(), thin = CGMutablePath(), fine = CGMutablePath(), r = CGFloat(look.size) / 2
        for run in spots.split(whereSeparator: { $0.p.x.isNaN }) {
            let s = run.map { q -> Sample in
                let k = 1 - max(0, now - q.at - life) / fade
                return Sample(p: q.p, r: r * CGFloat(max(0.02, k)), a: 1)
            }
            wide.addPath(Ink.path(s.map { Sample(p: $0.p, r: $0.r * 1.9, a: 1) }, .round)); thin.addPath(Ink.path(s.map { Sample(p: $0.p, r: $0.r * 0.9, a: 1) }, .round))
            fine.addPath(Ink.path(s.map { Sample(p: $0.p, r: $0.r * 0.34, a: 1) }, .round))
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        glow.path = wide; core.path = thin; heart.path = fine
        CATransaction.commit()
    }
}
