import AppKit
import SwiftUI

// The first minutes with Mashi: a welcome, three things to try on your own screen, and a few words by the strip.

final class Tour: ObservableObject {
    static let shared = Tour()
    enum Step: Int { case write = 1, circle, hide, back, done }
    @Published private(set) var step: Step?

    func begin() { step = .write }
    func end() { step = nil }
    /// Ink was put down. Snapped ink began as a rough shape and was held still.
    func drew(snapped: Bool) {
        if step == .write { step = .circle } else if step == .circle, snapped { step = .hide }
    }
    func turned(_ on: Bool) {
        if step == .hide, !on { step = .back } else if step == .back, on { step = .done }
    }
}

struct TourView: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var tour = Tour.shared
    let close: () -> Void
    private var key: String { state.s.keys[Action.toggle.id]?.label ?? "the menu bar icon" }
    private var words: (String, String) {
        switch tour.step {
        case .write, nil: ("Write something, anywhere", state.s.mouseDraws ? "Hold the mouse button and move, or use a tablet's pen." : "Use your tablet's pen.")
        case .circle: ("Now draw a rough circle", "Hold still before you let go, and it turns into a clean one.")
        case .hide: ("Press \(key)", "Mashi and your drawing step out of the way.")
        case .back: ("Press \(key) again", "Everything comes back just as you left it.")
        case .done: ("That's all you need", "To click on something, press the arrow on the strip. Pick any tool to draw again.")
        }
    }
    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 5) {
                ForEach(1..<4) { i in
                    let at = min(3, tour.step?.rawValue ?? 1), past = i < at || tour.step == .done
                    Circle().fill(past ? Tone.steel : i == at ? Tone.sky : Tone.line).frame(width: 7, height: 7)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(words.0).font(.mashi(15)).foregroundStyle(Tone.text)
                Text(words.1).font(.mashi(12)).foregroundStyle(Tone.soft)
            }
            Spacer(minLength: 0)
            Button(action: close) { Text(tour.step == .done ? "Done" : "Skip").foregroundStyle(Tone.text) }.plateButton()
        }
        .padding(.horizontal, 20).frame(width: 560, height: 70).sheet(24).native()
    }
}

struct WelcomeView: View {
    @EnvironmentObject var state: AppState
    /// Whoever already has Mashi set up is only asked about the tutorial.
    let choose: Bool
    let done: (_ tour: Bool) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome to Mashi").font(.mashi(20)).foregroundStyle(Tone.text)
                Text(choose ? "What will you use it for most? You can change this later in Settings." : "There is a short tutorial now. It takes half a minute.").font(.mashi(12.5)).foregroundStyle(Tone.soft)
            }
            if choose { SetupPicker() }
            HStack {
                Spacer()
                Button { done(false) } label: { Text("Not now").foregroundStyle(Tone.soft) }.plateButton()
                Button { done(true) } label: { Text("Show me how").foregroundStyle(Tone.text) }.plateButton()
            }
        }
        .padding(22).frame(width: 470).sheet(24).native()
    }
}

/// Study, teaching or drawing. Each puts its own few tools on the simple strip.
struct SetupPicker: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        HStack(spacing: 10) {
            ForEach(Setup.allCases, id: \.self) { u in
                let on = state.s.setup == u && state.s.simple
                Button { var n = state.s; u.apply(to: &n); state.s = n; state.moreOpen = false } label: {
                    VStack(spacing: 6) {
                        Image(systemName: u.symbol).font(.system(size: 18)).frame(height: 22)
                        Text(u.title).font(.mashi(13)).foregroundStyle(Tone.text)
                        Text(u.note).font(.mashi(10.5)).foregroundStyle(Tone.soft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(on ? Tone.text : Tone.soft).padding(8).frame(maxWidth: .infinity).frame(height: 100)
                }.buttonStyle(PressStyle(on: on, radius: 14)).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// A few quiet words by the strip.
struct OnNote: View {
    let text: String
    var body: some View {
        Text(text).font(.mashi(10.5)).foregroundStyle(Tone.soft).padding(.horizontal, 10).frame(height: 22).fixedSize().sheet(11)
    }
}

extension Conductor {
    private var area: NSRect { (NSScreen.screens.first { $0.area.contains(Stage.pointer) } ?? NSScreen.main ?? NSScreen.screens[0]).free }
    private func helper(_ v: NSView, size: NSSize, top: Bool) {
        help?.orderOut(nil)
        let a = area
        let f = NSRect(x: (a.midX - size.width / 2).rounded(), y: (top ? a.maxY - size.height - 20 : a.midY - size.height / 2).rounded(), width: size.width, height: size.height)
        let p = QuietPanel(frame: f.offsetBy(dx: 0, dy: 10), level: .flyout)
        p.contentView = v; p.hasShadow = true; p.alphaValue = 0
        help = p; p.orderFrontRegardless(); p.glide(to: f, alpha: 1, 0.25)
    }
    func closeHelp() {
        Tour.shared.end()
        guard let p = help else { return }
        help = nil; p.glide(to: p.frame, alpha: 0, 0.18) { p.orderOut(nil) }
    }
    func welcome(choose: Bool) {
        settingsWindow?.close(); state.flyout = nil
        let h = FirstClickHost(rootView: WelcomeView(choose: choose) { [weak self] tour in
            self?.state.s.welcomed = true
            if tour { self?.startTour() } else { self?.closeHelp() }
        }.environmentObject(state))
        helper(h, size: h.fittingSize, top: false)
    }
    func startTour() {
        state.s.welcomed = true
        settingsWindow?.close(); state.flyout = nil
        setDrawing(true); state.pointing = false; state.select(.pen(.pen))
        Tour.shared.begin()
        let h = FirstClickHost(rootView: TourView { [weak self] in self?.closeHelp() }.environmentObject(state))
        helper(h, size: h.fittingSize, top: true)
    }

    /// The mouse goes back to your apps, and your drawing stays in sight. Any tool brings drawing back.
    func setPointing(_ on: Bool) {
        guard state.drawing, on != state.pointing else { return }
        if on, state.boardFull { say("The board covers your apps. Close it or make it small first.", for: 4); return }
        if on { state.flyout = nil; sheets.forEach { $0.canvas.finishNote(); $0.canvas.deselect() } }
        state.pointing = on
    }
    func setMore(_ on: Bool) {
        state.flyout = nil
        state.moreOpen = on
        // What is no longer on the strip is not left in your hand.
        if state.compact, !state.pointing, !state.live(.tool(state.tool)) { state.select(.pen(.pen)) }
    }

    /// `tip` takes the place of the usual words for a moment.
    func placeNote(tip: String? = nil) {
        if let tip { self.tip = tip; tipEnds?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.tip = nil; self?.placeNote() }
            tipEnds = w; DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
        }
        func key(_ a: Action) -> String { state.s.keys[a.id]?.label ?? "" }
        let usual = !state.s.onNote ? nil : state.pointing ? "Pointer   \(key(.point)) to draw" : "Drawing is on   \(key(.toggle)) stops"
        let crowded = state.flyout != nil && (state.s.position == .top || state.s.position == .bottom && state.compact)        // a panel would lie over it
        guard state.drawing, !crowded, let t = self.tip ?? usual else { noteBar?.orderOut(nil); noteBar = nil; return }
        let h = FirstClickHost(rootView: OnNote(text: t).environmentObject(state)), z = h.fittingSize, s = stripFrame()
        let f = NSRect(x: s.minX, y: state.s.position == .top ? s.minY - z.height - 8 : s.maxY + 8, width: z.width, height: z.height)
        let isNew = noteBar == nil, p = noteBar ?? QuietPanel(frame: f, level: .strip)
        p.contentView = h; p.ignoresMouseEvents = true; p.hasShadow = true; noteBar = p
        p.setFrame(f, display: true); p.invalidateShadow()
        if isNew { p.alphaValue = 0; p.orderFrontRegardless(); p.glide(to: f, alpha: 1, 0.25) }
    }
}
