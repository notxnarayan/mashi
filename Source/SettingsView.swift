import ServiceManagement
import SwiftUI

/// One sheet of the same surface as the strip: its icons and the ink mark down the side, a page beside them.
struct SettingsView: View {
    enum Tab: String, CaseIterable {
        case shortcuts = "Shortcuts", keys = "All keys", rings = "Circle menus", pressure = "Pen", extras = "Extras", general = "General"
        var symbol: String {
            switch self { case .shortcuts: "command"; case .keys: "keyboard"; case .rings: "circle.grid.cross"; case .pressure: "pencil.tip"; case .extras: "sparkles"; case .general: "slider.horizontal.3" }
        }
    }
    static let side: CGFloat = 156, size = NSSize(width: 720 + side, height: 640)
    @EnvironmentObject var state: AppState
    @Local var tab = Tab.shortcuts
    @Local private var monitor: Any?
    @Local var find = ""
    struct Hit { let name: String, tab: Tab; var deep = false; var words = "" }
    static let places: [Hit] = [
        Hit(name: "Simple or full strip", tab: .general, words: "tools more"), Hit(name: "Tutorial", tab: .general, words: "help learn"), Hit(name: "Starting setups", tab: .general, words: "study teaching drawing"),
        Hit(name: "Hub position", tab: .general), Hit(name: "Hub size", tab: .general, words: "large small"), Hit(name: "Mouse and trackpad draw", tab: .general), Hit(name: "Open at login", tab: .general, words: "start"),
        Hit(name: "Looks and glass", tab: .general, deep: true, words: "opacity liquid clear thick plain"), Hit(name: "Icons grow", tab: .general, deep: true, words: "dock wave"),
        Hit(name: "Drawing is on note", tab: .general, deep: true, words: "label"), Hit(name: "Shortcut tips", tab: .general, deep: true, words: "hint"), Hit(name: "Free the keyboard", tab: .general, deep: true, words: "typing"),
        Hit(name: "Pen pressure", tab: .pressure, words: "curve firm"), Hit(name: "Pen buttons", tab: .pressure, words: "tablet"), Hit(name: "Tilt", tab: .pressure), Hit(name: "Circle menus", tab: .rings, words: "ring"),
        Hit(name: "Clean shapes", tab: .extras, words: "snap circle line hold"), Hit(name: "Borrow a tool", tab: .extras, words: "hold key"), Hit(name: "Lighter autosave", tab: .extras),
        Hit(name: "Drawing for each app", tab: .extras, words: "separate"), Hit(name: "Saved pens", tab: .extras, words: "favourite")]
    static func found(_ q: String) -> [Hit] {
        let q = q.trimmingCharacters(in: .whitespaces)
        let all = places + Action.all.filter { if case .colour = $0 { false } else { true } }.map { Hit(name: $0.title + " shortcut", tab: .shortcuts) }
        // From the start of a word, so that "pen" does not bring "open".
        return Array(all.filter { (" " + $0.name + " " + $0.words).localizedCaseInsensitiveContains(" " + q) }.prefix(9))
    }
    private var found: [Hit] { Self.found(find) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Button { Conductor.shared.settingsWindow?.close() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(Tone.soft).frame(width: 34, height: 34)
                }.buttonStyle(PressStyle(radius: 17)).named("Close  (⌘W)", .right).accessibilityLabel("Close settings")
                Rectangle().fill(Tone.line).frame(height: 1).padding(.horizontal, 8).frame(height: 13)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Tone.soft)
                    TextField("Search", text: $find).textFieldStyle(.plain).font(.mashi(12)).foregroundStyle(Tone.text)
                }.padding(.horizontal, 10).frame(height: 28).background(Capsule().fill(Tone.faint)).padding(.bottom, 6)
                if find.isEmpty { ForEach(Tab.allCases, id: \.self) { row($0) } } else {
                    let f = found
                    if f.isEmpty { Text("Nothing found").font(.mashi(11.5)).foregroundStyle(Tone.soft).padding(.leading, 12).padding(.top, 6) }
                    ForEach(f, id: \.name) { h in
                        Button { tab = h.tab; if h.deep { state.advanced = true }; state.recording = nil } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(h.name).font(.mashi(12)).foregroundStyle(Tone.text).lineLimit(1)
                                Text(h.tab.rawValue).font(.mashi(10)).foregroundStyle(Tone.soft)
                            }.padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 38)
                        }.buttonStyle(PressStyle(radius: 12))
                    }
                }
                Spacer()
                Signature().padding(.leading, 12).padding(.bottom, 6)
            }
            .padding(8).frame(width: Self.side).frame(maxHeight: .infinity)
            .contentShape(Rectangle()).gesture(WindowDragGesture())
            Rectangle().fill(Tone.line).frame(width: 1).padding(.vertical, 14)
            VStack(spacing: 0) {
                switch tab {
                case .shortcuts: ShortcutsTab()
                case .keys: KeysTab()
                case .rings: RingsTab()
                case .pressure: PressureTab()
                case .extras: ExtrasTab()
                case .general: GeneralTab()
                }
            }
            .frame(width: Self.size.width - Self.side - 1, height: Self.size.height, alignment: .top)
            .overlay(alignment: .bottom) {
                if tab == .rings || tab == .extras, let t = state.keyNote ?? (state.recording != nil ? "Press the new key. Esc cancels, Delete removes the shortcut." : nil) {
                    Text(t).font(.mashi(11.5)).foregroundStyle(Tone.text).padding(.horizontal, 12).frame(height: 28)
                        .background(Capsule().fill(Tone.steel)).padding(.bottom, 12)
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .modifier(Plate(shape: RoundedRectangle(cornerRadius: 24, style: .continuous), settings: true))
        .onAppear { monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in ShortcutsTab.record(e, state) ? nil : e } }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil; state.recording = nil }
    }
    /// The same button as on the strip, with its name written out.
    private func row(_ t: Tab) -> some View {
        Button { tab = t; state.recording = nil } label: {
            HStack(spacing: 9) {
                Image(systemName: t.symbol).font(.system(size: 14)).frame(width: 20)
                Text(t.rawValue).font(.mashi(12.5)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(tab == t ? Tone.text : Tone.soft).padding(.leading, 12).frame(height: 34)
            .overlay(alignment: .leading) {
                Capsule().fill(Tone.soft).frame(width: 2.5, height: tab == t ? 12 : 0).padding(.leading, 4).animation(.easeOut(duration: 0.18), value: tab)
            }
        }.buttonStyle(PressStyle(on: tab == t, radius: 17)).accessibilityAddTraits(tab == t ? .isSelected : [])
    }
}

// MARK: Shortcuts

struct ShortcutsTab: View {
    @EnvironmentObject var state: AppState
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 8)

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Drawing on / off").font(.mashi(13)).foregroundStyle(Tone.text)
                            Text("Works in every app. The keys below work once drawing is on.").font(.mashi(11.5)).foregroundStyle(Tone.soft)
                        }
                        Spacer()
                        KeyButton(action: .toggle).frame(width: 120)
                    }
                    ForEach(Action.groups, id: \.0) { g in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(g.0).font(.mashi(12)).foregroundStyle(Tone.soft)
                            LazyVGrid(columns: columns, spacing: 10) { ForEach(g.1, id: \.self) { tile($0) } }
                        }
                    }
                }.padding(22)
            }
            Rectangle().fill(Tone.line).frame(height: 1)
            HStack {
                Text(state.keyNote ?? (state.recording != nil ? "Press the new key. Esc cancels, Delete removes the shortcut." : "Click a key button, then press the key you want."))
                    .font(.mashi(11.5)).foregroundStyle(state.keyNote != nil ? Tone.text : Tone.soft)
                Spacer()
                Button { state.recording = nil; state.keyNote = nil; state.restoreKeys() } label: {
                    Text("Restore defaults").foregroundStyle(Tone.text)
                }.plateButton()
            }.padding(.horizontal, 22).frame(height: 44)
        }
    }

    private func tile(_ a: Action) -> some View {
        VStack(spacing: 5) {
            ActionGlyph(action: a).frame(height: 22)
            Text(a.title).font(.mashi(11)).foregroundStyle(Tone.soft).lineLimit(1)
            KeyButton(action: a)
        }
    }

    /// Returns true when the key press was used as a shortcut.
    static func record(_ e: NSEvent, _ state: AppState) -> Bool {
        guard let a = state.recording else { return false }
        let k = KeyCombo(event: e)
        if k.code == 53, k.mods == 0 { state.recording = nil; return true }
        if k.code == 51 || k.code == 117, k.mods == 0 {
            if a == .toggle { state.keyNote = "Drawing on / off always needs a shortcut." } else { state.bind(a, to: nil) }
            state.recording = nil
            return true
        }
        if a == .toggle, !k.safeEverywhere {
            state.keyNote = "Add ⌃, ⌥ or ⌘ to this one. It works in every app, so a plain key would stop you typing it."
            return true
        }
        state.bind(a, to: k)
        state.recording = nil
        return true
    }
}

struct KeyButton: View {
    let action: Action
    @EnvironmentObject var state: AppState
    var body: some View {
        let live = state.recording == action, k = state.s.keys[action.id]
        Button { state.keyNote = nil; state.recording = live ? nil : action } label: {
            Text(live ? "Press key" : k?.label ?? "Set").font(.mashi(12)).foregroundStyle(live || k != nil ? Tone.text : Tone.soft)
                .frame(maxWidth: .infinity).frame(height: 27)
                .background(Capsule().fill(live ? Tone.lift : Tone.faint))
                .overlay(Capsule().strokeBorder(live ? Tone.text.opacity(0.7) : Tone.line, lineWidth: 1))
                .animation(.easeOut(duration: 0.14), value: live)
        }.buttonStyle(PressStyle(radius: 14)).accessibilityLabel("\(action.title) shortcut, \(k?.label ?? "none")")
    }
}

// MARK: All keys

/// Every shortcut that is set, at a glance. Changing them happens where they belong.
struct KeysTab: View {
    @EnvironmentObject var state: AppState
    private typealias Line = (action: Action, key: String)

    private var groups: [(String, [Line])] {
        func lines(_ l: [Action]) -> [Line] { l.compactMap { a in state.s.keys[a.id].map { (a, $0.label) } } }
        var g: [(String, [Line])] = [("Everywhere", lines([.toggle]))]
        for (name, list) in Action.groups {
            g.append((name, lines(list.filter { !$0.needsSelection && !$0.needsBoard })))
        }
        g.append(("Saved pens", lines(state.s.saved.map { .saved($0.id) })))
        g.append(("Circle menus", lines(state.s.rings.map { .ring($0.id) })))
        let all = Action.groups.flatMap(\.1)
        g.append(("While something is selected", lines(all.filter(\.needsSelection))))
        g.append(("While the board is open", lines(all.filter(\.needsBoard))))
        return g.filter { !$0.1.isEmpty }
    }
    var body: some View {
        let g = groups, total = g.reduce(0) { $0 + $1.1.count }
        // Three columns, each group going to whichever is shortest.
        let columns = g.reduce(into: [[Int]](repeating: [], count: 3)) { c, _ in
            let n = c.flatMap { $0 }.count
            func tall(_ i: Int) -> Int { c[i].reduce(0) { $0 + g[$1].1.count + 2 } }
            c[(0..<3).min { tall($0) < tall($1) }!].append(n)
        }
        VStack(spacing: 0) {
            ScrollView {
                HStack(alignment: .top, spacing: 26) {
                    ForEach(0..<3, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 15) { ForEach(columns[i], id: \.self) { group(g[$0]) } }.frame(maxWidth: .infinity, alignment: .top)
                    }
                }.padding(.horizontal, 22).padding(.vertical, 16)
            }
            Rectangle().fill(Tone.line).frame(height: 1)
            HStack {
                Text("\(total) shortcuts are set. Except the first, they work once drawing is on.").font(.mashi(11.5)).foregroundStyle(Tone.soft)
                Spacer()
            }.padding(.horizontal, 22).frame(height: 44)
        }
    }
    private func group(_ g: (String, [Line])) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(g.0).font(.mashi(12)).foregroundStyle(Tone.soft).padding(.bottom, 1)
            ForEach(g.1, id: \.action) { l in
                HStack(spacing: 8) {
                    ActionGlyph(action: l.action, size: 12).frame(width: 20, height: 18)
                    Text(l.action.title).font(.mashi(12)).foregroundStyle(Tone.text).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(l.key).font(.mashi(11.5, .medium)).monospacedDigit().foregroundStyle(Tone.text).fixedSize()
                        .padding(.horizontal, 7).frame(minWidth: 24, minHeight: 19).background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Tone.lift))
                }.accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: Pressure

struct PressureTab: View {
    @EnvironmentObject var state: AppState
    @Local private var now = 0.0
    @Local private var wipe = 0
    @Local private var step = 0                 // of setting the curve by feel: lightly, normally, hard
    @Local private var felt: [[Double]] = [[], [], []]
    @Local private var note: String?
    private static let steps = ["Draw a few strokes as lightly as you ever would.", "Now write or draw the way you usually do.", "Now press as hard as you are comfortable with."]

    private var about: String {
        guard let t = state.tablet else { return "Bring your pen to the tablet and it will appear here. Each tablet keeps its own settings." }
        let can = ["pressure", "tilt", "rotation", "eraser"].filter { state.tabletCan.contains($0) }.map { $0 == "eraser" ? "eraser end" : $0 }
        return t + (can.isEmpty ? "" : "  ·  " + can.joined(separator: ", "))
    }
    private func next() {
        note = nil
        if step < 3 { step += 1; wipe += 1; return }
        if let c = PressureCurve.fitted(light: felt[0], normal: felt[1], hard: felt[2]) { state.s.curve = c; note = "Done. Try it below." }
        else { note = "Too little difference between light and hard to go by. Try again." }
        step = 0; wipe += 1
    }
    private func button(_ t: String, _ b: Binding<PenButton>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(t).font(.mashi(11)).foregroundStyle(Tone.soft).padding(.leading, 3)
            Choice(options: PenButton.allCases.map { ($0, $0.title) }, value: b)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(about).font(.mashi(12.5)).foregroundStyle(Tone.text)
            HStack(alignment: .top, spacing: 18) {
                CurveView(curve: state.s.curve, now: now).frame(width: 190, height: 190)
                VStack(alignment: .leading, spacing: 6) {
                    Bar(title: "Feel", value: $state.s.curve.firmness, range: -1...1) { abs($0) < 0.05 ? "Even" : $0 < 0 ? "Lighter touch" : "Firmer touch" }
                    Bar(title: "Ignore pressure below", value: $state.s.curve.low, range: 0...0.4)
                    Bar(title: "Full ink at", value: $state.s.curve.high, range: 0.45...1)
                    Text("This applies to every tool. How strongly each pen reacts is set in that pen's own panel on the hub.")
                        .font(.mashi(11.5)).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                    Spacer(minLength: 0)
                    HStack {
                        Button { step = 1; felt = [[], [], []]; note = nil; wipe += 1 } label: { Text("Set by feel").foregroundStyle(Tone.text) }.plateButton().disabled(step > 0)
                        Button { state.s.curve = PressureCurve(); note = nil } label: { Text("Reset curve").foregroundStyle(Tone.text) }.plateButton()
                    }
                }.frame(height: 190)
            }
            HStack(spacing: 18) {
                button("Side button, set to right click in the tablet's own settings", $state.s.penButton)
                button("Second button, set to middle click", $state.s.otherButton)
            }
            HStack(spacing: 18) {
                if state.tabletCan.contains("tilt") { Tick(title: "Lean the pen to shade", on: $state.s.tilt) }
                Tick(title: "Without pressure, quick strokes are thinner", on: $state.s.speedWidth)
            }
            HStack {
                Text(step > 0 ? "\(step) of 3.  " + Self.steps[step - 1] : note ?? "Try the tool in your hand here").font(.mashi(12)).foregroundStyle(step > 0 || note != nil ? Tone.text : Tone.soft)
                Spacer()
                if step > 0 {
                    Button { step = 0; wipe += 1 } label: { Text("Cancel").foregroundStyle(Tone.text) }.plateButton()
                    Button(action: next) { Text(step == 3 ? "Finish" : "Next").foregroundStyle(Tone.text) }.plateButton().disabled(felt[step - 1].count < 6)
                }
                Button { wipe += 1 } label: { Text("Wipe").foregroundStyle(Tone.text) }.plateButton()
            }
            TryPad(wipe: wipe, pressure: $now)
                .background(Tone.faint).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Tone.line, lineWidth: 1))
                .onChange(of: now) { _, p in if step > 0, p > 0 { felt[step - 1].append(p) } }
        }.padding(22)
    }
}

// MARK: Extras

struct ExtrasTab: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Tick(title: "Hold a tool key to borrow it", on: $state.s.holdKeys)
            note("Hold \(key(.tool(.eraser(.precise)), "the eraser key")) to erase and let go to be back on your pen. A quick tap still switches.")
            Tick(title: "Draw and hold for clean shapes", on: $state.s.snapShapes)
            note("Rest the pen at the end of a rough circle, box, triangle, line or arrow, and it straightens.")
            Tick(title: "Lighter autosave", on: $state.s.lightSave)
            note("Writes only the page you changed. If Mashi ever stops without quitting, the drawing is safe but its latest undo steps are not.")
            Tick(title: "A separate drawing for each app", on: $state.s.perApp)
            note("What you draw over one app shows only while that app is in front. Your shared drawing is kept, and comes back when this is off.")
            Rectangle().fill(Tone.line).frame(height: 1)
            HStack {
                Text("Saved pens").font(.mashi(12.5)).foregroundStyle(Tone.text).padding(.leading, 6)
                Spacer()
                Button { _ = state.keepPen() } label: { Label("Keep the pen in use", systemImage: "plus").foregroundStyle(Tone.text) }.plateButton().disabled(state.s.saved.count >= SavedPen.most)
            }
            if state.s.saved.isEmpty { Text("A saved pen remembers its colour, size and feel. Give it a key, or put it in a circle menu.").font(.mashi(11.5)).foregroundStyle(Tone.soft).padding(.leading, 6).padding(.top, -8); Spacer() }
            else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(state.s.saved) { p in
                            HStack(spacing: 12) {
                                StrokeSample(kind: p.kind, settings: p.look).frame(width: 62, height: 30)
                                TextField("Name", text: Binding { p.name } set: { n in if let i = state.s.saved.firstIndex(where: { $0.id == p.id }) { state.s.saved[i].name = n } })
                                    .textFieldStyle(.plain).font(.mashi(12.5)).foregroundStyle(Tone.text)
                                    .padding(.horizontal, 10).frame(height: 27).background(Capsule().fill(Tone.faint))
                                KeyButton(action: .saved(p.id)).frame(width: 90)
                                Button { state.recording = nil; state.dropPen(p.id) } label: { Image(systemName: "trash").foregroundStyle(Tone.text) }.plateButton().named("Remove this pen")
                            }.frame(height: 34)
                        }
                    }.padding(.bottom, 14)
                }.padding(.top, -6)
            }
        }.padding([.top, .horizontal], 22)
    }
    private func key(_ a: Action, _ other: String) -> String { state.s.keys[a.id]?.label ?? other }
    private func note(_ t: String) -> some View {
        Text(t).font(.mashi(11.5)).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true).padding(.leading, 6).padding(.top, -14)
    }
}

struct CurveView: View {
    let curve: PressureCurve
    let now: Double
    var body: some View {
        Canvas { c, s in
            var grid = Path()
            for i in 1..<4 {
                let t = CGFloat(i) / 4
                grid.move(to: CGPoint(x: t * s.width, y: 0)); grid.addLine(to: CGPoint(x: t * s.width, y: s.height))
                grid.move(to: CGPoint(x: 0, y: t * s.height)); grid.addLine(to: CGPoint(x: s.width, y: t * s.height))
            }
            c.stroke(grid, with: .color(Tone.line), lineWidth: 1)
            var p = Path()
            for i in 0...90 {
                let x = Double(i) / 90, q = CGPoint(x: x * s.width, y: (1 - curve.map(x)) * s.height)
                i == 0 ? p.move(to: q) : p.addLine(to: q)
            }
            c.stroke(p, with: .color(Tone.text), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            if now > 0 {
                let q = CGPoint(x: now * s.width, y: (1 - curve.map(now)) * s.height)
                c.fill(Path(ellipseIn: CGRect(x: q.x - 5, y: q.y - 5, width: 10, height: 10)), with: .color(Tone.text))
            }
        }
        .padding(1).background(Tone.faint)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Tone.line, lineWidth: 1))
        .overlay(alignment: .bottomTrailing) { Text("Pen pressure").font(.mashi(10)).foregroundStyle(Tone.soft).padding(7) }
        .overlay(alignment: .topLeading) { Text("Ink").font(.mashi(10)).foregroundStyle(Tone.soft).padding(7) }
    }
}

struct TryPad: NSViewRepresentable {
    let wipe: Int
    @Binding var pressure: Double
    final class Memory { var wipe = 0 }
    func makeCoordinator() -> Memory { Memory() }
    func makeNSView(context: Context) -> CanvasView {
        let v = CanvasView(frame: .zero)
        v.onPressure = { p in DispatchQueue.main.async { pressure = p } }
        return v
    }
    func updateNSView(_ v: CanvasView, context: Context) {
        if context.coordinator.wipe != wipe { context.coordinator.wipe = wipe; v.clearAll() }
    }
}

// MARK: General

struct GeneralTab: View {
    @EnvironmentObject var state: AppState
    @Local private var login = SMAppService.mainApp.status == .enabled
    @Local private var loginNote: String?
    var body: some View {
        ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                Text("New to Mashi?").font(.mashi(12.5)).foregroundStyle(Tone.text).padding(.leading, 6)
                Spacer()
                Button { Conductor.shared.welcome(choose: true) } label: { Text("Starting setups").foregroundStyle(Tone.text) }.plateButton()
                Button { Conductor.shared.startTour() } label: { Text("Show the tutorial").foregroundStyle(Tone.text) }.plateButton()
            }.padding(.trailing, 4)
            Rectangle().fill(Tone.line).frame(height: 1)
            row("Tools on the strip") { Choice(options: [(true, "Simple"), (false, "Full")], value: Binding { state.s.simple } set: { state.s.simple = $0; Conductor.shared.setMore(false) }) }
            note("Simple shows a few tools. The three dots bring the rest, and their shortcuts.")
            if state.s.simple { row("Chosen for") { Choice(options: Setup.allCases.map { ($0, $0.title) }, value: $state.s.setup) } }
            row("Hub position") { Choice(options: StripPosition.allCases.map { ($0, $0.title) }, value: $state.s.position) }
            row("Hub size") { Choice(options: [(false, "Small"), (true, "Large")], value: $state.s.largeStrip) }
            Tick(title: "Let the mouse and trackpad draw too", on: Binding { state.s.mouseDraws } set: { state.s.mouseDraws = $0; state.s.mouseChosen = true })
            note("Off: a tablet's pen draws and the mouse keeps clicking your apps.")
            Tick(title: "Open Mashi when I log in", on: Binding { login } set: { on in
                do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister(); loginNote = nil }
                catch { loginNote = "macOS refused: \(error.localizedDescription)" }
                login = SMAppService.mainApp.status == .enabled
            })
            if let loginNote { note(loginNote) }
            Rectangle().fill(Tone.line).frame(height: 1)
            Button { state.advanced.toggle() } label: {
                HStack { Text("Advanced").font(.mashi(12.5)); Spacer(); Image(systemName: "chevron.down").font(.system(size: 11)).rotationEffect(.degrees(state.advanced ? 180 : 0)) }
                    .foregroundStyle(Tone.text).padding(.horizontal, 6).frame(height: 24).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if state.advanced {
                look("Hub look", $state.s.hubLook)
                look("Settings look", $state.s.settingsLook)
                HStack {
                    Text("The hub's look also goes to its panels, the circle menus and the small board.").font(.mashi(11.5)).foregroundStyle(Tone.soft).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { state.s.settingsLook = state.s.hubLook } label: { Text("Make both look the same").foregroundStyle(Tone.text) }
                        .plateButton().disabled(state.s.settingsLook == state.s.hubLook).named("Gives Settings the hub's look")
                }.padding(.leading, 6).padding(.trailing, 4)
                Tick(title: "Icons grow under the pointer, like the Dock", on: $state.s.wave)
                Tick(title: "Say by the strip that drawing is on", on: $state.s.onNote)
                Tick(title: "Show a tool's shortcut after a few clicks", on: $state.s.hints)
                Tick(title: "Free the keyboard when I go to an app", on: $state.s.freeKeysOnClick)
                note("Single-key shortcuts pause so you can type. They return when the pen comes near the tablet. Spotlight and Siri always get the keyboard.")
            }
        }.padding(22)
        }
    }
    private func look(_ t: String, _ l: Binding<Look>) -> some View {
        VStack(spacing: 7) {
            row(t) { Choice(options: LookStyle.allCases.map { ($0, $0.title) }, value: l.style) }
            Bar(title: "Opacity", value: l.opacity, range: l.wrappedValue.range).padding(.leading, 3)
        }
    }
    private func row<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View {
        HStack { Text(t).font(.mashi(12.5)).foregroundStyle(Tone.text).padding(.leading, 6); Spacer(); v().frame(width: 250) }.padding(.trailing, 4)
    }
    private func note(_ t: String) -> some View {
        Text(t).font(.mashi(11.5)).foregroundStyle(Tone.soft).padding(.leading, 6).padding(.top, -14)
    }
}
