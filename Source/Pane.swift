import AppKit
import SwiftUI

// The board as a small window: a page on a sheet of glass, moved by its corner.

/// Holds the page, its controls and the two corners, and keeps them in place.
final class PaneBox: NSView {
    static let rim: CGFloat = 7, foot: CGFloat = 40, round: CGFloat = 20
    static let least = CGSize(width: 440, height: 300)
    let sheet: NSView, glass: NSView, grip = Grip(), corner = SizeCorner()
    let edges = Edge.all.map(Edge.init)
    var laid: () -> Void = {}
    init(glass: NSView, sheet: NSView, size: CGSize) {
        self.glass = glass; self.sheet = sheet
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        for v in [glass, sheet] + edges + [grip, corner] { addSubview(v) }
        sheet.wantsLayer = true
        sheet.layer?.cornerRadius = PaneBox.round - PaneBox.rim; sheet.layer?.cornerCurve = .continuous; sheet.layer?.masksToBounds = true
        put()
    }
    required init?(coder: NSCoder) { nil }
    static func page(_ s: CGSize) -> CGRect { CGRect(x: rim, y: foot, width: s.width - rim * 2, height: s.height - foot - rim) }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); put() }
    override func resizeSubviews(withOldSize o: NSSize) { put() }
    private func put() {
        glass.frame = bounds; sheet.frame = PaneBox.page(bounds.size)
        grip.frame = CGRect(x: 5, y: 5, width: 66, height: PaneBox.foot - 10)
        corner.frame = CGRect(x: bounds.maxX - 28, y: 0, width: 28, height: PaneBox.foot - 4)
        edges.forEach { $0.frame = $0.place(in: bounds) }
        laid()
    }
}

/// Follows the pointer in screen points, with whatever is pressed: pen, mouse or trackpad.
class Handle: NSView {
    var began: () -> Void = {}, moved: (CGPoint) -> Void = { _ in }, ended: () -> Void = {}
    var cursor: NSCursor { .openHand }
    var title: String { "" }
    private(set) var held = false { didSet { needsDisplay = true } }
    private(set) var over = false { didSet { needsDisplay = true } }
    private var from = CGPoint.zero
    override init(frame: NSRect) { super.init(frame: frame) }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    // The window moves under the pointer, so where it is on the screen is what counts.
    private func spot(_ e: NSEvent) -> CGPoint { Stage.real ? NSEvent.mouseLocation : e.window?.convertPoint(toScreen: e.locationInWindow) ?? e.locationInWindow }
    override func mouseDown(with e: NSEvent) { Names.shared.hide(); held = true; from = spot(e); began(); if cursor == .openHand { NSCursor.closedHand.show() } }
    override func mouseDragged(with e: NSEvent) { guard held else { return }; let p = spot(e); moved(CGPoint(x: p.x - from.x, y: p.y - from.y)) }
    override func mouseUp(with e: NSEvent) { guard held else { return }; held = false; ended(); cursor.show() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    override func cursorUpdate(with e: NSEvent) { cursor.show() }
    override func mouseEntered(with e: NSEvent) { over = true; cursor.show(); Names.shared.enter(self, title, .above) }
    override func mouseExited(with e: NSEvent) { over = false; Names.shared.leave(self) }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .handle }
    override func accessibilityLabel() -> String? { title }
}

/// The corner you take hold of. It is ridged like the grip of a tool, so it feels different from the smooth glass.
final class Grip: Handle {
    override var title: String { "Drag to move" }
    override func draw(_ d: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5), big = PaneBox.round - 5, small: CGFloat = 7
        // Rounder at the window's own corner, so it follows it.
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX, y: r.maxY - small))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.midX, y: r.minY), radius: big)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.midY), radius: small)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.midX, y: r.maxY), radius: small)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.midY), radius: small)
        p.closeSubpath()
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let lit: CGFloat = held ? 1.7 : over ? 1.35 : 1
        c.addPath(p); c.setFillColor(CGColor(gray: 1, alpha: 0.07 * lit)); c.fillPath()
        c.saveGState(); c.addPath(p); c.clip()
        // Small raised studs: a light upper edge and a dark lower one each.
        let gap: CGFloat = 5
        var row = 0
        for y in stride(from: r.minY + 3.5, to: r.maxY, by: gap * 0.87) {
            for x in stride(from: r.minX + (row % 2 == 0 ? 3 : 3 + gap / 2), to: r.maxX, by: gap) {
                c.setFillColor(CGColor(gray: 0, alpha: 0.55)); c.fillEllipse(in: CGRect(x: x - 1.15, y: y - 1.65, width: 2.3, height: 2.3))
                c.setFillColor(CGColor(gray: 1, alpha: min(0.85, 0.36 * lit))); c.fillEllipse(in: CGRect(x: x - 1, y: y - 0.85, width: 2, height: 2))
            }
            row += 1
        }
        c.restoreGState()
        c.addPath(p); c.setStrokeColor(CGColor(gray: 1, alpha: 0.13 * lit)); c.setLineWidth(1); c.strokePath()
    }
}
final class SizeCorner: Handle {
    override var title: String { "Drag to resize" }
    override var cursor: NSCursor { .frameResize(position: .bottomRight, directions: .all) }
    override func draw(_ d: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.setStrokeColor(CGColor(gray: 1, alpha: held || over ? 0.9 : 0.5)); c.setLineWidth(1.4); c.setLineCap(.round)
        let x = bounds.maxX - 10, y = bounds.minY + 10
        for l in [11, 6] as [CGFloat] { c.move(to: CGPoint(x: x - l, y: y)); c.addLine(to: CGPoint(x: x, y: y + l)) }
        c.strokePath()
    }
}

struct PaneGlass: View {
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Pager(small: true).frame(height: PaneBox.foot).padding(.leading, 76).padding(.trailing, 30).frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(Plate(shape: RoundedRectangle(cornerRadius: PaneBox.round, style: .continuous)))
    }
}

/// The sides and upper corners, which pull like those of any window. They lie on the rim, so they take nothing from the page.
final class Edge: Handle {
    static let all: [NSCursor.FrameResizePosition] = [.top, .left, .right, .bottom, .topLeft, .topRight], far: CGFloat = 18
    let at: NSCursor.FrameResizePosition
    init(_ at: NSCursor.FrameResizePosition) { self.at = at; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override var cursor: NSCursor { .frameResize(position: at, directions: .all) }
    override func accessibilityLabel() -> String? { "Resize" }
    func place(in b: CGRect) -> CGRect {
        let t = PaneBox.rim, k = Edge.far, f = PaneBox.foot - 4
        switch at {
        case .top: return CGRect(x: k, y: b.maxY - t, width: b.width - k * 2, height: t)
        case .left: return CGRect(x: 0, y: f, width: t, height: b.height - f - k)
        case .right: return CGRect(x: b.maxX - t, y: f, width: t, height: b.height - f - k)
        case .bottom: return CGRect(x: 73, y: 0, width: b.width - 73 - 28, height: 5)
        case .topLeft: return CGRect(x: 0, y: b.maxY - k, width: k, height: k)
        default: return CGRect(x: b.maxX - k, y: b.maxY - k, width: k, height: k)
        }
    }
    override func hitTest(_ p: NSPoint) -> NSView? {
        guard let h = super.hitTest(p) else { return nil }
        if let b = superview as? PaneBox, at == .topLeft || at == .topRight, b.sheet.frame.insetBy(dx: 3, dy: 3).contains(p) { return nil }
        return h
    }
}

extension Conductor {
    /// The sheet the board is on: the small window, or the whole screen.
    var boardSheet: Overlay? { state.boardOn ? pane ?? active : nil }
    /// Everything that can be drawn on.
    var sheets: [Overlay] { overlays + [pane].compactMap { $0 } }

    /// Where it was last time, or a comfortable size in the middle.
    private func paneFrame(on s: NSRect) -> NSRect {
        let w = min(660, s.width * 0.6).rounded(), h = (w * s.height / s.width + PaneBox.foot).rounded()
        guard let k = state.s.boardSpot else { return NSRect(x: (s.midX - w / 2).rounded(), y: (s.midY - h / 2).rounded(), width: w, height: h) }
        return fitted(k.offsetBy(dx: s.minX, dy: s.minY), s)
    }
    /// Never bigger than the screen, and never where you cannot reach it.
    private func fitted(_ r: NSRect, _ s: NSRect) -> NSRect {
        // The strip keeps its edge, or it would lie on the corner you move the window by.
        var s = s
        if let t = strip, s.insetBy(dx: -20, dy: 0).contains(CGPoint(x: s.minX + 1, y: t.frame.midY)), abs(t.frame.minX - s.minX) < 90 { let w = StripMetrics(large: state.s.largeStrip).width + 16; s.origin.x += w; s.size.width -= w }
        let w = min(s.width, max(PaneBox.least.width, r.width)), h = min(s.height, max(PaneBox.least.height, r.height))
        return NSRect(x: min(s.maxX - w, max(s.minX, r.minX)).rounded(), y: min(s.maxY - h, max(s.minY, r.minY)).rounded(), width: w.rounded(), height: h.rounded())
    }
    private func free(near p: CGPoint) -> NSRect? { NSScreen.screens.first { $0.area.contains(p) }?.free }

    func openPane(from host: Overlay) {
        guard pane == nil, let s = NSScreen.screens.first(where: { Overlay.id($0) == host.id }), let board = pages[host.name]?.board else { return }
        let o = Overlay(small: host, board: board, frame: paneFrame(on: s.free), glass: FirstClickHost(rootView: PaneGlass().environmentObject(state)))
        wire(o)
        pane = o; lastUsed = o
        o.showBoard(true, state.s, animated: false)
        let b = o.pane!
        var start = NSRect.zero
        let began = { [weak self, weak o] in
            guard let s = self, let o else { return }
            start = o.panel.frame; o.canvas.finishNote(); s.state.flyout = nil
            if s.state.tray { s.state.tray = false; s.placeTray() }
        }
        let ended = { [weak self, weak o] in
            guard let s = self, let o, let v = s.free(near: CGPoint(x: o.panel.frame.midX, y: o.panel.frame.midY)) ?? s.free(near: Stage.pointer) else { return }
            let f = s.fitted(o.panel.frame, v)
            if f != o.panel.frame { o.panel.glide(to: f, alpha: 1, 0.16) { [weak self] in self?.placeRuler(); self?.placeBar() } }
            s.state.s.boardSpot = f.offsetBy(dx: -v.minX, dy: -v.minY)
            o.panel.invalidateShadow()
        }
        b.grip.began = began; b.grip.ended = ended
        b.grip.moved = { [weak self, weak o] d in
            o?.panel.setFrameOrigin(CGPoint(x: (start.minX + d.x).rounded(), y: (start.minY + d.y).rounded()))
            self?.placeRuler(); self?.placeBar()
        }
        // Whatever is opposite the side you pull stays where it is.
        func pull(_ h: Handle, _ x: CGFloat, _ y: CGFloat) {
            h.began = began; h.ended = ended
            h.moved = { [weak self, weak o] d in
                let w = max(PaneBox.least.width, start.width + d.x * x).rounded(), h = max(PaneBox.least.height, start.height + d.y * y).rounded()
                o?.panel.setFrame(NSRect(x: x < 0 ? start.maxX - w : start.minX, y: y < 0 ? start.maxY - h : start.minY, width: w, height: h), display: true)
                self?.placeRuler(); self?.placeBar()
            }
        }
        pull(b.corner, 1, -1)
        for e in b.edges {
            switch e.at {
            case .top: pull(e, 0, 1); case .bottom: pull(e, 0, -1); case .left: pull(e, -1, 0); case .right: pull(e, 1, 0)
            case .topLeft: pull(e, -1, 1); default: pull(e, 1, 1)
            }
        }
        o.panel.alphaValue = 0
        guard state.drawing, !picking else { return }
        let f = o.panel.frame
        o.panel.setFrameOrigin(CGPoint(x: f.minX, y: f.minY - 14))
        o.panel.orderFrontRegardless(); o.panel.glide(to: f, alpha: 1, 0.2)
        if let g = guest { stepBack(for: g) }
    }
    func closePane() {
        guard let o = pane else { return }
        o.canvas.cancel(); o.canvas.deselect()
        if o.canvas.ruler != nil { hideRuler() }
        pane = nil
        if lastUsed === o || lastUsed == nil { lastUsed = overlays.first { $0.id == o.id } }
        o.panel.ignoresMouseEvents = true
        o.panel.glide(to: o.panel.frame.offsetBy(dx: 0, dy: -10), alpha: 0, 0.15) { o.panel.orderOut(nil) }
    }
    /// Between the small window and the whole screen. You keep seeing what you were looking at.
    func resizeBoard() {
        guard state.boardOn, !sheets.contains(where: { $0.canvas.isDrawing }) else { return }
        if state.boardFull { setBoard(true); return }
        guard let o = pane, let host = overlays.first(where: { $0.id == o.id }) else { return }
        let c = o.canvas, page = c.page, seen = c.bounds.applying(c.sight.t.inverted()), all = host.canvas.bounds.applying(page.sight.t.inverted())
        // What matters is the ink in view, or the empty spot you went to. If the whole screen shows it anyway, it opens as it always does.
        let ink = page.items.map(\.bounds).filter { $0.intersects(seen) }.reduce(CGRect.null) { $0.union($1.intersection(seen)) }
        if !all.insetBy(dx: -2, dy: -2).contains(ink.isNull ? seen : ink), c.sight != c.home {
            let z = min(1, c.sight.zoom), m = host.canvas.bounds
            page.sight = Sight(zoom: z, x: m.midX - seen.midX * z, y: m.midY - seen.midY * z).snapped(host.canvas.inkScale)
        }
        setBoard(true, full: true)
    }

    // MARK: Spotlight and Siri

    /// They open, take the keyboard and show over your drawing. When they go everything is as it was.
    func guestChanged(_ g: Guest?) {
        guest = g
        if g != nil { letGoOfKeys(); Names.shared.hide(); state.flyout = nil; ring?.close(choosing: false) }
        refreshKeys()
        guard let g else {
            for o in sheets { o.panel.level = o.pane == nil ? .ink : .board }
            rulerPanel?.level = .ink; if state.drawing { toFront() }
            return
        }
        stepBack(for: g)
    }
    /// Under the search box, but still over your apps.
    private func stepBack(for g: Guest) {
        guard state.drawing else { return }
        // A step lower, or right behind it when it is an ordinary window, to stay over your apps.
        for p in [pane?.panel, rulerPanel].compactMap({ $0 }) + overlays.map(\.panel) where p.level.rawValue >= g.layer {
            p.level = NSWindow.Level(rawValue: max(0, g.layer - 1))
            if Stage.real, g.layer <= 0 { p.order(.below, relativeTo: g.window) }
        }
        if let r = rulerPanel, Stage.real, let o = overlays.first { r.order(.above, relativeTo: o.panel.windowNumber) }
        if let p = pane, Stage.real, let o = overlays.first { p.panel.order(.above, relativeTo: o.panel.windowNumber) }
    }
    private func toFront() {
        overlays.forEach { $0.panel.orderFrontRegardless() }
        rulerPanel?.orderFrontRegardless(); pane?.panel.orderFrontRegardless(); strip.orderFrontRegardless()
        for p in [pager, tray, bar].compactMap({ $0 }) { p.orderFrontRegardless() }
    }
}
