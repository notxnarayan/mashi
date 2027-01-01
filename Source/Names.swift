import AppKit
import SwiftUI

// The name of a tool, beside it while the pointer rests there.

final class Names {
    static let shared = Names()
    enum Side { case right, above }
    private(set) var panel: QuietPanel?
    private(set) var text = ""
    private weak var on: NSView?
    private var waiting: DispatchWorkItem?, last = 0.0

    /// Text as "Pen  (P)": the name, and its key after it in a softer tone.
    func enter(_ v: NSView, _ t: String, _ side: Side) {
        guard !t.isEmpty else { return }
        waiting?.cancel(); on = v; muted = nil
        // The first one takes a moment. From there to the next it is at once, as along the Dock.
        let soon = panel != nil || CACurrentMediaTime() - last < 0.35
        let w = DispatchWorkItem { [weak self, weak v] in if let v, self?.on === v { self?.show(v, t, side) } }
        waiting = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (soon ? 0.02 : 0.38), execute: w)
    }
    func leave(_ v: NSView) {
        guard on === v else { return }
        waiting?.cancel(); on = nil
        // Kept for a blink, so moving to the next icon does not flash.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in if self?.on == nil { self?.hide() } }
    }
    /// Checks against where the pointer really is: when it is quick, macOS skips telling some icons that it came or went.
    func follow(_ p: CGPoint, in w: NSWindow?) {
        let hit = spots.allObjects.first { $0.window === w && $0.convert($0.bounds, to: nil).contains(p) }
        guard hit !== on else { return }
        if let hit, !hit.name.isEmpty { if hit !== muted { enter(hit, hit.name, hit.side) } } else if let o = on, o.window === w { leave(o) }
        if hit !== muted { muted = nil }
    }
    private let spots = NSHashTable<NameSpot>.weakObjects()
    private weak var muted: NSView?         // just pressed, so its name stays away until you come back
    func add(_ s: NameSpot) { spots.add(s) }
    func hide() {
        waiting?.cancel(); muted = on ?? muted; on = nil
        guard let p = panel else { return }
        panel = nil; text = ""; last = CACurrentMediaTime()
        p.glide(to: p.frame, alpha: 0, 0.1) { p.orderOut(nil) }
    }
    private func show(_ v: NSView, _ t: String, _ side: Side) {
        guard let w = v.window, w.isVisible, w.alphaValue > 0.5 else { return }
        let at = w.convertToScreen(v.convert(v.bounds, to: nil))
        let host = FirstClickHost(rootView: NameFace(text: t).environmentObject(AppState.shared)), z = host.fittingSize
        let s = NSScreen.screens.first { $0.area.intersects(at) }?.area ?? at.insetBy(dx: -400, dy: -400)
        var o: CGPoint
        switch side {
        case .right: o = CGPoint(x: at.maxX + 12, y: at.midY - z.height / 2)
        case .above: o = CGPoint(x: at.midX - z.width / 2, y: at.maxY + 7); if o.y + z.height > s.maxY - 4 { o.y = at.minY - 7 - z.height }
        }
        o.x = min(s.maxX - z.width - 6, max(s.minX + 6, o.x))
        let f = NSRect(x: o.x.rounded(), y: o.y.rounded(), width: z.width, height: z.height), isNew = panel == nil
        let p = panel ?? QuietPanel(frame: f, level: NSWindow.Level(rawValue: NSWindow.Level.flyout.rawValue + 1))
        p.contentView = host; p.ignoresMouseEvents = true; p.hasShadow = true
        if isNew { p.alphaValue = 0; p.setFrame(f.offsetBy(dx: side == .right ? -5 : 0, dy: side == .above ? -4 : 0), display: true) }
        panel = p; text = t
        if isNew { p.orderFrontRegardless(); p.glide(to: f, alpha: 1, 0.13) } else { p.setFrame(f, display: true); p.alphaValue = 1; p.invalidateShadow() }
    }
}

struct NameFace: View {
    let text: String
    var body: some View {
        let cut = text.range(of: "  ("), name = cut.map { String(text[..<$0.lowerBound]) } ?? text
        let key = cut.map { String(text[$0.upperBound...].dropLast()) }
        HStack(spacing: 7) {
            Text(name).foregroundStyle(Tone.text)
            if let key { Text(key).foregroundStyle(Tone.soft) }
        }
        .font(.mashi(11.5)).lineLimit(1).padding(.horizontal, 10).frame(height: 24).fixedSize().sheet(12)
    }
}

/// Notices the pointer without being in its way, whichever app is in front.
final class NameSpot: NSView {
    var name = "", side = Names.Side.above
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { Names.shared.enter(self, name, side) }
    override func mouseExited(with e: NSEvent) { Names.shared.leave(self) }
    override func viewWillMove(toWindow w: NSWindow?) { super.viewWillMove(toWindow: w); if w == nil { Names.shared.leave(self) } }
}
private struct NameSpotView: NSViewRepresentable {
    let name: String, side: Names.Side
    func makeNSView(context: Context) -> NameSpot { let v = NameSpot(); v.name = name; v.side = side; Names.shared.add(v); return v }
    func updateNSView(_ v: NameSpot, context: Context) { v.name = name; v.side = side }
}
extension View {
    func named(_ name: String, _ side: Names.Side = .above) -> some View { background(NameSpotView(name: name, side: side)).accessibilityHint(name) }
}
