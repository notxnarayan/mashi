#if SELFTEST
import AppKit
import SwiftUI

/// Drives the real windows with synthetic pen events and writes what they show to PNGs.
/// Only compiled by `build.sh test`; never part of the app.
enum SelfTest {
    static let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MASHI_OUT"] ?? NSTemporaryDirectory())
    static var bad = 0
    static func check(_ what: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", what); if !ok { bad += 1 } }

    static func event(_ t: CGEventType, _ p: CGPoint, _ pressure: Double, pen: Bool = true) -> NSEvent {
        let h = NSScreen.screens[0].frame.height
        let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: p.x + Stage.away, y: h - p.y), mouseButton: t == .rightMouseDown || t == .rightMouseUp || t == .rightMouseDragged ? .right : .left)!
        if pen {
            e.setIntegerValueField(.mouseEventSubtype, value: 1)
            e.setDoubleValueField(.tabletEventPointPressure, value: pressure)
        }
        e.setDoubleValueField(.mouseEventPressure, value: pressure)
        let n = NSEvent(cgEvent: e)!
        Stylus.shared.note(n)
        return n
    }
    static func stroke(_ c: CanvasView, _ pts: [CGPoint], pen: Bool = true, right: Bool = false, _ pressure: (Double) -> Double = { 0.1 + 0.9 * sin($0 * .pi) }) {
        func f(_ i: Int) -> Double { pressure(Double(i) / Double(max(1, pts.count - 1))) }
        let d = event(right ? .rightMouseDown : .leftMouseDown, pts[0], f(0), pen: pen)
        right ? c.rightMouseDown(with: d) : c.mouseDown(with: d)
        for i in 1..<pts.count { let e = event(right ? .rightMouseDragged : .leftMouseDragged, pts[i], f(i), pen: pen); right ? c.rightMouseDragged(with: e) : c.mouseDragged(with: e) }
        let u = event(right ? .rightMouseUp : .leftMouseUp, pts.last!, 0, pen: pen)
        right ? c.rightMouseUp(with: u) : c.mouseUp(with: u)
    }
    static func wave(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat = 26) -> [CGPoint] {
        (0...70).map { let t = CGFloat($0) / 70; return CGPoint(x: x + t * w, y: y + sin(t * 4 * .pi) * h) }
    }
    static func png(_ i: CGImage?, _ name: String) {
        guard let i else { print("no image", name); return }
        try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }
    static func shot(_ v: NSView, _ name: String) {
        v.layoutSubtreeIfNeeded()
        guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: r); png(r.cgImage, name)
    }
    static func alpha(_ c: CanvasView, _ p: CGPoint) -> CGFloat {
        guard let i = c.image else { return 0 }
        let k = c.inkScale
        return NSBitmapImageRep(cgImage: i).colorAt(x: Int(p.x * k), y: i.height - 1 - Int(p.y * k))?.alphaComponent ?? 0
    }

    /// Our own windows only, so this needs no screen recording permission.
    static func live(_ name: String, only: NSWindow? = nil, clear: Bool = true, near: CGPoint? = nil) {
        typealias Shot = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(dlopen(nil, RTLD_LAZY), "CGWindowListCreateImageFromArray") else { print("     no window capture here"); return }
        let ids = only.map { [$0.windowNumber] } ?? NSApp.windows.filter { $0.isVisible && $0.windowNumber > 0 }.sorted { $0.level.rawValue > $1.level.rawValue }.map(\.windowNumber)
        // One at a time, then put together: off the displays several cannot be taken at once.
        func one(_ n: Int) -> CGImage? {
            let l = UnsafeMutablePointer<UnsafeRawPointer?>.allocate(capacity: 1); l[0] = UnsafeRawPointer(bitPattern: n); defer { l.deallocate() }
            return unsafeBitCast(f, to: Shot.self)(.null, CFArrayCreate(nil, l, 1, nil), 0)?.takeRetainedValue()
        }
        var whole: CGImage?
        if only != nil { whole = one(ids[0]) } else {
            let area = NSScreen.main!.area, c = Texture.context(Int(area.width * 2), Int(area.height * 2)); c.scaleBy(x: 2, y: 2)
            for n in ids.reversed() { if let w = NSApp.window(withWindowNumber: n), let i = one(n) {
                let z = CGSize(width: CGFloat(i.width) / 2, height: CGFloat(i.height) / 2); c.setAlpha(w.alphaValue)
                c.draw(i, in: CGRect(x: w.frame.midX - area.minX - z.width / 2, y: w.frame.midY - z.height / 2, width: z.width, height: z.height))
            } }
            whole = c.makeImage()
        }
        guard let i = whole else { print("     capture refused"); return }
        if only != nil, clear {
            let c = NSBitmapImageRep(cgImage: i).colorAt(x: i.width * 3 / 4, y: i.height * 3 / 4)
            check("empty glass over your apps is fully clear (alpha \(c?.alphaComponent ?? -1))", c?.alphaComponent == 0)
        }
        let g = Texture.context(i.width, i.height); g.setFillColor(CGColor(gray: 0.82, alpha: 1)); g.fill(CGRect(x: 0, y: 0, width: i.width, height: i.height))
        g.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        // Around a point on the main screen. The capture may be larger than the screen, by shadows on every side.
        guard let p = near, let s = NSScreen.main else { png(g.makeImage(), name); return }
        let k = s.backingScaleFactor, x0 = (CGFloat(i.width) - s.frame.width * k) / 2, y0 = (CGFloat(i.height) - s.frame.height * k) / 2, h: CGFloat = 270
        png(g.makeImage()?.cropping(to: CGRect(x: x0 + (p.x - h) * k, y: y0 + (s.frame.height - p.y - h) * k, width: h * 2 * k, height: h * 2 * k)), name)
    }

    static func ring(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat, wobble: CGFloat = 0, turns: CGFloat = 1) -> [CGPoint] {
        (0...60).map { let t = CGFloat($0) / 60 * 2 * .pi * turns, w = 1 + wobble * sin(t * 3); return CGPoint(x: c.x + cos(t) * rx * w, y: c.y + sin(t) * ry * w) }
    }

    static func lasso(_ a: Conductor, _ c: CanvasView) {
        let st = a.state, keep = c.page.items
        a.perform(.clear)
        func ids(_ from: Int) -> Set<Int> { Set(c.page.items[from...].map(\.id)) }
        func circle(_ p: [CGPoint]) { st.select(.lasso); a.perform(.letGo); stroke(c, p) }
        let o = CGPoint(x: 1000, y: 420)
        // A cat: head, ears, eyes, whiskers
        st.select(.pen(.pen))
        stroke(c, ring(o, 60, 50))
        for s in [-1.0, 1] as [CGFloat] {
            stroke(c, [CGPoint(x: o.x + s * 50, y: o.y + 28), CGPoint(x: o.x + s * 52, y: o.y + 80), CGPoint(x: o.x + s * 20, y: o.y + 48)])
            stroke(c, ring(CGPoint(x: o.x + s * 22, y: o.y + 10), 5, 6))
            stroke(c, [CGPoint(x: o.x + s * 20, y: o.y - 14), CGPoint(x: o.x + s * 95, y: o.y - 8)])
        }
        let cat = ids(0)
        // Beside it a separate squiggle; a long underline that runs past; a box round everything
        stroke(c, wave(1130, 420, 90, 20)); let squiggle = c.page.items.last!.id
        stroke(c, [CGPoint(x: 700, y: 340), CGPoint(x: 950, y: 338), CGPoint(x: 1300, y: 340)])
        st.s.shape.fill = .outline; st.s.shape.line = .solid
        st.select(.shape(.rectangle)); stroke(c, [CGPoint(x: 860, y: 310), CGPoint(x: 1000, y: 400), CGPoint(x: 1260, y: 560)])

        circle(ring(o, 80, 78, wobble: 0.06))
        check("sloppy loop finds the whole cat, whiskers and ears included (\(c.selection.count) of \(cat.count))", c.selection == cat)
        check("bar appears", st.selected == cat.count && a.bar != nil)
        circle(ring(o, 135, 100)); check("wide loop still leaves neighbour, underline and box alone", c.selection == cat)
        circle(ring(CGPoint(x: 1175, y: 420), 62, 40)); check("loop round the squiggle finds just that", c.selection == [squiggle])
        circle([CGPoint(x: 600, y: 700), CGPoint(x: 650, y: 700), CGPoint(x: 650, y: 750)]); check("empty loop selects nothing", c.selection.isEmpty && st.selected == 0)
        circle([CGPoint(x: 1000, y: 470), CGPoint(x: 1001, y: 470)]); check("a tap picks the doodle under the pen (\(c.selection.count))", c.selection.isSuperset(of: cat) && !c.selection.contains(squiggle))

        // Move, turn, resize
        circle(ring(o, 80, 78)); let start = c.pose
        func boxOf() -> CGRect { c.picked.reduce(CGRect.null) { $0.union($1.bounds) } }
        let b0 = boxOf()
        stroke(c, [o, CGPoint(x: o.x - 100, y: o.y + 60), CGPoint(x: o.x - 200, y: o.y + 120)])
        check("dragging inside moves it", abs(boxOf().midX - b0.midX + 200) < 0.5 && abs(boxOf().midY - b0.midY - 120) < 0.5 && c.selection == cat)
        check("ink left the old place", alpha(c, CGPoint(x: o.x, y: o.y + 50)) < 0.02)
        a.perform(.undo); check("one undo puts it back, still selected", boxOf() == b0 && c.selection == cat)
        c.select(cat)
        let k = c.pose.knob(in: c.bounds).at, m = c.pose.center, l = k.distance(m)
        stroke(c, (0...20).map { let t = CGFloat.pi / 2 - CGFloat($0) / 20 * .pi / 2; return CGPoint(x: m.x + cos(t) * l, y: m.y + sin(t) * l) })
        check("the knob turns it a quarter", abs(boxOf().height - b0.width) < 3 && abs(atan2(c.pose.t.b, c.pose.t.a) + .pi / 2) < 0.01)
        a.perform(.undo); c.select(cat)
        let far = c.pose.corners[2], near = c.pose.corners[0]
        stroke(c, [far, CGPoint(x: (far.x + near.x) / 2, y: (far.y + near.y) / 2)])
        check("a corner halves it", abs(boxOf().width - b0.width / 2) < 4 && abs(c.pose.corners[0].distance(near)) < 0.01)
        a.perform(.undo); check("undone", boxOf() == b0); c.select(cat); check("frame is as it was", c.pose.rect == start.rect)

        // Recolour, thickness, flip, duplicate, order, delete
        let green = RGB(0x00FF00)
        st.setColour(RGB(0x0000FF)); st.setColour(green)
        check("recolour changes only the selection", c.picked.allSatisfy { $0.color == green } && c.page.items.first { $0.id == squiggle }!.color != green && st.colour == green)
        a.perform(.undo); check("colour dragging is one undo", c.picked.allSatisfy { $0.color != green && $0.color != RGB(0x0000FF) })
        let r0 = c.picked[0].trace.reach; a.perform(.sizeUp); check("thicker works on the selection", c.picked[0].trace.reach > r0 * 1.1); a.perform(.undo)
        c.flipSelection(); check("flip keeps its place", abs(boxOf().midX - b0.midX) < 1); a.perform(.undo); c.select(cat)
        let n = c.page.items.count
        a.perform(.duplicate); check("duplicate adds copies and holds them", c.page.items.count == n + cat.count && c.selection.isDisjoint(with: cat) && c.selection.count == cat.count)
        a.perform(.discard); check("delete removes just those", c.page.items.count == n && c.selection.isEmpty && cat.isSubset(of: ids(0)))
        circle(ring(o, 80, 78)); st.refining = true; stroke(c, [CGPoint(x: 1000, y: 470), CGPoint(x: 1000.5, y: 470)])
        check("add/remove tap drops one stroke", c.selection.count == cat.count - 1); st.refining = false
        c.restack(front: true); check("bring to front", c.page.items.suffix(cat.count - 1).allSatisfy { c.selection.contains($0.id) })
        a.perform(.letGo)

        // Erased ink: two halves become two things, and the gap moves with the ink
        a.perform(.clear); st.select(.pen(.brush))
        stroke(c, [CGPoint(x: 700, y: 600), CGPoint(x: 800, y: 600), CGPoint(x: 900, y: 600), CGPoint(x: 1000, y: 600)]) { _ in 1 }
        st.select(.eraser(.precise)); stroke(c, [CGPoint(x: 850, y: 640), CGPoint(x: 850, y: 600), CGPoint(x: 850, y: 560)]) { _ in 1 }
        check("cutting through makes two pieces (\(c.page.items.count))", c.page.items.count == 2)
        circle(ring(CGPoint(x: 770, y: 600), 100, 40)); check("lasso takes one half", c.selection.count == 1)
        stroke(c, [CGPoint(x: 760, y: 600), CGPoint(x: 760, y: 550), CGPoint(x: 760, y: 500)])
        check("moved half keeps its cut end", alpha(c, CGPoint(x: 800, y: 500)) > 0.8 && alpha(c, CGPoint(x: 850, y: 500)) < 0.02 && alpha(c, CGPoint(x: 950, y: 600)) > 0.8)
        let was = c.image!; c.deselect(); c.rebuild()
        check("picture still matches a full redraw", drift(was, c.image!) <= 3)
        st.select(.eraser(.precise)); st.s.eraser.size = 60; stroke(c, [CGPoint(x: 680, y: 500), CGPoint(x: 780, y: 500), CGPoint(x: 880, y: 500)]) { _ in 1 }; st.s.eraser.size = 28
        check("fully erased ink is really gone (\(c.page.items.count))", c.page.items.count == 1)
        a.perform(.clear); c.page.items = keep; c.rebuild()
        check("nothing selected, bar gone", st.selected == 0 && a.bar == nil)
    }

    /// The largest difference in any channel of any pixel, out of 255.
    static func drift(_ a: CGImage, _ b: CGImage) -> Int {
        let x = a.dataProvider!.data! as Data, y = b.dataProvider!.data! as Data
        var worst = 0, n = 0
        x.withUnsafeBytes { p in y.withUnsafeBytes { q in for i in 0..<min(p.count, q.count) where p[i] != q[i] { n += 1; worst = max(worst, abs(Int(p[i]) - Int(q[i]))) } } }
        print("     drift: at most \(worst) of 255, in \(n) of \(x.count) values")
        return worst
    }

    /// Runs the app's own event queue, as `NSApp.run` would.
    static func pump(_ seconds: Double, until done: () -> Bool = { false }) {
        let end = Date() + seconds
        while Date() < end, !done() {
            if let e = NSApp.nextEvent(matching: .any, until: Date() + 0.004, inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
        }
    }
    /// Presses, drags and lets go of a real control through that queue. Returns the wait after letting go, in ms.
    @discardableResult static func drag(_ w: NSWindow, _ from: CGPoint, _ to: CGPoint, until done: @escaping () -> Bool = { false }, wait: Double = 0.03) -> Int {
        func post(_ t: NSEvent.EventType, _ p: CGPoint) {
            NSApp.postEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1)!, atStart: false)
        }
        // Timers, not a burst, because sliders run their own loop while pressed.
        let steps = from == to ? 0 : 5
        post(.leftMouseDown, from)
        var up = Date.distantFuture
        for i in 0...steps {
            let t = Timer(timeInterval: 0.012 * Double(i + 1), repeats: false) { _ in
                if i == steps { up = Date(); post(.leftMouseUp, to) }
                else { let t = CGFloat(i + 1) / CGFloat(steps); post(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)) }
            }
            RunLoop.main.add(t, forMode: .common)
        }
        pump(1) { up < Date() }
        pump(wait, until: done)
        return Int(Date().timeIntervalSince(up) * 1000)
    }
    static func settle(_ w: NSWindow?) {
        let end = Date() + 4
        while Date() < end, (w?.alphaValue ?? 0) < 1 { RunLoop.main.run(until: Date() + 0.05) }
        RunLoop.main.run(until: Date() + 0.2)
    }

    /// Opens a panel and works its controls. If a real click closes it part way, says so and tries again.
    static func withPanel(_ a: Conductor, _ f: Flyout, _ work: (QuietPanel) -> Void) {
        for _ in 0..<4 {
            a.state.flyout = nil; pump(0.25); a.state.flyout = f; pump(0.5); settle(a.flyouts[f])
            guard let w = a.flyouts[f] else { continue }
            work(w)
            if a.flyouts[f] === w { return }
            print("     a real click closed the \(f.rawValue) panel part way, trying again")
        }
        print("     never got the \(f.rawValue) panel to itself")
    }
    static func controls(_ a: Conductor) {
        let st = a.state
        // Panels never take focus, so their controls must answer the first touch
        st.select(.pen(.pen)); var before = st.pen(.pen), focus = false
        withPanel(a, .pens) { w in
            st.s.pens["pen"] = .standard(.pen); before = st.pen(.pen)
            let W = w.frame.width
            for y in stride(from: 12.0, to: 260, by: 6) where a.flyouts[.pens] === w { drag(w, CGPoint(x: W * 0.35, y: y), CGPoint(x: W * 0.62, y: y)) }
            focus = w.isKeyWindow
        }
        let p = st.pen(.pen)
        let still = [("thickness", p.size == before.size), ("opacity", p.opacity == before.opacity), ("pressure on thickness", p.pressureSize == before.pressureSize),
                     ("pressure on opacity", p.pressureOpacity == before.pressureOpacity), ("smoothing", p.smoothing == before.smoothing), ("grain", p.texture == before.texture)].filter(\.1).map(\.0)
        check("all six pen sliders answer in an unfocused panel \(still)", still.isEmpty)
        check("and the panel did not take focus", !focus)
        st.s.pens["pen"] = .standard(.pen); st.select(.shape(.rectangle)); var flipped = false
        withPanel(a, .shapes) { w in
            st.s.shape.fill = .outline; st.s.shape.line = .solid
            let W = w.frame.width, on = st.s.shape.regular
            for y in stride(from: 8.0, to: 110, by: 8) where a.flyouts[.shapes] === w { drag(w, CGPoint(x: W - 34, y: y), CGPoint(x: W - 34, y: y)); if st.s.shape.regular != on { flipped = true } }
        }
        check("segmented controls answer (\(st.s.shape.fill), \(st.s.shape.line))", st.s.shape.fill == .solid && st.s.shape.line == .dotted)
        check("switch answers", flipped)
        st.flyout = nil; pump(0.4)
        let m = StripMetrics(large: false), w = a.strip!
        var waits: [Int] = [], lost = 0
        for i in 0..<12 {
            let lasso = i % 2 == 0, want: Tool = lasso ? .lasso : .pen(.pen)
            let q = CGPoint(x: w.frame.width / 2, y: w.frame.height - m.pad - m.cell * (lasso ? 3.5 : 0.5))
            let ms = drag(w, q, q, until: { st.tool == want }, wait: 1)
            if st.tool == want { waits.append(ms) } else { lost += 1 }
            st.flyout = nil; pump(0.12)
        }
        waits.sort()
        check("strip buttons never miss a tap (\(lost) of 12 lost, middle wait \(waits.isEmpty ? -1 : waits[waits.count / 2]) ms, longest \(waits.last ?? -1) ms)", lost == 0 && waits.last! < 120)
        st.s.shape = ShapeSettings(); st.select(.pen(.pen))
    }

    static func looks(_ a: Conductor) {
        let st = a.state
        st.select(.pen(.pen))
        for f in Flyout.allCases {
            if f == .shapes { st.select(.shape(.rectangle)) }; if f == .erasers { st.select(.eraser(.soft)) }; if f == .colour { st.select(.pen(.pen)) }
            st.flyout = f; pump(0.05); settle(a.flyouts[f]); pump(0.35); live("panel-" + f.rawValue, only: a.flyouts[f], clear: false)
        }
        st.flyout = nil
        pages(a)
    }
    static func pages(_ a: Conductor) {
        for t in SettingsView.Tab.allCases {
            a.openSettings()
            a.settingsWindow?.contentView = a.settingsPage(t)
            pump(0.5); live("page-" + t.rawValue.prefix(4), only: a.settingsWindow, clear: false)
            check("settings window fits its page, focused: \(a.settingsWindow!.isKeyWindow)", a.settingsWindow!.frame.size == SettingsView.size)
        }
        a.settingsWindow?.close()
    }

    // MARK: Quit and reopen, in two separate runs of the program

    static func out(_ n: String) -> URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["MASHI_OUT"]!).appendingPathComponent(n) }
    static func shape(_ p: Page) -> String { "\(p.items.count) items, \(p.snapshot.past.count) undo, \(p.snapshot.future.count) redo, ids \(p.items.map(\.id)), cuts \(p.items.map(\.cuts.count))" }

    static func leave(_ a: Conductor) {
        let st = a.state; st.s = .tablet; a.setDrawing(true); pump(0.5)
        let c = a.overlays[0].canvas
        check("starts empty with no session file", c.page.items.isEmpty && !c.page.canUndo)
        for (i, k) in PenKind.allCases.enumerated() where k != .fading { st.select(.pen(k)); stroke(c, wave(300, 300 + CGFloat(i) * 80, 300)) }
        for (i, k) in ShapeKind.allCases.enumerated() { st.select(.shape(k)); st.s.shape.line = i % 2 == 0 ? .solid : .dashed; st.s.shape.fill = i % 3 == 0 ? .tint : .outline
            let x = 700 + CGFloat(i % 4) * 130, y = 330 + CGFloat(i / 4) * 150; stroke(c, [CGPoint(x: x, y: y), CGPoint(x: x + 40, y: y + 50), CGPoint(x: x + 90, y: y + 90)]) }
        st.select(.eraser(.precise)); stroke(c, [CGPoint(x: 450, y: 260), CGPoint(x: 450, y: 480), CGPoint(x: 450, y: 720)]) { _ in 1 }
        st.select(.eraser(.soft)); stroke(c, [CGPoint(x: 520, y: 260), CGPoint(x: 520, y: 480), CGPoint(x: 520, y: 720)]) { _ in 1 }
        st.select(.pen(.pen)); stroke(c, wave(300, 220, 200)); a.perform(.undo)
        c.rebuild(); png(c.image, "keep-glass")
        try! shape(c.page).write(to: out("keep-glass.txt"), atomically: true, encoding: .utf8)
        a.setBoard(true, full: true); pump(0.3); stroke(c, wave(400, 500, 400)); stroke(c, wave(400, 600, 400)); c.rebuild(); png(c.image, "keep-board")
        try! shape(c.page).write(to: out("keep-board.txt"), atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: Session.url)
        stroke(c, wave(400, 650, 100)); a.perform(.undo)
        pump(1.3)
        check("saves by itself shortly after a change", FileManager.default.fileExists(atPath: Session.url.path))
        try? FileManager.default.removeItem(at: Session.url)
        // The real X at the end of the strip
        let m = StripMetrics(large: false), w = a.strip!
        fflush(stdout)
        let p = CGPoint(x: w.frame.width / 2, y: m.pad + m.cell / 2)
        print("     tapping X"); fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { print("FAIL  X did not quit"); fflush(stdout); exit(1) }
        drag(w, p, p, wait: 3)
        print("FAIL  still running after X"); fflush(stdout)
    }
    static func back(_ a: Conductor) {
        let c = a.overlays[0].canvas
        a.setDrawing(true); pump(0.4)
        func same(_ n: String) {
            let was = try! String(contentsOf: out("keep-\(n).txt"), encoding: .utf8)
            // The board had one more stroke drawn and undone before X
            let now = shape(c.page)
            if n == "board" { check("board came back (\(now))", now.hasPrefix(was.components(separatedBy: ", ")[0]) && c.page.items.count == 2 && c.page.canRedo) }
            else { check("\(n) came back with its undo history (\(now))", was == now) }
            c.rebuild(); png(c.image, "back-\(n)")
            let old = NSBitmapImageRep(data: try! Data(contentsOf: out("keep-\(n).png")))!, new = NSBitmapImageRep(data: try! Data(contentsOf: out("back-\(n).png")))!
            check("\(n) looks identical", drift(old.cgImage!, new.cgImage!) <= 1)
        }
        check("the board is showing, in its small window", a.state.boardOn && a.pane?.panel.isVisible == true && a.pane!.canvas.page.items.count == 2)
        a.perform(.boardSize); pump(0.4)
        same("board")
        a.perform(.board); pump(0.3)
        same("glass")
        let n = c.page.items.count
        a.perform(.redo); check("redo still works after reopening", c.page.items.count == n + 1)
        a.perform(.undo); a.perform(.undo); check("undo still works after reopening", c.page.canUndo)
        a.state.select(.pen(.pen)); stroke(c, wave(300, 200, 200))
        check("new strokes get their own ids", Set(c.page.items.map(\.id)).count == c.page.items.count)
        fflush(stdout); exit(bad == 0 ? 0 : 1)
    }

    // MARK: How quickly a selection starts to follow the pen

    static func ms(_ f: () -> Void) -> Double { let t = CACurrentMediaTime(); f(); return (CACurrentMediaTime() - t) * 1000 }

    static func busy(_ c: CanvasView, _ st: AppState) {
        for (n, k) in [(40, PenKind.pen), (10, .pencil), (6, .highlighter), (6, .airbrush), (6, .brush)] {
            st.select(.pen(k)); st.s.pens[k.rawValue]?.texture = k == .pencil ? 0.6 : 0.2
            for i in 0..<n {
                let x = 200 + CGFloat((i * 137) % 700), y = 200 + CGFloat((i * 91) % 500)
                stroke(c, (0...160).map { CGPoint(x: x + CGFloat($0) * 1.6, y: y + sin(CGFloat($0) * 0.22 + CGFloat(i)) * 22) })
            }
        }
    }
    static func grab(_ a: Conductor) {
        let st = a.state; a.setDrawing(true); pump(0.5)
        let c = a.overlays[0].canvas
        for (n, p) in a.pages.values.flatMap({ [("over apps", $0.glass), ("board", $0.board)] }) { print("     loaded", n + ":", p.items.count, "strokes, undo", p.canUndo) }
        if ProcessInfo.processInfo.environment["MASHI_YOURS"] != nil { if c.page.items.isEmpty { a.perform(.board); pump(0.3) } }
        else if st.boardOn { a.perform(.board); pump(0.3) }
        if ProcessInfo.processInfo.environment["MASHI_YOURS"] == nil { st.s = .tablet; busy(c, st) }
        print("     page:", c.page.items.count, "strokes")
        guard !c.page.items.isEmpty else { print("     nothing on this page"); exit(0) }
        st.select(.lasso); pump(0.1)
        for part in [0.3, 1.0] {
            let ids = Set(c.page.items.prefix(max(1, Int(Double(c.page.items.count) * part))).map(\.id))
            let sel = ms { c.select(ids) }; pump(0.3)
            let b = c.pose.corners, m = CGPoint(x: (b[0].x + b[2].x) / 2, y: (b[0].y + b[2].y) / 2)
            let down = ms { c.mouseDown(with: event(.leftMouseDown, m, 0.5)); c.displayIfNeeded(); CATransaction.flush() }
            var steps: [Double] = []
            for i in 1...20 { steps.append(ms { c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: m.x + CGFloat(i) * 3, y: m.y), 0.5)); c.displayIfNeeded(); CATransaction.flush() }) }
            let up = ms { c.mouseUp(with: event(.leftMouseUp, CGPoint(x: m.x + 60, y: m.y), 0)); c.displayIfNeeded(); CATransaction.flush() }
            print(String(format: "     %d picked: select %.0f, grab %.0f, first step %.1f, later steps %.1f, let go %.0f ms", ids.count, sel, down, steps[0], steps.sorted()[10], up))
            check("a grab follows the pen at once (\(Int(down)) ms), and letting go is quick (\(Int(up)) ms)", down < 40 && up < 120)
            pump(0.3)
        }
        func fresh(_ what: String) { let was = c.image!; Pictures.forget(); c.rebuild(); check("\(what): kept pictures match a fresh redraw", drift(was, c.image!) <= 3) }
        c.deselect(); fresh("moved")
        // Turn, then act again before the new picture is ready
        c.select(Set(c.page.items.prefix(20).map(\.id)))
        let k = c.pose.knob(in: c.bounds).at, mid = c.pose.center, n = c.page.items.count
        func pull(_ a: CGPoint, _ b: CGPoint) -> (Double, Double) {
            let d = ms { c.mouseDown(with: event(.leftMouseDown, a, 0.5)); c.displayIfNeeded(); CATransaction.flush() }
            for i in 1...8 { let t = CGFloat(i) / 8; c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), 0.5)) }
            return (d, ms { c.mouseUp(with: event(.leftMouseUp, b, 0)); c.displayIfNeeded(); CATransaction.flush() })
        }
        let turn = pull(k, CGPoint(x: k.x + 90, y: k.y - 25)), waiting = c.unfinished != nil
        print(String(format: "     turn: grab %.0f, let go %.0f ms, still drawing behind: %@", turn.0, turn.1, waiting ? "yes" : "no"))
        check("turning lets go at once", turn.0 < 40 && turn.1 < 60)
        let wait = ms { pump(3) { c.unfinished == nil } }; print(String(format: "     sharp again after %.0f ms", wait))
        check("the turned ink settles by itself, still selected", c.unfinished == nil && c.lifted.isEmpty && c.selection.count == 20 && st.selected == 20)
        c.deselect(); fresh("turned")
        c.select(Set(c.page.items.prefix(20).map(\.id)))
        let q = c.pose.corners[2]; _ = pull(q, CGPoint(x: q.x + 30, y: q.y + 20)); a.perform(.undo)
        check("undo straight after resizing", c.unfinished == nil && c.lifted.isEmpty && c.page.items.count == n)
        c.deselect(); fresh("undone")
        c.select(Set(c.page.items.prefix(20).map(\.id)))
        let q2 = c.pose.corners[2]; _ = pull(q2, CGPoint(x: q2.x + 30, y: q2.y + 20)); st.select(.pen(.pen)); stroke(c, wave(300, 300, 200))
        check("drawing straight after resizing", c.unfinished == nil && c.lifted.isEmpty && c.page.items.count == n + 1)
        fresh("drawn over"); _ = mid
        // What the screen shows, against the page picture, after all those partial redraws
        st.select(.pen(.pen)); pump(0.4)
        if let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds) {
            c.cacheDisplay(in: c.bounds, to: rep); png(rep.cgImage, "view"); png(c.image, "page")
        }
        live("grab-live", only: a.overlays[0].panel, clear: false)
        var worst = 0
        for r in [CGRect(x: 300, y: 200, width: 400, height: 300), CGRect(x: 511.5, y: 333, width: 77, height: 210.5), CGRect(x: 0, y: 0, width: 640, height: 400), CGRect(x: 700, y: 500, width: 770, height: 456)] {
            guard let rep = c.bitmapImageRepForCachingDisplay(in: r) else { continue }
            c.cacheDisplay(in: r, to: rep)
            let k = c.inkScale, whole = c.image!.cropping(to: CGRect(x: r.minX * k, y: (c.bounds.height - r.maxY) * k, width: r.width * k, height: r.height * k))!
            func plain(_ i: CGImage) -> CGImage { let g = Texture.context(whole.width, whole.height, c.inkSpace); g.interpolationQuality = .none; g.draw(i, in: CGRect(x: 0, y: 0, width: whole.width, height: whole.height)); return g.makeImage()! }
            worst = max(worst, drift(plain(rep.cgImage!), plain(whole)))
        }
        check("redrawing only part of the screen shows the right part", worst <= 3)
        let e = st.s.eraser.size, p = st.pen(.pen).size, t = st.tool
        a.perform(.eraserUp); let up = st.s.eraser.size; a.perform(.eraserDown); a.perform(.eraserDown)
        check("eraser size changes alone (\(e) to \(up), then \(st.s.eraser.size))", up > e && st.s.eraser.size < e && st.pen(.pen).size == p && st.tool == t)
        check("eraser buttons can go in a circle menu", RingMenu(id: "x", name: "", items: ["eraserUp", "eraserDown"]).actions == [.eraserUp, .eraserDown])
        exit(bad == 0 ? 0 : 1)
    }

    // MARK: Circle menus

    /// Real hands on the mouse can close a menu under test, so say when that happened.
    static func hands(since t: Date) -> String {
        let l = [("click", CGEventType.leftMouseDown), ("move", .mouseMoved), ("key", .keyDown)].filter { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0.1) < Date().timeIntervalSince(t) }.map(\.0)
        return l.isEmpty ? "nobody touched the Mac" : "real input during the test: " + l.joined(separator: ", ")
    }

    static func rings(_ a: Conductor) {
        let began = Date()
        let st = a.state; st.s = .tablet; a.setDrawing(true); pump(0.5)
        let old = #"{"tool":\#(String(data: try! JSONEncoder().encode(Tool.pen(.brush)), encoding: .utf8)!),"eraser":{"size":33,"strength":0.35,"pressureSize":0.5}}"#
        let up = Settings.read(Data(old.utf8))
        check("settings from before circle menus keep their values", up?.eraser.size == 33 && up?.tool == .pen(.brush) && up?.rings.count == 2)
        var mine = Settings(); mine.keys["ring.tools"] = nil; mine.keys["ring.colours"] = nil; mine.keys["eraser.precise"] = KeyCombo(12); mine.keys["eraser.soft"] = KeyCombo(13)
        var raw = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(mine)) as! [String: Any]; raw["rings"] = nil
        let got = Settings.read(try! JSONSerialization.data(withJSONObject: raw))!
        check("menus find free keys without taking yours (\(got.keys["ring.tools"]?.label ?? "none"), \(got.keys["ring.colours"]?.label ?? "none"))",
              got.keys["eraser.precise"] == KeyCombo(12) && got.keys["ring.tools"] != nil && got.keys["ring.colours"] != nil && Set(got.keys.values.map(\.label)).count == got.keys.count)
        check("slot directions", (0..<8).allSatisfy { let o = RingMenu.offset($0, of: 8, 100); return RingMenu.slot(o.width, o.height, of: 8, dead: 40) == $0 } && RingMenu.slot(5, 5, of: 8, dead: 40) == nil)
        for n in 1...12 { for i in 0..<n { let o = RingMenu.offset(i, of: n, 90); if RingMenu.slot(o.width, o.height, of: n, dead: 40) != i { check("slot \(i) of \(n)", false) } } }

        func open(_ id: String) -> (NSWindow, CGPoint)? {
            a.perform(.ring(id)); pump(0.3)
            guard let r = a.ring, let k = r.panel.contentView as? RingCatcher else { return nil }
            return (r.panel, k.center)
        }
        var wrong: [String] = []
        let m = st.s.rings[0], want = m.actions
        for i in 0..<want.count {
            guard case .tool(let t) = want[i] else { continue }
            st.select(.pen(.airbrush))
            guard let (w, c) = open("tools") else { wrong.append("no menu"); break }
            let o = RingMenu.offset(i, of: want.count, 85)
            drag(w, c, CGPoint(x: c.x + o.width, y: c.y - o.height), wait: 0.05)
            if st.tool != t || a.ring != nil { wrong.append(want[i].title) }
        }
        check("dragging each way and letting go picks that slot \(wrong)", wrong.isEmpty)
        if let (w, c) = open("colours") { drag(w, c, CGPoint(x: c.x + 600, y: c.y), wait: 0.05) }
        check("distance does not matter, and the second menu works", st.s.palette[2] == st.pen(.pen).color || st.s.palette[2] == st.pen(.brush).color)
        st.select(.pen(.pen))
        if let (w, c) = open("tools") { drag(w, c, CGPoint(x: c.x + 5, y: c.y + 5), wait: 0.05) }
        check("letting go in the middle changes nothing", st.tool == .pen(.pen) && a.ring == nil)
        if let (w, c) = open("tools") {
            pump(0.1)
            w.contentView!.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: CGPoint(x: c.x - 80, y: c.y), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
            let hot = a.ring?.ring.hot; a.ring?.keyReleased()
            check("hovering and letting go of the key picks (\(hot ?? -1))", hot == 6 && a.ring == nil)
        } else { check("menu opened for hovering", false) }
        st.select(.pen(.pen)); _ = open("tools"); a.perform(.ring("tools"))
        check("the same key again closes it", a.ring == nil && st.tool == .pen(.pen))
        _ = open("tools"); a.perform(.letGo); check("esc closes it", a.ring == nil)
        _ = open("tools"); a.setDrawing(false); check("turning drawing off closes it", a.ring == nil); a.setDrawing(true); pump(0.4)

        // Custom menus
        var n = RingMenu.fresh(3); n.items = ["shape.star", "colour.4", "ring.colours"]; st.s.rings.append(n)
        st.bind(.ring(n.id), to: KeyCombo(0x20))
        check("a new menu takes a shortcut", st.s.keys["ring." + n.id] != nil)
        st.s = Settings.read(try! JSONEncoder().encode(st.s))!
        check("custom menus survive a save", st.s.rings.last == n)
        if let (w, c) = open(n.id) { let o = RingMenu.offset(2, of: 3, 85); drag(w, c, CGPoint(x: c.x + o.width, y: c.y - o.height), wait: 0.1) }
        check("a menu can open another menu", a.ring?.menu.id == "colours"); a.ring?.close(choosing: false); pump(0.3)

        // Radius
        var q = RingMenu.fresh(9); let sizes = (1...12).map { k -> Double in q.items = Array(repeating: "undo", count: k); return q.radius }
        check("the ring grows with every item \(sizes.map { Int($0) })", zip(sizes, sizes.dropFirst()).allSatisfy { $0 <= $1 } && sizes[11] > sizes[3])
        q.ownRadius = 200; q.items = ["undo"]; check("a radius set by hand stays put", q.radius == 200)
        for r in [RingMenu.radii.lowerBound, RingMenu.radii.upperBound] {
            st.s.rings[0].ownRadius = r; st.select(.pen(.pen))
            if let (w, c) = open("tools") { drag(w, c, CGPoint(x: c.x + r - 25, y: c.y), wait: 0.05) }
            check("picks at radius \(Int(r))", st.tool == .shape(.arrow))
        }
        st.s.rings[0].ownRadius = nil

        // Looks
        let paper = QuietPanel(frame: NSScreen.main!.area, level: .normal)
        for dark in [true, false] {
            let t = NSTextView(frame: NSRect(origin: .zero, size: NSScreen.main!.area.size)); t.font = .systemFont(ofSize: 15); t.backgroundColor = dark ? NSColor(white: 0.08, alpha: 1) : .white; t.textColor = dark ? .white : .black
            t.string = String(repeating: "words behind the glass, to show how its edge bends them round and how readable it stays ", count: 160)
            paper.contentView = t; paper.setFrame(NSScreen.main!.area, display: true); paper.orderFrontRegardless(); st.flyout = nil
            for (n, o) in [("rest", CGPoint.zero), ("on", CGPoint(x: 80, y: 0)), ("between", CGPoint(x: 80, y: 32))] {
                if let (w, c) = open("tools"), let k = w.contentView as? RingCatcher { k.moved(o.x, o.y, true); pump(0.6); live("ring-\(dark ? "dark" : "light")-\(n)", clear: false, near: c); a.ring?.close(choosing: false); pump(0.3) }
            }
        }
        for (name, items) in [("few", ["pen.pen", "undo", "eraser.soft", "colour.1"]), ("many", ["pen.pen", "pen.pencil", "pen.brush", "pen.highlighter", "shape.arrow", "shape.star", "lasso", "eraser.soft", "undo", "redo", "colour.0", "colour.3"])] {
            st.s.rings[0].items = items
            if let (w, c) = open("tools"), let k = w.contentView as? RingCatcher { k.moved(0, 80, true); pump(0.6); live("ring-" + name, clear: false, near: c); a.ring?.close(choosing: false); pump(0.3) }
        }
        st.s.rings[0] = RingMenu.defaults[0]
        if let (w, _) = open("tools"), let k = w.contentView as? RingCatcher {
            k.moved(0, 80, true); pump(0.4)
            var cost: [Double] = []
            for i in 0..<120 {
                let t = Double(i) / 120 * 2 * .pi, b = CACurrentMediaTime()
                k.moved(cos(t) * 90, sin(t) * 90, true); w.contentView!.layoutSubtreeIfNeeded(); w.displayIfNeeded(); CATransaction.flush()
                cost.append((CACurrentMediaTime() - b) * 1000); pump(0.004)
            }
            cost.sort()
            print(String(format: "     following the pen: %.1f ms a step, %.1f ms for the slowest twentieth", cost[60], cost[114]))
            check("keeps up with a 60 Hz screen", cost[60] < 16); a.ring?.close(choosing: false); pump(0.3)
        }
        paper.orderOut(nil)
        a.openSettings(); a.settingsWindow?.contentView = a.settingsPage(.rings); pump(0.6)
        live("page-rings", only: a.settingsWindow, clear: false)
        a.settingsWindow?.close()
        print("    ", hands(since: began))
        fflush(stdout); exit(bad == 0 ? 0 : 1)
    }

    static func run(_ a: Conductor) {
        setvbuf(stdout, nil, _IOLBF, 0)
        switch ProcessInfo.processInfo.environment["MASHI_ONLY"] {
        case "leave": leave(a); return
        case "glyphs":
            let v = HStack(spacing: 22) { ForEach([Action.tool(.eraser(.precise)), .eraserDown, .eraserUp, .sizeDown, .sizeUp, .tool(.eraser(.soft))], id: \.self) { ActionGlyph(action: $0, size: 17) } }.padding(20).background(Color(white: 0.13)).environmentObject(a.state)
            MainActor.assumeIsolated { let r = ImageRenderer(content: v); r.scale = 4; png(r.cgImage, "glyphs") }; exit(0)
        case "grab": setvbuf(stdout, nil, _IOLBF, 0); grab(a)
        case "back": back(a)
        case "rings": rings(a)
        case "pane": pane(a)
        case "blanks": blanks(a)
        case "hide": hide(a)
        case "here": here(a)
        case "edges": edges(a)
        case "wave": wave(a)
        case "start": start(a)
        case "tidy": tidy(a)
        case "plate": plate(a)
        case "guests": guests(a)
        case "names": names(a)
        case "settings": newSettings(a)
        case "quit": quitTest(a); return
        case "board": board(a)
        case "words": wordsTest(a)
        case "mix": mix(a)
        case "long": long(a)
        case "sheet": sheet(a)
        case "point": point(a)
        case "apps": apps(a)
        case "race": race(a)
        case "disk": disk(a)
        case "pens": pens(a)
        case "extras": extras(a)
        case "new": newLooks(a)
        case "pages": a.state.s = .tablet; pages(a); fflush(stdout); exit(bad == 0 ? 0 : 1)
        default: break
        }
        if ProcessInfo.processInfo.environment["MASHI_ONLY"] == "looks" { a.state.s = .tablet; a.setDrawing(true); pump(0.6); looks(a); exit(0) }
        if ProcessInfo.processInfo.environment["MASHI_ONLY"] == "controls" {
            a.state.s = .tablet; a.setDrawing(true); pump(0.6)
            for i in 1...3 {
                let t = Date(); print("round", i); controls(a)
                let hands = [CGEventType.leftMouseDown, .mouseMoved, .leftMouseDragged, .keyDown].map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min()!
                print("     real mouse or keyboard used during this round:", hands < Date().timeIntervalSince(t))
            }
            fflush(stdout); exit(bad == 0 ? 0 : 1)
        }
        let st = a.state
        st.s = .tablet; st.s.launchedBefore = true; st.s.mouseDraws = false; st.s.mouseChosen = true
        a.setDrawing(true)
        let o = a.overlays[0], c = o.canvas, H = c.bounds.height
        check("one overlay per display", a.overlays.count == NSScreen.screens.count)
        // Never registered here: that would take the keys from whoever is typing.
        check("no two default shortcuts clash", Set(Action.defaults.values).count == Action.defaults.count)

        // Pen and mouse routing
        check("sheet lets the mouse through", o.panel.ignoresMouseEvents)
        a.sense(event(.mouseMoved, CGPoint(x: 400, y: 400), 0), outside: true)
        check("sheet catches the pen", !o.panel.ignoresMouseEvents)
        stroke(c, wave(300, 300, 200), pen: false)
        check("mouse does not draw", c.page.items.isEmpty)
        pump(0.3); a.sense(raw(.mouseMoved, CGPoint(x: 402, y: 400), pen: false, d: CGPoint(x: 2, y: 0)), outside: false)
        check("mouse gets through again", o.panel.ignoresMouseEvents)

        // Pens
        for (i, k) in PenKind.allCases.enumerated() {
            st.select(.pen(k))
            stroke(c, wave(120, H - 90 - CGFloat(i) * 78, 330))
        }
        check("five lasting strokes, fading one is not stored", c.page.items.count == 5)
        // Self-crossing pencil and highlighter
        for (x, k) in [(520.0, PenKind.pencil), (680.0, .highlighter)] {
            st.select(.pen(k))
            stroke(c, (0...160).map { let t = CGFloat($0) / 160 * 6 * .pi; return CGPoint(x: x + t * 4 + cos(t) * 34, y: H - 110 + sin(t) * 34) })
        }
        // Shapes
        st.s.shape.fill = .tint
        for (i, k) in ShapeKind.allCases.enumerated() {
            st.select(.shape(k)); st.s.shape.line = LineStyle.allCases[i % 3]
            let q = CGPoint(x: 520 + CGFloat(i % 4) * 130, y: H - 300 - CGFloat(i / 4) * 120)
            stroke(c, [q, CGPoint(x: q.x + 50, y: q.y + 40), CGPoint(x: q.x + 95, y: q.y + 78)])
        }
        let before = c.page.items.count
        check("shapes stored", before == 15)

        // Erasers
        let y = H - 90, mid = CGPoint(x: 285, y: y)
        check("ink there before erasing", alpha(c, mid) > 0.9)
        st.select(.eraser(.precise)); stroke(c, [CGPoint(x: 285, y: y + 40), mid, CGPoint(x: 285, y: y - 40)]) { _ in 1 }
        check("precise eraser clears", alpha(c, mid) < 0.02)
        a.perform(.undo); check("undo restores", alpha(c, mid) > 0.9)
        a.perform(.redo); check("redo erases again", alpha(c, mid) < 0.02)
        st.select(.eraser(.soft)); stroke(c, wave(120, H - 246, 120, 0)) { _ in 0.8 }
        let n = c.page.items.count
        st.select(.eraser(.stroke)); stroke(c, [CGPoint(x: 910, y: H - 420), CGPoint(x: 1010, y: H - 330)])
        check("stroke eraser removed a shape (\(n) → \(c.page.items.count))", c.page.items.count < n)
        a.perform(.undo); check("and undo brings it back", c.page.items.count == n)
        st.select(.eraser(.area)); stroke(c, [CGPoint(x: 400, y: H - 420), CGPoint(x: 460, y: H - 420), CGPoint(x: 460, y: H - 60), CGPoint(x: 400, y: H - 60)])
        check("area eraser clears", alpha(c, CGPoint(x: 420, y: H - 402)) < 0.02)
        st.select(.pen(.pen)); let m = c.page.items.count
        stroke(c, wave(120, H - 90, 60), right: true)
        check("side button erases", alpha(c, CGPoint(x: 172, y: H - 90 + sin(52 / 60 * 4 * .pi) * 26)) < 0.02 && c.page.items.count >= m - 1)

        // Incremental picture equals a rebuild from vectors
        let inc = c.image!; c.rebuild()
        check("page picture matches a full redraw", drift(inc, c.image!) <= 5)       // rounding where a mark was cut out

        // Fast path timing
        st.select(.pen(.pencil)); st.s.pens["pencil"]!.size = 40
        var t = CFAbsoluteTimeGetCurrent()
        stroke(c, (0...600).map { let t = CGFloat($0) / 20; return CGPoint(x: 900 + cos(t) * 60, y: 200 + sin(t * 1.3) * 60) })
        print("     600 points in + commit:", Int((CFAbsoluteTimeGetCurrent() - t) * 1000), "ms")
        t = CFAbsoluteTimeGetCurrent(); c.rebuild(); print("     full rebuild:", Int((CFAbsoluteTimeGetCurrent() - t) * 1000), "ms")
        a.perform(.undo)
        st.s.pens["pencil"]!.size = 4

        lasso(a, c)
        // What a frame costs while a long pencil stroke is under way
        st.select(.pen(.pencil))
        c.mouseDown(with: event(.leftMouseDown, CGPoint(x: 900, y: 300), 0.5)); c.displayIfNeeded()
        var worst = 0.0, sum = 0.0
        for i in 1...900 {
            let q = CGPoint(x: 900 + cos(Double(i) / 14) * (60 + Double(i) / 12), y: 300 + sin(Double(i) / 14) * 120)
            let t = CFAbsoluteTimeGetCurrent()
            c.mouseDragged(with: event(.leftMouseDragged, q, 0.6)); c.displayIfNeeded()
            let d = (CFAbsoluteTimeGetCurrent() - t) * 1000; sum += d; worst = max(worst, d)
        }
        c.mouseUp(with: event(.leftMouseUp, CGPoint(x: 900, y: 300), 0))
        print(String(format: "     drawing: %.2f ms a point on average, %.1f ms at worst", sum / 900, worst))
        check("drawing keeps up with the tablet (under 5 ms a point)", sum / 900 < 5)
        a.perform(.undo)

        // Paper board
        a.setBoard(true, full: true)
        check("board has its own empty page", c.page.items.isEmpty && !o.panel.ignoresMouseEvents)
        st.s.boardPattern = .dots
        st.select(.pen(.brush)); stroke(c, wave(200, H / 2, 500, 90))
        png(a.compose(o, under: Texture.board(.dark, .dots, size: c.bounds.size, scale: c.inkScale, space: c.inkSpace)), "board")
        a.setBoard(false); check("drawing over apps came back", c.page.items.count > 10)
        let grey = Texture.context(Int(c.bounds.width * 2), Int(c.bounds.height * 2)); grey.setFillColor(CGColor(gray: 0.97, alpha: 1)); grey.fill(CGRect(x: 0, y: 0, width: 9999, height: 9999))
        png(a.compose(o, under: grey.makeImage()), "glass")
        a.perform(.clear); check("clear empties", c.page.items.isEmpty); a.perform(.undo); check("clear can be undone", c.page.items.count > 10)

        // Shortcuts
        func press(_ code: Int, _ f: NSEvent.ModifierFlags = []) -> Bool {
            ShortcutsTab.record(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code))!, st)
        }
        st.recording = .tool(.pen(.pen)); _ = press(12)
        check("rebinding works", st.s.keys["pen.pen"] == KeyCombo(12) && st.recording == nil)
        st.recording = .tool(.pen(.brush)); _ = press(12)
        check("a taken key moves over", st.s.keys["pen.brush"] == KeyCombo(12) && st.s.keys["pen.pen"] == nil)
        st.recording = .toggle; _ = press(12)
        check("on/off refuses a plain key", st.recording == .toggle && st.s.keys["toggle"] == Action.defaults["toggle"])
        _ = press(49, [.control, .shift]); check("on/off takes a combo", st.s.keys["toggle"]?.label == "⌃⇧Space")
        st.recording = .undo; _ = press(53); check("esc cancels", st.recording == nil && st.s.keys["undo"] != nil)
        st.recording = .undo; _ = press(51); check("delete clears", st.s.keys["undo"] == nil)
        st.s.keys = Action.defaults; st.keyNote = nil
        let back = try? JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(st.s))
        check("settings survive a round trip", back?.keys == st.s.keys && back?.tool == st.s.tool)

        looks(a)

        // The real windows, as the screen shows them
        a.setDrawing(true); st.select(.lasso); st.flyout = nil
        c.select(SmartLasso.doodle(at: CGPoint(x: 950, y: H - 260), in: c.page.items)); st.barPalette = true
        RunLoop.main.run(until: Date() + 0.7); live("live-selection"); live("live-sheet", only: o.panel); c.deselect()
        st.select(.pen(.pen)); st.flyout = .pens; RunLoop.main.run(until: Date() + 0.5); live("live-pens")
        st.flyout = nil; a.setBoard(true, full: true); RunLoop.main.run(until: Date() + 0.5); live("live-board"); a.setBoard(false)
        a.openSettings(); RunLoop.main.run(until: Date() + 0.5); live("live-settings"); a.settingsWindow?.close()
        for (n, tone) in [("thick-dark", 0.08), ("thick-light", 1.0)] {
            let page = QuietPanel(frame: a.strip.frame.insetBy(dx: -12, dy: -30), level: NSWindow.Level(rawValue: NSWindow.Level.ink.rawValue - 1))
            page.setFrame(NSRect(x: Stage.away, y: a.strip.frame.minY - 30, width: 420, height: a.strip.frame.height + 60), display: true)
            page.contentView = NSHostingView(rootView: VStack(alignment: .leading, spacing: 8) { ForEach(0..<40, id: \.self) { i in Text("Line \(i): words behind the glass, to show how its edge bends them round").font(.system(size: i % 4 == 0 ? 17 : 13)).foregroundStyle(tone > 0.5 ? .black : Color(white: 0.75)).fixedSize() } }.frame(width: 420, height: a.strip.frame.height + 60, alignment: .topLeading).background(Color(white: tone)))
            page.orderFrontRegardless(); o.panel.orderOut(nil); st.select(.pen(.pen)); st.flyout = .pens; settle(a.flyouts[.pens]); RunLoop.main.run(until: Date() + 0.4)
            live("glass-" + n); page.orderOut(nil); st.flyout = nil; o.panel.orderFrontRegardless(); RunLoop.main.run(until: Date() + 0.2)
        }
        for (n, v) in [("solid", Look(solid: 1)), ("clear", Look(style: .clear, dark: 0.2)), ("thick", Look(style: .thick))] {
            st.s.hubLook = v; st.flyout = .pens; RunLoop.main.run(until: Date() + 0.5); live("glass-" + n)
        }
        st.flyout = nil; st.s.hubLook = Look()

        controls(a)

        // Rapid on/off must settle in the right state
        for _ in 0..<7 { a.setDrawing(!st.drawing); RunLoop.main.run(until: Date() + 0.04) }
        RunLoop.main.run(until: Date() + 0.6)
        check("rapid toggling ends hidden", !st.drawing && !a.strip.isVisible && !o.panel.isVisible)
        for f in Flyout.allCases + Flyout.allCases { a.setDrawing(true); st.flyout = f; RunLoop.main.run(until: Date() + 0.03) }
        RunLoop.main.run(until: Date() + 0.5)
        check("flyout switching leaves exactly one open", a.flyouts.count == 1 && a.flyouts[.save]?.alphaValue == 1)
        a.setDrawing(false); RunLoop.main.run(until: Date() + 0.4)
        check("drawing returns after hiding", c.page.items.count > 10)
        a.setDrawing(true); RunLoop.main.run(until: Date() + 0.4)
        check("strip is back on screen", a.strip.isVisible && a.strip.frame.minX >= Stage.away && a.strip.alphaValue == 1)
        print(bad == 0 ? "ALL PASSED" : "\(bad) FAILED")
        fflush(stdout); exit(bad == 0 ? 0 : 1)
    }
}
#endif
