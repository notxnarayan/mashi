import SwiftUI

/// The property wrapper behind `@State`. The macro form needs a plugin that only ships with full Xcode.
typealias Local = SwiftUI.State

// MARK: Materials

enum Tone {
    /// Near black, with the logo's blue kept for what is chosen and for the sliders. Everything else is neutral, so glass can show through it.
    static let night = Color(.sRGB, red: 0x0B / 255, green: 0x0D / 255, blue: 0x0F / 255), steel = Color(.sRGB, red: 0x3C / 255, green: 0x62 / 255, blue: 0x75 / 255), sky = Color(.sRGB, red: 0x94 / 255, green: 0xB3 / 255, blue: 0xC1 / 255)
    static let plate = night
    static let text = Color(white: 0.94)
    static let soft = Color(.sRGB, red: 0.70, green: 0.72, blue: 0.735)
    static let line = Color.white.opacity(0.11)
    static let lift = steel.opacity(0.55)
    static let faint = Color.white.opacity(0.065)
}
extension Color { init(_ c: RGB) { self.init(.sRGB, red: c.r, green: c.g, blue: c.b) } }

/// The one surface everything lies on: strip, panels and circle menus with the hub's look, Settings with its own.
/// Plain is dark, a little see-through, with a fine lit edge, and the same at any size. The other two are Apple's Liquid Glass.
struct Plate<S: InsettableShape>: ViewModifier {
    let shape: S
    var settings = false
    @EnvironmentObject var state: AppState
    func body(content: Content) -> some View {
        let l = settings ? state.s.settingsLook : state.s.hubLook
        content
            .background {
                // Only what lies behind changes with the look, so nothing in front of it starts over.
                if l.style == .plain { shape.fill(Tone.plate.opacity(l.opacity)) }
                else {
                    // The darkness stops short of the rim, so the glass keeps its bright edge.
                    Tone.night.opacity(l.opacity).mask(shape.inset(by: 1.5).blur(radius: 0.7)).allowsHitTesting(false)
                        .glassEffect(l.style == .clear ? Glass.clear : Glass.regular.tint(Tone.night.opacity(0.88)), in: shape)
                }
            }
            .overlay {
                if l.style == .plain {
                    ZStack {
                        shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                        shape.inset(by: 1).strokeBorder(Color.white.opacity(0.045), lineWidth: 1)
                    }.allowsHitTesting(false)
                }
            }
            .native()
    }
}
/// A quiet rounded button on the plate.
struct PlateButton: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Face(c: c) }
    private struct Face: View {
        let c: ButtonStyleConfiguration
        @Local private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            c.label.font(.mashi(12)).lineLimit(1).padding(.horizontal, 11).frame(minHeight: 24)
                .background(Capsule().fill(Color.white.opacity(c.isPressed ? 0.2 : over && enabled ? 0.14 : 0.075)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.13), lineWidth: 1))
                .contentShape(Capsule()).opacity(enabled ? 1 : 0.35)
                .animation(.easeOut(duration: 0.12), value: over).animation(.easeOut(duration: 0.1), value: c.isPressed)
                .onHover { over = $0 }
        }
    }
}
extension View {
    func sheet(_ r: CGFloat) -> some View { modifier(Plate(shape: RoundedRectangle(cornerRadius: r, style: .continuous))) }
    func plateButton() -> some View { buttonStyle(PlateButton()) }
    /// These windows are never focused on purpose, so controls must not look switched off.
    func native() -> some View {
        environment(\.colorScheme, .dark).environment(\.controlActiveState, .active).tint(Tone.sky)
    }
}

struct PressStyle: ButtonStyle {
    var on = false
    var radius: CGFloat = 10
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, on: on, radius: radius) }
    private struct Face: View {
        let c: ButtonStyleConfiguration, on: Bool, radius: CGFloat
        @Local private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            c.label
                .onChange(of: c.isPressed) { _, down in if down { Names.shared.hide() } }
                .contentShape(Rectangle())
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(on ? Tone.lift : over && enabled ? Tone.faint : .clear))
                .scaleEffect(c.isPressed ? 0.94 : 1)
                .opacity(enabled ? 1 : 0.32)
                .animation(.easeOut(duration: 0.12), value: c.isPressed)
                .animation(.easeOut(duration: 0.12), value: over)
                .animation(.easeOut(duration: 0.16), value: on)
                .onHover { over = $0 }
        }
    }
}

// MARK: Strip

/// Where the pointer is along the strip. Kept apart from the rest, so only the icons follow it.
final class Wave: ObservableObject {
    static let shared = Wave()
    @Published private(set) var at: CGFloat?
    func move(_ y: CGFloat?) { if at != y { at = y } }
    /// Like the Dock: largest under the pointer, its neighbours a little, the rest not at all.
    static let most: CGFloat = 0.45
    static func size(_ away: CGFloat, cell: CGFloat) -> CGFloat { let d = away / (cell * 0.95); return 1 + most * exp(-d * d) }
}
private struct Wavy: ViewModifier {
    let middle: CGFloat, cell: CGFloat, on: Bool
    @ObservedObject private var wave = Wave.shared
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        let k = wave.at.map { on && !still ? Wave.size($0 - middle, cell: cell) : 1 } ?? 1
        // Drawn at its largest and shrunk, so a grown icon stays sharp.
        content.scaleEffect(k / (1 + Wave.most)).animation(.interactiveSpring(response: wave.at == nil ? 0.3 : 0.16, dampingFraction: 0.86), value: k)
    }
}
/// Follows the pointer over the strip without being in its way, whichever app is in front.
final class WaveSpot: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag, .activeAlways, .inVisibleRect], owner: self))
    }
    private func follow(_ e: NSEvent) { Wave.shared.move(convert(e.locationInWindow, from: nil).y); Names.shared.follow(e.locationInWindow, in: window) }
    // While the pointer is here it is looked at once per frame, so a move that macOS does not report is not missed.
    private var link: CADisplayLink?
    @objc private func look() {
        guard let w = window, w.isVisible, w.alphaValue > 0.05 else { stop(); return }
        let p = w.convertPoint(fromScreen: Stage.pointer)
        guard bounds.contains(convert(p, from: nil)) else { stop(); Names.shared.follow(p, in: w); return }
        Wave.shared.move(convert(p, from: nil).y); Names.shared.follow(p, in: w)
    }
    private func stop() { link?.invalidate(); link = nil; Wave.shared.move(nil) }
    override func viewWillMove(toWindow w: NSWindow?) { super.viewWillMove(toWindow: w); if w == nil { stop() } }
    override func mouseEntered(with e: NSEvent) {
        follow(e)
        guard link == nil, Stage.away == 0 else { return }
        link = displayLink(target: self, selector: #selector(look)); link?.add(to: .main, forMode: .common)
    }
    override func mouseMoved(with e: NSEvent) { follow(e) }
    override func mouseDragged(with e: NSEvent) { follow(e) }
    override func mouseExited(with e: NSEvent) { stop() }
}
private struct WaveSpotView: NSViewRepresentable {
    func makeNSView(context: Context) -> WaveSpot { WaveSpot() }
    func updateNSView(_ v: WaveSpot, context: Context) {}
}

struct StripView: View {
    @EnvironmentObject var state: AppState
    private var m: StripMetrics { StripMetrics(large: state.s.largeStrip) }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(StripMetrics.rows.enumerated()), id: \.offset) { i, group in
                if i > 0 { Rectangle().fill(Tone.line).frame(width: m.cell - 14, height: 1).frame(height: m.gap) }
                ForEach(Array(group.enumerated()), id: \.element) { j, item in cell(item, m.middle(i, j)) }
            }
        }
        .padding(m.pad)
        .frame(width: m.width, height: m.height)
        .background(WaveSpotView())
        .sheet(m.width / 2)
    }

    @ViewBuilder private func cell(_ item: StripItem, _ y: CGFloat) -> some View {
        switch item {
        case .flyout(let f):
            Button { tap(f) } label: { face(f, y) }
                .buttonStyle(PressStyle(on: inHand(f) || state.flyout == f, radius: m.cell / 2)).named(state.flyout == f ? "" : name(f), .right).accessibilityLabel(name(f))
        case .act(.tool(let t)):
            let on = state.tool == t && !state.pointing
            Button { state.flyout = nil; state.select(t); learn(.tool(t)) } label: { glyph(t.symbol, on, y, ink(t)) }
                .buttonStyle(PressStyle(on: on, radius: m.cell / 2)).named(t.title + key(.tool(t)), .right).accessibilityLabel(t.title)
        case .act(.point):
            Button { Conductor.shared.perform(.point); learn(.point) } label: { glyph(Action.point.symbol, state.pointing, y, Tone.sky) }
                .buttonStyle(PressStyle(on: state.pointing, radius: m.cell / 2)).named("Pointer" + key(.point), .right).accessibilityLabel("Pointer")
        case .act(.more):
            Button { Conductor.shared.perform(.more) } label: { glyph(Action.more.symbol, false, y) }
                .buttonStyle(PressStyle(radius: m.cell / 2)).named(state.moreOpen ? "Fewer tools" : "More tools", .right).accessibilityLabel(state.moreOpen ? "Fewer tools" : "More tools")
        case .act(let a):
            Button { Conductor.shared.perform(a); learn(a) } label: { glyph(a.symbol, false, y) }
                .buttonStyle(PressStyle(radius: m.cell / 2)).named((a == .quit ? "Quit" : a.title) + key(a), .right).accessibilityLabel(a.title)
                .disabled(a == .undo && !state.canUndo || a == .redo && !state.canRedo || a == .clear && !state.hasInk)
        }
    }
    private func key(_ a: Action) -> String { state.s.keys[a.id].map { "  (\($0.label))" } ?? "" }
    /// After a few clicks on the same thing, its key.
    private func learn(_ a: Action) { if let t = state.clicked(a) { Conductor.shared.placeNote(tip: t) } }
    private func ink(_ t: Tool) -> Color {
        switch t { case .pen(let k): Color(state.pen(k).color); case .laser: Color(state.s.laser.color); default: Color(SelectionLayers.blue) }
    }
    /// The simple strip gives one pen a button of its own, so this one shows another.
    private var penFace: PenKind { state.compact && state.s.setup.extra == .pen(state.s.lastPen) ? .pen : state.s.lastPen }
    private func name(_ f: Flyout) -> String {
        switch f {
        case .pens: "Pens" + key(.tool(.pen(penFace))); case .shapes: "Shapes" + key(.tool(.shape(state.s.lastShape))); case .erasers: "Erasers" + key(.tool(.eraser(state.s.lastEraser))); case .colour: "Colour"
        case .board: "Board" + key(.board); case .save: "Save"
        }
    }
    private func inHand(_ f: Flyout) -> Bool {
        if state.pointing, f != .board { return false }
        if state.compact, state.tool == state.s.setup.extra, f != .board { return false }
        return switch (f, state.tool) {
        case (.pens, .pen), (.shapes, .shape), (.shapes, .text), (.shapes, .laser), (.erasers, .eraser): true
        case (.board, _): state.boardOn
        default: false
        }
    }
    private func tap(_ f: Flyout) {
        if state.flyout == f { state.flyout = nil; return }
        switch f {
        case .board: if !state.boardOn { Conductor.shared.perform(.board) }        // opens at once, its paper beside it
        case .pens: let k = penFace; state.select(.pen(k)); learn(.tool(.pen(k)))
        case .shapes: if state.tool != .text, state.tool != .laser { state.select(.shape(state.s.lastShape)) }
        case .erasers: state.select(.eraser(state.s.lastEraser)); learn(.tool(.eraser(state.s.lastEraser)))
        default: break
        }
        state.flyout = f
    }
    @ViewBuilder private func face(_ f: Flyout, _ y: CGFloat) -> some View {
        switch f {
        case .pens: glyph(penFace.symbol, inHand(f), y, Color(state.pen(penFace).color))
        case .shapes:
            if state.tool == .text || state.tool == .laser { glyph(state.tool.symbol, true, y, Color(state.colour)) }
            else { glyph(state.s.lastShape.symbol, inHand(f), y, Color(state.s.shape.color)) }
        case .erasers: glyph(state.s.lastEraser.symbol, inHand(f), y)
        case .colour:
            Circle().fill(Color(state.colour))
                .overlay(Circle().strokeBorder(Tone.text.opacity(0.35), lineWidth: 1 + Wave.most))
                .frame(width: (m.icon + 3) * (1 + Wave.most), height: (m.icon + 3) * (1 + Wave.most))
                .modifier(Wavy(middle: y, cell: m.cell, on: state.s.wave))
                .animation(.easeOut(duration: 0.18), value: state.colour)
                .frame(width: m.cell, height: m.cell)
        case .board: glyph("doc", inHand(f), y)
        case .save: glyph("square.and.arrow.down", false, y)
        }
    }
    /// The tool in hand carries a stroke of its own ink along the edge.
    private func glyph(_ name: String, _ on: Bool, _ y: CGFloat, _ ink: Color = Tone.soft) -> some View {
        Image(systemName: name).font(.system(size: m.icon * (1 + Wave.most), weight: .regular))
            .foregroundStyle(on ? Tone.text : Tone.soft).fixedSize()
            .modifier(Wavy(middle: y, cell: m.cell, on: state.s.wave))
            .frame(width: m.cell, height: m.cell)
            .overlay(alignment: .leading) {
                Capsule().fill(ink).frame(width: 2.5, height: on ? m.cell * 0.34 : 0).padding(.leading, 4)
                    .animation(.easeOut(duration: 0.18), value: on)
            }
    }
}

// MARK: Controls

struct Bar: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var bend: Double = 1            // above 1 gives finer control at the low end
    var text: (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }

    private var place: Binding<Double> {
        Binding { pow(min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound))), 1 / bend) }
            set: { value = range.lowerBound + pow($0, bend) * (range.upperBound - range.lowerBound) }
    }
    var body: some View {
        VStack(spacing: 1) {
            HStack {
                Text(title).foregroundStyle(Tone.soft)
                Spacer()
                Text(text(value)).foregroundStyle(Tone.text).monospacedDigit()
            }.font(.mashi(11)).padding(.horizontal, 3)
            Slider(value: place, in: 0...1) { Text(title) }.labelsHidden().controlSize(.small)
                .accessibilityValue(text(value))
        }
    }
}

/// One of a few. Drawn here, as the system's own control keeps to the system's letters.
struct Choice<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var value: T
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.0) { i, o in
                let on = o.0 == value
                Button { value = o.0 } label: {
                    Text(o.1).font(.mashi(12)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(on ? Tone.text : Tone.soft)
                        .padding(.horizontal, 5).frame(maxWidth: .infinity).frame(height: 24).contentShape(Rectangle())
                }
                .buttonStyle(Plainly()).accessibilityAddTraits(on ? .isSelected : [])
                .background {
                    if on { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Tone.steel.opacity(0.75)) }
                    else if i > 0, options[i - 1].0 != value { Rectangle().fill(Tone.line).frame(width: 1, height: 12).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.07)))
        .opacity(enabled ? 1 : 0.4).animation(.easeOut(duration: 0.14), value: value)
    }
    private struct Plainly: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.opacity(c.isPressed ? 0.6 : 1) } }
}

struct Tick: View {
    let title: String
    @Binding var on: Bool
    var body: some View {
        Toggle(isOn: $on) { Text(title).font(.mashi(12)).foregroundStyle(Tone.text).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.mini).padding(.horizontal, 4).frame(minHeight: 24)
    }
}

// MARK: Flyouts

struct FlyoutView: View {
    let kind: Flyout
    @EnvironmentObject var state: AppState
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch kind {
            case .pens: PensSheet()
            case .shapes: ShapesSheet()
            case .erasers: ErasersSheet()
            case .colour: ColourSheet()
            case .board: BoardSheet()
            case .save: SaveSheet()
            }
        }
        .padding(10)
        .frame(width: kind == .save ? 190 : 236)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(18)
    }
}

private func points(_ v: Double) -> String { v < 10 ? String(format: "%.1f", v) : "\(Int(v.rounded()))" }
private func seconds(_ v: Double) -> String { String(format: "%.1f s", v) }

struct PensSheet: View {
    @EnvironmentObject var state: AppState
    private var kind: PenKind { state.s.lastPen }
    private func bind(_ k: WritableKeyPath<PenSettings, Double>) -> Binding<Double> {
        let kind = kind
        return Binding { state.pen(kind)[keyPath: k] } set: { state.s.pens[kind.rawValue, default: .standard(kind)][keyPath: k] = $0 }
    }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
            ForEach(PenKind.allCases, id: \.self) { k in
                Button { state.select(.pen(k)) } label: {
                    VStack(spacing: 1) {
                        StrokeSample(kind: k, settings: state.pen(k)).frame(width: 62, height: 30)
                        Text(k.title).font(.mashi(10)).foregroundStyle(kind == k ? Tone.text : Tone.soft)
                    }.padding(.vertical, 5).frame(maxWidth: .infinity)
                }.buttonStyle(PressStyle(on: kind == k)).named(k.title + (state.s.keys["pen." + k.rawValue].map { "  (\($0.label))" } ?? ""))
            }
        }
        VStack(spacing: 4) {
            Bar(title: "Thickness", value: bind(\.size), range: 1...150, bend: 2.2, text: points)
            Bar(title: "Opacity", value: bind(\.opacity), range: 0.05...1)
            Bar(title: "Pressure on thickness", value: bind(\.pressureSize))
            if kind == .fading {
                Bar(title: "Stays for", value: bind(\.fadeAfter), range: 0.2...8, text: seconds)
                Bar(title: "Fades over", value: bind(\.fadeTime), range: 0.1...3, text: seconds)
            } else {
                Bar(title: "Pressure on opacity", value: bind(\.pressureOpacity))
            }
            Bar(title: "Smoothing", value: bind(\.smoothing))
            switch kind {
            case .pen, .pencil, .brush: Bar(title: "Paper grain", value: bind(\.texture))
            case .highlighter: Bar(title: "Nib angle", value: bind(\.angle), range: 0...180) { "\(Int($0))°" }
            case .airbrush: Bar(title: "Flow", value: bind(\.flow), range: 0.03...1)
            case .fading: EmptyView()
            }
        }
        // Favourites. Nothing is here until the first one is kept.
        HStack(spacing: 4) {
            if state.s.saved.isEmpty { Text("Keep this pen to use it again").font(.mashi(11)).foregroundStyle(Tone.soft).padding(.leading, 3); Spacer() }
            else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 3), count: 5), alignment: .leading, spacing: 3) {
                    ForEach(state.s.saved) { p in
                        Button { Conductor.shared.perform(.saved(p.id)) } label: { ActionGlyph(action: .saved(p.id), size: 15).frame(width: 30, height: 30) }
                            .buttonStyle(PressStyle(on: state.s.lastPen == p.kind && state.pen(p.kind) == p.look, radius: 9))
                            .named(p.name + (state.s.keys["saved." + p.id].map { "  (\($0.label))" } ?? "")).accessibilityLabel(p.name)
                            .contextMenu { Button("Remove") { state.dropPen(p.id) } }
                    }
                }
                Spacer(minLength: 0)
            }
            Button { _ = state.keepPen() } label: { HStack(spacing: 4) { Image(systemName: "plus").font(.system(size: 10)); Text("Keep").font(.mashi(11)).fixedSize() }.foregroundStyle(Tone.text) }
                .plateButton().named("Keep this pen with its colour and size").disabled(state.s.saved.count >= SavedPen.most)
        }.frame(minHeight: 30)
    }
}

/// Drawn by the same engine as the real thing, with the pen's current settings.
struct StrokeSample: View {
    let kind: PenKind
    let settings: PenSettings
    var body: some View { Image(decorative: render(), scale: 2) }
    private func render() -> CGImage {
        let c = Texture.context(124, 60)
        c.scaleBy(x: 2, y: 2)
        var v = settings
        v.size = min(v.size, kind == .airbrush ? 20 : 13); v.smoothing = 0
        if v.color.luminance < 0.16 { v.color = RGB(0xCCCCCC) }
        let b = CanvasView.builder(kind, v)
        for i in 0...40 {
            let t = CGFloat(i) / 40
            b.add(CGPoint(x: 9 + t * 44, y: 15 + sin(t * 2 * .pi) * 6.5), 0.12 + 0.88 * pow(sin(t * .pi), 0.8))
        }
        _ = b.finish()
        Ink.draw(c, b.samples, b.style, clip: CGRect(x: 0, y: 0, width: 62, height: 30))
        return c.makeImage()!
    }
}

struct ShapesSheet: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
            ForEach(ShapeKind.allCases, id: \.self) { k in
                Button { state.select(.shape(k)) } label: {
                    Image(systemName: k.symbol).font(.system(size: 16, weight: .light))
                        .foregroundStyle(state.tool == .shape(k) ? Tone.text : Tone.soft)
                        .frame(maxWidth: .infinity).frame(height: 38)
                }.buttonStyle(PressStyle(on: state.tool == .shape(k))).named(k.title + (state.s.keys["shape." + k.rawValue].map { "  (\($0.label))" } ?? ""))
            }
        }
        HStack(spacing: 4) {
            more(.tool(.text), "Text", state.tool == .text); more(.tool(.laser), "Laser", state.tool == .laser); more(.ruler, "Ruler", state.rulerOn)
        }
        VStack(spacing: 4) {
            switch state.tool {
            case .text:
                Bar(title: "Size", value: $state.s.text.size, range: 8...150, bend: 1.8, text: points)
                Choice(options: TextFace.allCases.map { ($0, $0.title) }, value: $state.s.text.face)
                Tick(title: "Bold", on: $state.s.text.bold)
            case .laser:
                Bar(title: "Size", value: $state.s.laser.size, range: 3...60, bend: 1.6, text: points)
                Bar(title: "Trail stays for", value: $state.s.laser.stays, range: 0.1...4, text: seconds)
            default: shape
            }
        }
        if state.tool == .text { Text("Tap where the words go. Tap elsewhere when you are done.").font(.mashi(11)).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6) }
        if state.rulerOn { Text("Drag the ruler by its middle, turn it by its ends. Lines started beside it stay straight.").font(.mashi(11)).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6) }
    }
    private func more(_ a: Action, _ t: String, _ on: Bool) -> some View {
        Button { Conductor.shared.perform(a) } label: {
            VStack(spacing: 3) { Image(systemName: a.symbol).font(.system(size: 14, weight: .light)).frame(height: 18); Text(t).font(.mashi(10)) }
                .foregroundStyle(on ? Tone.text : Tone.soft).frame(maxWidth: .infinity).frame(height: 44)
        }.buttonStyle(PressStyle(on: on)).named(a.title + (state.s.keys[a.id].map { "  (\($0.label))" } ?? ""))
    }
    @ViewBuilder private var shape: some View {
            Bar(title: "Thickness", value: $state.s.shape.size, range: 1...40, bend: 1.8, text: points)
            Bar(title: "Opacity", value: $state.s.shape.opacity, range: 0.05...1)
            Choice(options: LineStyle.allCases.map { ($0, $0.title) }, value: $state.s.shape.line)
            Choice(options: FillStyle.allCases.map { ($0, $0 == .solid ? "Filled" : $0.title) }, value: $state.s.shape.fill)
                .disabled(state.s.lastShape.isOpen)
            Tick(title: "Keep even (or hold ⇧)", on: $state.s.shape.regular)
    }
}

struct ErasersSheet: View {
    @EnvironmentObject var state: AppState
    private var k: EraserKind { state.s.lastEraser }
    var body: some View {
        VStack(spacing: 2) {
            ForEach(EraserKind.allCases, id: \.self) { e in
                Button { state.select(.eraser(e)) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: e.symbol).font(.system(size: 14)).frame(width: 20)
                        Text(e.title).font(.mashi(12))
                        Spacer()
                        Text(state.s.keys["eraser." + e.rawValue]?.label ?? "").font(.mashi(10.5)).foregroundStyle(Tone.soft)
                    }.foregroundStyle(k == e ? Tone.text : Tone.soft).padding(.horizontal, 7).frame(height: 30)
                }.buttonStyle(PressStyle(on: k == e))
            }
        }
        Text(k.note).font(.mashi(11)).foregroundStyle(Tone.soft).padding(.horizontal, 7)
        VStack(spacing: 4) {
            Bar(title: "Size", value: $state.s.eraser.size, range: 4...150, bend: 1.6, text: points).disabled(k == .area).opacity(k == .area ? 0.35 : 1)
            Bar(title: "Pressure on size", value: $state.s.eraser.pressureSize).disabled(k == .area || k == .stroke).opacity(k == .area || k == .stroke ? 0.35 : 1)
            Bar(title: "Strength", value: $state.s.eraser.strength, range: 0.03...1).disabled(k != .soft).opacity(k == .soft ? 1 : 0.35)
        }
    }
}

struct ColourSheet: View {
    @EnvironmentObject var state: AppState
    @Local private var h = 0.0
    @Local private var sat = 0.0
    @Local private var v = 0.0
    @Local private var sampler: NSColorSampler?

    private func load() {
        let c = state.colour.hsv
        if c.s > 0.01, c.v > 0.01 { h = c.h }
        sat = c.s; v = c.v
    }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 6), spacing: 4) {
            ForEach(Array(state.s.palette.enumerated()), id: \.offset) { i, c in
                Button { state.setColour(c); load() } label: {
                    Circle().fill(Color(c)).overlay(Circle().strokeBorder(Tone.text.opacity(0.22), lineWidth: 1))
                        .frame(width: 22, height: 22).padding(5)
                        .overlay(Circle().strokeBorder(Tone.text, lineWidth: state.colour == c ? 1.5 : 0).padding(2))
                }
                .buttonStyle(PressStyle(radius: 16)).named(i < 6 ? "Colour \(i + 1)" + (state.s.keys["colour.\(i)"].map { "  (\($0.label))" } ?? "") : "")
                .contextMenu {
                    Button("Replace with current colour") { state.s.palette[i] = state.colour }
                    if state.s.palette.count > 6 { Button("Remove") { state.s.palette.remove(at: i) } }
                }
            }
        }
        GeometryReader { g in
            ZStack {
                Color(RGB(h: h, s: 1, v: 1))
                LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                Circle().strokeBorder(.white, lineWidth: 1.5).background(Circle().stroke(.black.opacity(0.5), lineWidth: 1)).frame(width: 12, height: 12)
                    .position(x: sat * g.size.width, y: (1 - v) * g.size.height)
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                sat = min(1, max(0, d.location.x / g.size.width)); v = 1 - min(1, max(0, d.location.y / g.size.height))
                state.setColour(RGB(h: h, s: sat, v: v))
            })
        }.frame(height: 108)
        GeometryReader { g in
            LinearGradient(colors: (0...6).map { Color(RGB(h: Double($0) / 6, s: 0.8, v: 0.9)) }, startPoint: .leading, endPoint: .trailing)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 4, height: 18).shadow(color: .black.opacity(0.4), radius: 1)
                        .offset(x: min(g.size.width - 4, max(0, h * g.size.width - 2)))
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                    h = min(0.9999, max(0, d.location.x / g.size.width))
                    if sat < 0.05 { sat = 0.8 }; if v < 0.05 { v = 0.8 }
                    state.setColour(RGB(h: h, s: sat, v: v))
                })
        }.frame(height: 16)
        HStack(spacing: 4) {
            small("From screen", "eyedropper") {
                let s = NSColorSampler(); sampler = s
                s.show { c in if let c, let r = RGB(c) { state.setColour(r); load() }; sampler = nil }
            }
            small("Keep", "plus") { state.s.palette.append(state.colour) }
                .disabled(state.s.palette.contains(state.colour) || state.s.palette.count >= 24)
        }
        .onAppear(perform: load)
    }
    private func small(_ t: String, _ icon: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 10)); Text(t).font(.mashi(11)).fixedSize() }
                .foregroundStyle(Tone.text).frame(maxWidth: .infinity)
        }.plateButton()
    }
}

struct BoardSheet: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        Tick(title: "Board", on: Binding { state.boardOn } set: { Conductor.shared.setBoard($0) })
        Tick(title: "Full screen", on: Binding { state.boardFull } set: { Conductor.shared.setBoard(true, full: $0) })
        Choice(options: BoardTone.allCases.map { ($0, $0.title) }, value: $state.s.boardTone)
        Choice(options: BoardPattern.allCases.map { ($0, $0.title) }, value: $state.s.boardPattern)
        VStack(spacing: 2) {
            row("camera.viewfinder", "Add a screenshot", .shot)
            if state.boardOn {
                row("doc.badge.plus", "New page", .pageNew)
                row("minus.square", state.pageCount > 1 ? "Delete page \(state.page + 1)" : "Clear this page", .pageDrop)
            }
        }
        Text("The board keeps its own drawing, separate from the one over your apps.")
            .font(.mashi(11)).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
    }
    private func row(_ icon: String, _ t: String, _ a: Action) -> some View {
        Button { Conductor.shared.perform(a) } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 13)).frame(width: 20)
                Text(t).font(.mashi(12))
                Spacer()
                Text(state.s.keys[a.id]?.label ?? "").font(.mashi(10.5)).foregroundStyle(Tone.soft)
            }.foregroundStyle(Tone.text).padding(.horizontal, 7).frame(height: 29)
        }.buttonStyle(PressStyle())
    }
}

struct SaveSheet: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        VStack(spacing: 2) {
            if state.boardOn {
                row("What you see, as an image") { Conductor.shared.save(withScreen: false) }
                row(state.pageCount > 1 ? "All \(state.pageCount) pages, as a PDF" : "The page, as a PDF") { Conductor.shared.savePDF() }
            }
            else {
                row("Drawing only") { Conductor.shared.save(withScreen: false) }.disabled(!state.hasInk)
                row("With the screen behind") { Conductor.shared.save(withScreen: true) }
            }
        }
        Text(state.boardOn ? "Saves to the Desktop." : "Saves a PNG to the Desktop.").font(.mashi(11)).foregroundStyle(Tone.soft).padding(.horizontal, 7)
    }
    private func row(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(t).font(.mashi(12)).foregroundStyle(Tone.text).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 7).frame(height: 28)
        }.buttonStyle(PressStyle())
    }
}

/// Sits beside whatever the lasso picked up.
struct SelectionBar: View {
    @EnvironmentObject var state: AppState
    private var canvas: CanvasView? { Conductor.shared.active?.canvas }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 1) {
                Text(state.selectedColour == nil ? (state.selected == 1 ? "Picture" : "\(state.selected) items") : state.selected == 1 ? (canvas?.picked.first.map { if case .text = $0.kind { return true }; return false } == true ? "Text" : "1 stroke") : "\(state.selected) strokes").font(.mashi(11)).monospacedDigit()
                    .foregroundStyle(Tone.soft).fixedSize().padding(.horizontal, 7)
                Button { state.barPalette.toggle() } label: {
                    Circle().fill(Color(state.selectedColour ?? RGB(0x888888))).overlay(Circle().strokeBorder(Tone.text.opacity(0.35), lineWidth: 1))
                        .frame(width: 15, height: 15).frame(width: 31, height: 30)
                }.buttonStyle(PressStyle(on: state.barPalette)).named("Change colour").disabled(state.selectedColour == nil)
                icon("plusminus", "Tap strokes to add or remove", on: state.refining) { state.refining.toggle() }
                icon("plus.square.on.square", "Duplicate" + key(.duplicate)) { canvas?.duplicateSelection() }
                icon("doc.on.doc", "Copy as a picture" + key(.copy)) { Conductor.shared.perform(.copy) }
                icon("arrow.left.and.right.righttriangle.left.righttriangle.right", "Flip") { canvas?.flipSelection() }
                icon("square.2.layers.3d.top.filled", "Bring to front") { canvas?.restack(front: true) }
                icon("square.2.layers.3d.bottom.filled", "Send to back") { canvas?.restack(front: false) }
                icon("trash", "Delete" + key(.discard)) { canvas?.deleteSelection() }
            }
            if state.barPalette {
                HStack(spacing: 0) {
                    ForEach(Array(state.s.palette.prefix(12).enumerated()), id: \.offset) { _, c in
                        Button { state.setColour(c); canvas?.page.endStep() } label: {
                            Circle().fill(Color(c)).overlay(Circle().strokeBorder(Tone.text.opacity(0.22), lineWidth: 1)).frame(width: 16, height: 16)
                                .frame(maxWidth: .infinity).frame(height: 26)
                                .overlay(Circle().strokeBorder(Tone.text, lineWidth: state.selectedColour == c ? 1.5 : 0).frame(width: 22, height: 22))
                        }.buttonStyle(PressStyle(radius: 13))
                    }
                }
            }
            if state.refining {
                Text("Tap a stroke to add or remove it").font(.mashi(11)).foregroundStyle(Tone.soft).padding(.horizontal, 7).padding(.bottom, 3)
            }
        }
        .padding(5).fixedSize().sheet(20)
    }
    private func key(_ a: Action) -> String { state.s.keys[a.id].map { "  (\($0.label))" } ?? "" }
    private func icon(_ s: String, _ help: String, on: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: s).font(.system(size: 13)).foregroundStyle(on ? Tone.text : Tone.text.opacity(0.8)).frame(width: 31, height: 30) }
            .buttonStyle(PressStyle(on: on)).named(help).accessibilityLabel(help)
    }
}

struct NoteView: View {
    let text: String
    var body: some View {
        Text(text).font(.mashi(12)).foregroundStyle(Tone.text).padding(.horizontal, 12).frame(height: 32).fixedSize().sheet(16)
    }
}
