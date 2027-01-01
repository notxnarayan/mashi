import AppKit
import SwiftUI

// Circle menus: press the shortcut, move the pen towards a slot, let go.

/// An action drawn as its icon, or as its actual ink for colours.
struct ActionGlyph: View {
    let action: Action
    var size: CGFloat = 15
    var tone = Tone.text
    @EnvironmentObject var state: AppState
    var body: some View {
        if case .colour(let i) = action {
            Circle().fill(state.s.palette.indices.contains(i) ? Color(state.s.palette[i]) : .clear)
                .overlay(Circle().strokeBorder(Tone.text.opacity(0.35), lineWidth: 1)).frame(width: size * 1.25, height: size * 1.25)
        } else if action == .eraserUp || action == .eraserDown {
            // The eraser with a small sign, so it is not mistaken for pen thickness.
            Image(systemName: action.symbol).font(.system(size: size * 0.92)).foregroundStyle(tone)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: action == .eraserUp ? "plus" : "minus").font(.system(size: size * 0.52, weight: .bold)).foregroundStyle(tone)
                        .frame(width: size * 0.5, height: size * 0.5).offset(x: size * 0.42, y: -size * 0.16)
                }.offset(x: -size * 0.12)
        } else if action == .eraserDial {
            Image(systemName: action.symbol).font(.system(size: size * 0.92)).foregroundStyle(tone)
                .overlay(alignment: .topTrailing) { Image(systemName: "plusminus").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(tone).offset(x: size * 0.46, y: -size * 0.2) }.offset(x: -size * 0.12)
        } else if case .saved(let i) = action, let p = state.s.saved.first(where: { $0.id == i }) {
            // The pen over a line of its own ink, as thick as it draws.
            VStack(spacing: size * 0.12) {
                Image(systemName: p.kind.symbol).font(.system(size: size * 0.8)).foregroundStyle(tone)
                Capsule().fill(Color(p.look.color)).overlay(Capsule().strokeBorder(Tone.text.opacity(p.look.color.luminance < 0.12 ? 0.4 : 0), lineWidth: 0.5))
                    .frame(width: size * 1.15, height: min(size * 0.42, max(1.5, size * 0.1 * sqrt(p.look.size))))
            }
        } else { Image(systemName: action.symbol).font(.system(size: size)).foregroundStyle(tone) }
    }
}

/// How strongly the pen, at angle `at`, swells the ring at angle `t`. Smooth, like the Dock.
struct Swell {
    var at: Double, amount: Double, width: Double
    func callAsFunction(_ t: Double) -> Double {
        let d = remainder(t - at, 2 * .pi) / width
        return amount * exp(-d * d)
    }
    /// Wide enough to touch the neighbours without lifting the whole ring.
    static func width(_ n: Int) -> Double { min(0.72, max(0.4, 2 * .pi / Double(max(1, n)) * 0.8)) }
}

/// A flat ring that thickens towards the pen.
struct Band: InsettableShape {
    var swell: Swell, size: CGFloat, inset: CGFloat = 0
    static let thick: CGFloat = 50, out: CGFloat = 8, into: CGFloat = 2
    var animatableData: AnimatablePair<Double, Double> {
        get { .init(swell.at, swell.amount) }
        set { swell.at = newValue.first; swell.amount = newValue.second }
    }
    func inset(by a: CGFloat) -> Band { var b = self; b.inset += a; return b }
    static func middle(_ k: Double, _ size: CGFloat) -> CGFloat { size / 2 - thick / 2 + (out - into) / 2 * k }
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), n = 180
        func loop(_ range: [Int], _ radius: (Double) -> CGFloat) -> Path {
            var p = Path()
            for (i, k) in range.enumerated() {
                let t = Double(k) / Double(n) * 2 * .pi, d = radius(swell(t)), q = CGPoint(x: c.x + cos(t) * d, y: c.y + sin(t) * d)
                i == 0 ? p.move(to: q) : p.addLine(to: q)
            }
            p.closeSubpath()
            return p
        }
        var p = loop(Array(0..<n)) { size / 2 + Band.out * $0 - inset }
        p.addPath(loop((0..<n).reversed()) { size / 2 - Band.thick - Band.into * $0 + inset })     // wound the other way, so it is a hole
        return p
    }
}

/// Fine lines halfway between the slots. Their ends keep the same distance from the edge as it swells.
struct Dividers: Shape {
    var swell: Swell, size: CGFloat, count: Int
    static let gap: CGFloat = 9
    var animatableData: AnimatablePair<Double, Double> {
        get { .init(swell.at, swell.amount) }
        set { swell.at = newValue.first; swell.amount = newValue.second }
    }
    static func angle(_ i: Int, of n: Int) -> Double { (Double(i) + 0.5) / Double(n) * 2 * .pi - .pi / 2 }
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard count > 1 else { return p }
        for i in 0..<count {
            let t = Dividers.angle(i, of: count), k = swell(t), x = cos(t), y = sin(t)
            let a = size / 2 - Band.thick - Band.into * k + Dividers.gap, b = size / 2 + Band.out * k - Dividers.gap
            p.move(to: CGPoint(x: r.midX + x * a, y: r.midY + y * a)); p.addLine(to: CGPoint(x: r.midX + x * b, y: r.midY + y * b))
        }
        return p
    }
}

final class RingState: ObservableObject {
    @Published var hot: Int?
    @Published var angle = -Double.pi / 2      // where the pen is, never jumping at the wrap
    @Published var near = false
    @Published var open = false
    @Published var dial: Dial?
    var count = 0
    /// Turns the size by as much as the pen went round. Nothing jumps when the dial opens.
    func turn(_ dx: CGFloat, _ dy: CGFloat, dead: CGFloat) {
        guard var d = dial, hypot(dx, dy) > dead else { grip = nil; return }
        let t = atan2(dy, dx)
        if let g = grip {
            d.place = min(1, max(0, d.place + remainder(t - g, 2 * .pi) / Dial.sweep))
            if d.value != dial!.value { d.set(d.value) }
            dial = d; angle = d.angle
        }
        grip = t
    }
    private var grip: Double?
    func become(_ d: Dial) {
        grip = nil
        withAnimation(.easeOut(duration: 0.16)) { hot = nil; dial = d }
        withAnimation(.spring(duration: 0.3, bounce: 0.15)) { angle += remainder(d.angle - angle, 2 * .pi); near = true }
    }
    func point(_ dx: CGFloat, _ dy: CGFloat, dead: CGFloat) {
        let h = RingMenu.slot(dx, dy, of: count, dead: dead)
        if h != nil {
            let t = atan2(dy, dx), was = near
            let next = angle + remainder(t - angle, 2 * .pi)
            if was { angle = next } else { var now = Transaction(); now.disablesAnimations = true; withTransaction(now) { angle = next } }
        }
        if h != hot { hot = h }
        if (h != nil) != near { withAnimation(.smooth(duration: 0.2)) { near = h != nil } }
    }
}

/// A size being set by going round the ring.
struct Dial {
    static let sweep = 5.2, start = Double.pi / 2 + (2 * .pi - sweep) / 2       // from low on the left, over the top, to low on the right
    let range: ClosedRange<Double>, bend: Double, colour: RGB?, first: Double
    let set: (Double) -> Void
    var place: Double
    var value: Double {
        let v = range.lowerBound + pow(place, bend) * (range.upperBound - range.lowerBound)
        return v < 10 ? (v * 10).rounded() / 10 : v.rounded()
    }
    var angle: Double { Dial.start + place * Dial.sweep }
    init(_ v: Double, _ r: ClosedRange<Double>, bend b: Double, colour c: RGB?, set f: @escaping (Double) -> Void) {
        range = r; bend = b; colour = c; first = v; set = f
        place = pow(min(1, max(0, (v - r.lowerBound) / (r.upperBound - r.lowerBound))), 1 / b)
    }
    /// The size of whatever is in hand, or of the eraser.
    static func forTool(_ st: AppState, eraser: Bool) -> Dial {
        if eraser || { if case .eraser = st.tool { return true }; return false }() {
            return Dial(st.s.eraser.size, 4...150, bend: 1.6, colour: nil) { st.s.eraser.size = $0 }
        }
        if case .shape = st.tool { return Dial(st.s.shape.size, 1...40, bend: 1.8, colour: st.s.shape.color) { st.s.shape.size = $0 } }
        if st.tool == .text { return Dial(st.s.text.size, 8...150, bend: 1.8, colour: st.s.text.color) { st.s.text.size = $0 } }
        if st.tool == .laser { return Dial(st.s.laser.size, 3...60, bend: 1.6, colour: st.s.laser.color) { st.s.laser.size = $0 } }
        let k = st.s.lastPen, p = st.pen(k)
        return Dial(p.size, 1...150, bend: 2.2, colour: p.color) { st.s.pens[k.rawValue, default: .standard(k)].size = $0 }
    }
}

/// Dots that grow round the ring, with the chosen one lit, and the real size in the middle.
private struct DialFace: View {
    let dial: Dial, size: CGFloat
    var body: some View {
        let n = 25, r = Band.middle(0, size), hole = size - Band.thick * 2 - 22, d = CGFloat(dial.value)
        ZStack {
            ForEach(0..<n, id: \.self) { i in
                let k = Double(i) / Double(n - 1), t = Dial.start + k * Dial.sweep
                Circle().fill(Tone.text.opacity(k <= dial.place + 0.001 ? 0.9 : 0.26)).frame(width: 2.5 + 7.5 * k, height: 2.5 + 7.5 * k)
                    .offset(x: cos(t) * r, y: sin(t) * r)
            }
            Circle().fill(.white).frame(width: 17, height: 17).shadow(color: .black.opacity(0.5), radius: 3)
                .offset(x: cos(dial.angle) * Band.middle(1, size), y: sin(dial.angle) * Band.middle(1, size))
            Group {
                if let c = dial.colour { Circle().fill(Color(c)).overlay(Circle().strokeBorder(Tone.text.opacity(0.35), lineWidth: 1)) }
                else { Circle().strokeBorder(Tone.text.opacity(0.9), lineWidth: 1.5).background(Circle().fill(Tone.lift)) }
            }.frame(width: min(hole, d), height: min(hole, d))
            Text(dial.value < 10 ? String(format: "%.1f", dial.value) : "\(Int(dial.value))").font(.mashi(12, .medium)).monospacedDigit().foregroundStyle(Tone.text)
                .padding(.horizontal, 9).frame(height: 22).modifier(Plate(shape: Capsule()))
                .offset(y: size / 2 - Band.thick - 4)
        }
    }
}

/// The icons, redrawn at every step of the swell so they grow with the glass.
private struct RingIcons: View, Animatable {
    var swell: Swell
    static let grow: CGFloat = 0.3
    let list: [Action], hot: Int?, size: CGFloat, glyph: CGFloat
    var animatableData: Double { get { swell.amount } set { swell.amount = newValue } }
    var body: some View {
        ZStack {
            ForEach(Array(list.enumerated()), id: \.offset) { i, a in
                let k = swell(Double(i) / Double(max(1, list.count)) * 2 * .pi - .pi / 2)
                // Drawn large and shrunk, so a grown icon stays sharp.
                ActionGlyph(action: a, size: glyph * (1 + RingIcons.grow), tone: hot == i ? .white : Tone.soft)
                    .scaleEffect((1 + RingIcons.grow * k) / (1 + RingIcons.grow))
                    .offset(RingMenu.offset(i, of: list.count, Band.middle(k, size)))
            }
        }
    }
}

struct RingView: View {
    let menu: RingMenu
    @ObservedObject var ring: RingState
    @EnvironmentObject var state: AppState
    /// Room for the swell, the spring's overshoot and the shadow.
    static let margin = Band.out * 1.3 + 26
    var body: some View {
        let list = menu.actions, n = list.count, d = CGFloat(menu.size)
        let swell = Swell(at: ring.angle, amount: ring.near ? 1 : 0, width: Swell.width(n))
        ZStack {
            // Bigger than the ring, so the tint reaches all of the swell.
            Color.clear.frame(width: d + Self.margin * 2, height: d + Self.margin * 2).modifier(Plate(shape: Band(swell: swell, size: d)))
            if let dial = ring.dial { DialFace(dial: dial, size: d).transition(.opacity) }
            else {
                Dividers(swell: swell, size: d, count: n).stroke(Tone.text.opacity(0.2), style: StrokeStyle(lineWidth: 1, lineCap: .round)).transition(.opacity)
                RingIcons(swell: swell, list: list, hot: ring.hot, size: d, glyph: 17).transition(.opacity)
            }
            if let h = ring.hot, list.indices.contains(h) {
                Text(list[h].title).font(.mashi(11.5, .medium)).foregroundStyle(Tone.text).lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.horizontal, 10).frame(height: 24).frame(maxWidth: d - Band.thick * 2 - 8)
                    .fixedSize(horizontal: true, vertical: false)
                    .modifier(Plate(shape: Capsule()))
                    .transition(.opacity)
            }
        }
        .frame(width: d, height: d)
        .padding(Self.margin)
        .animation(.easeOut(duration: 0.12), value: ring.hot)
        .scaleEffect(ring.open ? 1 : 0.86).opacity(ring.open ? 1 : 0)
        .animation(.spring(duration: 0.2, bounce: 0.18), value: ring.open)
    }
}

/// Covers the screen while a menu is open, so only the direction matters, not how far you go.
final class RingCatcher: NSView {
    var center = CGPoint.zero
    var moved: (CGFloat, CGFloat, Bool) -> Void = { _, _, _ in }    // offset with y down, pressed
    var released: () -> Void = {}
    var cancelled: () -> Void = {}
    override func hitTest(_ p: NSPoint) -> NSView? { self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    override func cursorUpdate(with event: NSEvent) { NSCursor.arrow.show() }
    private func send(_ e: NSEvent, _ down: Bool) { let p = convert(e.locationInWindow, from: nil); moved(p.x - center.x, center.y - p.y, down) }
    override func mouseMoved(with e: NSEvent) { send(e, false) }
    override func mouseDown(with e: NSEvent) { send(e, true) }
    override func mouseDragged(with e: NSEvent) { send(e, true) }
    override func mouseUp(with e: NSEvent) { send(e, true); released() }
    override func rightMouseDown(with e: NSEvent) { cancelled() }
}

final class RingHost {
    let menu: RingMenu
    let ring = RingState()
    let panel: QuietPanel
    private let opened = Date()
    private var done = false
    private let finish: (Action?) -> Void
    private let state: AppState
    private var moved = false
    var isDial: Bool { ring.dial != nil }

    init(_ menu: RingMenu, at p: CGPoint, on screen: NSScreen, state: AppState, dial: Action? = nil, finish: @escaping (Action?) -> Void) {
        self.menu = menu; self.finish = finish; self.state = state
        panel = QuietPanel(frame: screen.area, level: NSWindow.Level(rawValue: NSWindow.Level.flyout.rawValue + 1))
        panel.setFrame(screen.area, display: false)
        let d = CGFloat(menu.size), r = d / 2 + Band.out + 10, edge = RingView.margin, b = screen.area
        let c = CGPoint(x: min(b.width - r, max(r, p.x - b.minX)), y: min(b.height - r, max(r, p.y - b.minY)))
        let catcher = RingCatcher(frame: NSRect(origin: .zero, size: b.size))
        catcher.center = c
        let host = NSHostingView(rootView: RingView(menu: menu, ring: ring).environmentObject(state))
        host.frame = NSRect(x: c.x - d / 2 - edge, y: c.y - d / 2 - edge, width: d + edge * 2, height: d + edge * 2)
        catcher.addSubview(host)
        panel.contentView = catcher
        panel.ignoresMouseEvents = false
        ring.count = menu.actions.count
        let dead = (d / 2 - Band.thick) * 0.6
        catcher.moved = { [weak self] dx, dy, _ in
            guard let s = self, !s.done else { return }
            guard s.isDial else { s.ring.point(dx, dy, dead: dead); return }
            let was = s.ring.dial?.place
            s.ring.turn(dx, dy, dead: dead * 0.5)
            if s.ring.dial?.place != was { s.moved = true }
        }
        if let dial { ring.become(Dial.forTool(state, eraser: dial == .eraserDial)) }
        catcher.released = { [weak self] in self?.close(choosing: true) }
        catcher.cancelled = { [weak self] in self?.close(choosing: false) }
        panel.orderFrontRegardless()
        DispatchQueue.main.async { [ring] in ring.open = true }
    }
    /// Letting go of a held shortcut picks too. A quick press just leaves the menu open.
    func keyReleased() { if Date().timeIntervalSince(opened) > 0.3, ring.hot != nil || isDial && moved { close(choosing: true) } }
    /// Follows a pen that something else is listening to.
    func steer(_ p: CGPoint) {
        guard let c = panel.contentView as? RingCatcher else { return }
        c.moved(p.x - panel.frame.minX - c.center.x, c.center.y - (p.y - panel.frame.minY), true)
    }
    /// `keep` is false when Esc or the right button says to forget it.
    func close(choosing: Bool, keep: Bool = false) {
        guard !done else { return }
        if choosing, !isDial, let h = ring.hot, menu.actions.indices.contains(h), [.dial, .eraserDial].contains(menu.actions[h]) {
            // The menu turns into the dial, right where it is.
            ring.become(Dial.forTool(state, eraser: menu.actions[h] == .eraserDial)); return
        }
        if let d = ring.dial, !choosing, !keep { d.set(d.first) }
        done = true
        let list = menu.actions, pick = choosing ? ring.hot.flatMap { list.indices.contains($0) ? list[$0] : nil } : nil
        panel.ignoresMouseEvents = true
        ring.open = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [panel] in panel.orderOut(nil) }
        finish(pick)
    }
}

// MARK: Settings page

struct RingsTab: View {
    @EnvironmentObject var state: AppState
    @Local private var chosen: String?
    @Local private var slot: Int?

    private var menu: RingMenu? { state.s.rings.first { $0.id == chosen } ?? state.s.rings.first }
    private func edit(_ f: (inout RingMenu) -> Void) {
        guard let id = menu?.id, let i = state.s.rings.firstIndex(where: { $0.id == id }) else { return }
        f(&state.s.rings[i])
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 4) {
                ForEach(state.s.rings) { r in
                    Button { chosen = r.id; slot = nil; state.recording = nil } label: {
                        HStack {
                            Text(r.name.isEmpty ? "Untitled" : r.name).font(.mashi(12.5)).foregroundStyle(menu?.id == r.id ? Tone.text : Tone.soft).lineLimit(1)
                            Spacer()
                            Text(state.s.keys["ring." + r.id]?.label ?? "").font(.mashi(11)).foregroundStyle(Tone.soft)
                        }.padding(.horizontal, 10).frame(height: 32)
                    }.buttonStyle(PressStyle(on: menu?.id == r.id))
                }
                Button {
                    let m = RingMenu.fresh(state.s.rings.count + 1)
                    state.s.rings.append(m); chosen = m.id; slot = nil; state.recording = .ring(m.id)
                } label: { Label("Add menu", systemImage: "plus").foregroundStyle(Tone.text).frame(maxWidth: .infinity) }
                    .plateButton().padding(.top, 6)
                Spacer()
            }
            .frame(width: 160).padding(16)
            Rectangle().fill(Tone.line).frame(width: 1)
            if let menu { editor(menu) }
            else { Text("Add a menu to begin.").font(.mashi(12)).foregroundStyle(Tone.soft).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }

    private func editor(_ m: RingMenu) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TextField("Name", text: Binding { m.name } set: { n in edit { $0.name = n } })
                    .textFieldStyle(.plain).font(.mashi(13)).foregroundStyle(Tone.text)
                    .padding(.horizontal, 10).frame(height: 27).background(Capsule().fill(Tone.faint))
                Text("Opens with").font(.mashi(12)).foregroundStyle(Tone.soft)
                KeyButton(action: .ring(m.id)).frame(width: 90)
                Button {
                    state.recording = nil
                    var n = state.s
                    n.rings.removeAll { $0.id == m.id }; n.keys["ring." + m.id] = nil
                    for i in n.rings.indices { n.rings[i].items.removeAll { $0 == "ring." + m.id } }
                    state.s = n; chosen = nil; slot = nil
                } label: { Image(systemName: "trash").foregroundStyle(Tone.text) }.plateButton().named("Delete this menu")
            }
            HStack(alignment: .center, spacing: 20) {
                RingEditor(menu: m, slot: $slot) { a, b in edit { r in let x = r.items.remove(at: a); r.items.insert(x, at: b) }; slot = b }
                    .frame(width: 226, height: 226)
                VStack(alignment: .leading, spacing: 10) {
                    Text(slot == nil ? "Pick anything below to add it. Click a slot to change it, or drag it round to reorder." : "Pick a replacement below, or remove this slot.")
                        .font(.mashi(11.5)).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button { if let i = slot { edit { if $0.items.indices.contains(i) { $0.items.remove(at: i) } } }; slot = nil } label: { Text("Remove slot").foregroundStyle(Tone.text) }
                            .plateButton().disabled(slot == nil || m.items.count < 2)
                        if slot != nil { Button { slot = nil } label: { Text("Done").foregroundStyle(Tone.text) }.plateButton() }
                    }
                    Bar(title: m.ownRadius == nil ? "Radius, fits its contents" : "Radius", value: Binding { m.radius } set: { v in edit { $0.ownRadius = v.rounded() } }, range: RingMenu.radii) { "\(Int($0))" }
                    HStack {
                        Text("\(m.items.count) of \(RingMenu.most) slots").font(.mashi(11)).foregroundStyle(Tone.soft)
                        Spacer()
                        Button { edit { $0.ownRadius = nil } } label: { Text("Fit to contents").foregroundStyle(Tone.text) }.plateButton()
                            .opacity(m.ownRadius == nil ? 0 : 1).disabled(m.ownRadius == nil)
                    }
                }
            }
            Rectangle().fill(Tone.line).frame(height: 1)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(choices(m), id: \.0) { g in
                        HStack(alignment: .top, spacing: 8) {
                            Text(g.0).font(.mashi(11.5)).foregroundStyle(Tone.soft).lineLimit(2).lineHeight(.exact(points: 14)).frame(width: 58, height: 31, alignment: .leading)
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(31), spacing: 4), count: 12), alignment: .leading, spacing: 4) {
                                ForEach(g.1, id: \.self) { a in
                                    Button { put(a, m) } label: { ActionGlyph(action: a, size: 14).frame(width: 31, height: 31) }
                                        .buttonStyle(PressStyle(on: slot.map { m.items.indices.contains($0) && m.items[$0] == a.id } ?? false))
                                        .named(a.title).accessibilityLabel(a.title)
                                        .disabled(slot == nil && m.items.count >= RingMenu.most)
                                }
                            }
                        }
                    }
                }.padding(.bottom, 14)
            }
        }
        .padding([.top, .horizontal], 16)
    }
    private func put(_ a: Action, _ m: RingMenu) {
        edit { r in
            if let i = slot, r.items.indices.contains(i) { r.items[i] = a.id }
            else if r.items.count < RingMenu.most { r.items.append(a.id) }
        }
    }
    private func choices(_ m: RingMenu) -> [(String, [Action])] {
        var g = Action.groups.filter { $0.0 != "Colours" }
        if !state.s.saved.isEmpty { g.insert(("Saved", state.s.saved.map { .saved($0.id) }), at: 0) }
        g.append(("Colours", state.s.palette.indices.map { .colour($0) }))
        let others = state.s.rings.filter { $0.id != m.id }.map { Action.ring($0.id) }
        g.append(("Other", [.toggle] + others))
        return g
    }
}

struct RingEditor: View {
    let menu: RingMenu
    @Binding var slot: Int?
    let move: (Int, Int) -> Void
    @Local private var held: Int?
    @Local private var at = CGSize.zero

    var body: some View {
        GeometryReader { g in
            let full = min(g.size.width, g.size.height), n = menu.items.count
            // Grows with the real radius, squeezed to fit this page.
            let share = (menu.radius - RingMenu.radii.lowerBound) / (RingMenu.radii.upperBound - RingMenu.radii.lowerBound)
            let d = full * (0.76 + 0.24 * share), r = Band.middle(0, d)
            ZStack {
                let band = Band(swell: Swell(at: 0, amount: 0, width: 1), size: d)
                band.fill(Tone.faint).overlay(band.stroke(Tone.line, lineWidth: 1))
                Dividers(swell: Swell(at: 0, amount: 0, width: 1), size: d, count: n).stroke(Tone.text.opacity(0.2), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                ForEach(Array(menu.items.enumerated()), id: \.offset) { i, id in
                    ZStack {
                        Circle().fill(slot == i ? Tone.lift : .clear).overlay(Circle().strokeBorder(Tone.text.opacity(slot == i ? 0.7 : 0), lineWidth: 1))
                        if let a = Action(id: id) { ActionGlyph(action: a, size: 15) }
                    }
                    .frame(width: 36, height: 36).contentShape(Circle())
                    .scaleEffect(held == i ? 1.15 : 1)
                    .offset(held == i ? at : RingMenu.offset(i, of: n, r))
                    .zIndex(held == i ? 1 : 0)
                    .named(Action(id: id)?.title ?? "")
                }
                Text(slot.flatMap { menu.items.indices.contains($0) ? Action(id: menu.items[$0])?.title : nil } ?? menu.name)
                    .font(.mashi(11.5)).foregroundStyle(Tone.soft).multilineTextAlignment(.center).lineLimit(2).frame(width: max(20, d - Band.thick * 2 - 10))
            }
            .frame(width: d, height: d).contentShape(Circle()).frame(width: full, height: full).coordinateSpace(name: "ring")
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("ring")).onChanged { v in
                func off(_ p: CGPoint) -> CGSize { CGSize(width: p.x - full / 2, height: p.y - full / 2) }
                let far = hypot(v.translation.width, v.translation.height) > 5
                if held == nil, far {
                    let s = off(v.startLocation)
                    held = RingMenu.slot(s.width, s.height, of: n, dead: 20)
                }
                if held != nil { at = off(v.location) }
            }.onEnded { v in
                let e = CGSize(width: v.location.x - full / 2, height: v.location.y - full / 2), to = RingMenu.slot(e.width, e.height, of: n, dead: 20)
                if let h = held { if let to, to != h { move(h, to) } }
                else { slot = to == slot ? nil : to }
                held = nil
            })
            .animation(.easeOut(duration: 0.14), value: held)
            .animation(.easeOut(duration: 0.18), value: menu.items)
            .animation(.spring(duration: 0.28, bounce: 0.15), value: menu.radius)
        }
    }
}
