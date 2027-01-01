import AppKit
import SwiftUI

extension SelfTest {
    /// The pointer, the simple strip, the tutorial and what goes with them.
    static func start(_ a: Conductor) {
        let c = fresh(a), st = a.state, w = a.strip!, m = StripMetrics(large: false)
        func tap(_ i: StripItem) { var y = m.pad; for g in StripMetrics.rows { for x in g { if x == i { let q = CGPoint(x: m.width / 2, y: w.frame.height - y - m.cell / 2); drag(w, q, q); pump(0.25); return }; y += m.cell }; y += m.gap }; check("\(i) is on the strip", false) }
        func keys(_ x: Action) -> Bool { HotKeys.shared.wanted.contains(x) }
        func rest(_ c: CanvasView, _ p: [CGPoint]) {
            c.mouseDown(with: event(.leftMouseDown, p[0], 0.5, pen: true)); for q in p.dropFirst() { c.mouseDragged(with: event(.leftMouseDragged, q, 0.5, pen: true)) }
            pump(0.8); c.mouseUp(with: event(.leftMouseUp, p.last!, 0, pen: true))
        }
        // Pointer
        st.s.mouseDraws = true; a.routePointer(); pump(0.2)
        check("the sheet takes the mouse while drawing", !a.overlays[0].panel.ignoresMouseEvents && c.mouseMayDraw())
        tap(.act(.point)); live("start-pointer", only: w, clear: false)
        check("the arrow gives the mouse back to your apps", st.pointing && a.overlays[0].panel.ignoresMouseEvents && !c.mouseMayDraw() && st.drawing)
        check("and the letters too", !keys(.undo) && !keys(.tool(.lasso)) && keys(.point) && keys(.toggle))
        check("the note says so (\(a.noteBar != nil))", a.noteBar != nil)
        tap(.flyout(.pens)); check("a tool draws again", !st.pointing && !a.overlays[0].panel.ignoresMouseEvents && keys(.undo)); st.flyout = nil
        a.perform(.point); pump(0.1); a.perform(.point); pump(0.2); check("its key goes there and back", !st.pointing)
        a.perform(.point); pump(0.1); a.setDrawing(false); a.setDrawing(true); pump(0.3); check("turning Mashi on always starts with drawing", !st.pointing)
        a.setBoard(true, full: true); pump(0.4); a.perform(.point); pump(0.1); check("not under a full board", !st.pointing); a.setBoard(false); pump(0.4)
        // Simple
        let tall = w.frame.height; st.s.simple = true; pump(0.4); live("start-simple", only: w, clear: false)
        check("the simple strip is shorter (\(Int(tall)) to \(Int(w.frame.height)))", w.frame.height < tall * 0.65 && w.frame.height == m.height)
        check("keys of what it hides rest", !keys(.tool(.lasso)) && !keys(.clear) && !keys(.tool(.shape(.arrow))) && keys(.tool(.pen(.pen))) && keys(.tool(.pen(.highlighter))) && keys(.undo))
        tap(.act(.tool(.pen(.highlighter)))); check("the highlighter has its own button", st.tool == .pen(.highlighter)); live("start-highlighter", only: w, clear: false)
        tap(.flyout(.pens)); check("and Pens still gives the pen", st.tool == .pen(.pen)); st.flyout = nil
        tap(.act(.more)); check("the dots bring everything (\(Int(w.frame.height)))", st.moreOpen && w.frame.height > tall && keys(.tool(.lasso))); live("start-more", only: w, clear: false)
        tap(.act(.tool(.lasso))); tap(.act(.more)); check("and take it away, with a pen in hand", st.compact && st.tool == .pen(.pen) && !keys(.tool(.lasso)))
        for u in Setup.allCases { u.apply(to: &st.s); pump(0.3); tap(.act(.tool(u.extra))); check("\(u.title) has \(u.extra.title)", st.tool == u.extra); live("start-" + u.rawValue, only: w, clear: false) }
        // Hints
        st.s.hinted = []; for _ in 0..<2 { tap(.act(.undo)) }
        c.page.items = []; st.s.simple = false; pump(0.4); for i in 0..<2 { tap(.act(.tool(.lasso))); if i == 0 { check("no tip at the second click", a.tip == nil) } }
        check("a tip at the third (\(a.tip ?? "none"))", a.tip?.contains("Lasso") == true); live("start-tip", only: a.noteBar, clear: false)
        a.tip = nil; tap(.act(.tool(.lasso))); check("and never again", a.tip == nil)
        for p in StripPosition.allCases { st.s.position = p; st.s.simple = true; pump(0.3); st.flyout = .pens; pump(0.5); let n = a.noteBar?.frame ?? .zero, f = a.flyouts[.pens]!.frame
            check("the note lies over nothing, \(p)", !n.intersects(f) && !n.intersects(w.frame)); st.flyout = nil; pump(0.3) }
        st.s.position = .middle; st.suggestions = false; pump(0.3); check("one switch turns the words off", a.noteBar == nil && !st.suggestions)
        st.s.hinted = []; for _ in 0..<4 { tap(.act(.point)) }; check("and the tips, and the pointer's words", a.tip == nil && a.noteBar == nil)
        st.pointing = false; st.suggestions = true; pump(0.3); check("and on again", a.noteBar != nil)
        // Tutorial
        st.s.snapShapes = false; st.s.keys = Action.defaults; a.startTour(); pump(0.5); let t = Tour.shared; live("tour-1", only: a.help, clear: false)
        check("the tutorial opens", t.step == .write && a.help != nil && st.s.welcomed)
        stroke(c, (0..<40).map { CGPoint(x: 400 + Double($0) * 4, y: 400) }); pump(0.3); check("writing takes it on", t.step == .circle); live("tour-2", only: a.help, clear: false)
        stroke(c, (0..<40).map { CGPoint(x: 400 + Double($0) * 4, y: 440) }); pump(0.2); check("a plain line does not", t.step == .circle)
        rest(c, (0..<70).map { let r = Double($0) / 66 * 2 * .pi; return CGPoint(x: 700 + 90 * cos(r), y: 500 + 84 * sin(r)) }); pump(0.2); check("a circle held still does", t.step == .hide); live("tour-3", only: a.help, clear: false)
        a.perform(.toggle); pump(0.4); check("hiding too, and the words stay", t.step == .back && a.help?.isVisible == true && !st.drawing); live("tour-4", only: a.help, clear: false)
        a.perform(.toggle); pump(0.4); check("and it ends", t.step == .done); live("tour-5", only: a.help, clear: false)
        a.closeHelp(); pump(0.4); check("closed", a.help == nil && t.step == nil)
        a.welcome(choose: true); pump(0.5); live("welcome", only: a.help, clear: false); a.welcome(choose: false); pump(0.5); live("welcome-short", only: a.help, clear: false); a.closeHelp()
        // Settings
        check("search finds (\(SettingsView.found("glass").map(\.name)))", SettingsView.found("glass").first?.deep == true && SettingsView.found("lasso").first?.tab == .shortcuts && SettingsView.found("zzz").isEmpty && !SettingsView.found("pen").contains { $0.name == "Open at login" })
        a.openSettings(); a.settingsWindow?.contentView = a.settingsPage(.general); pump(0.5); live("start-general", only: a.settingsWindow, clear: false)
        st.advanced = true; pump(0.5); live("start-advanced", only: a.settingsWindow, clear: false); st.advanced = false
        let v = FirstClickHost(rootView: SettingsView(tab: .general, find: "pen").environmentObject(st)); v.sizingOptions = []; a.settingsWindow?.contentView = v; pump(0.5); live("start-search", only: a.settingsWindow, clear: false)
        var old = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as! [String: Any]
        for k in ["simple", "setup", "welcomed", "hints", "hinted", "onNote"] { old[k] = nil }; old["keysFor"] = 15; var k = old["keys"] as! [String: Any]; k["point"] = nil; old["keys"] = k
        let r = Settings.read(try! JSONSerialization.data(withJSONObject: old)); check("settings from 1.6.1 open with the full strip and a key for the pointer", r?.simple == false && r?.keys["point"] != nil)
        done()
    }
    /// A rough shape, held still, becomes a clean one drawn by the same pen.
    static func tidy(_ a: Conductor) {
        let c = fresh(a), st = a.state; st.s.snapShapes = true
        func rest(_ p: [CGPoint], _ press: Double = 0.5, then q: CGPoint? = nil) {
            c.mouseDown(with: event(.leftMouseDown, p[0], press)); for q in p.dropFirst() { c.mouseDragged(with: event(.leftMouseDragged, q, press)) }; pump(0.6)
            if let q { c.mouseDragged(with: event(.leftMouseDragged, q, press)) }; c.mouseUp(with: event(.leftMouseUp, q ?? p.last!, 0))
        }
        func along(_ v: [CGPoint]) -> [CGPoint] { zip(v, v.dropFirst()).flatMap { a, b in (0..<24).map { i in let t = Double(i) / 24; return CGPoint(x: a.x + (b.x - a.x) * t + sin(Double(i) * 0.9) * 1.5, y: a.y + (b.y - a.y) * t + cos(Double(i) * 0.7) * 1.5) } } + [v.last!] }
        func round(_ x: Double, _ y: Double, _ part: Double = 1) -> [CGPoint] { (0..<70).map { let r = Double($0) / 69 * 2 * .pi * 0.98 * part; return CGPoint(x: x + 62 * cos(r) + sin(r * 5) * 2, y: y + 60 * sin(r)) } }
        /// How much ink there is where there is any, and how uneven it is: grain shows as unevenness.
        func look(_ r: CGRect) -> (ink: Double, grain: Double) {
            let k = c.inkScale, b = NSBitmapImageRep(cgImage: c.image!.cropping(to: CGRect(x: r.minX * k, y: (c.bounds.height - r.maxY) * k, width: r.width * k, height: r.height * k))!); var v: [Double] = []
            for y in 0..<b.pixelsHigh { for x in 0..<b.pixelsWide { let a = b.colorAt(x: x, y: y)!.alphaComponent; if a > 0.02 { v.append(a) } } }
            let m = v.reduce(0, +) / Double(max(1, v.count)); return (m, (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(max(1, v.count))).squareRoot())
        }
        var grainy = PenSettings.standard(.pen); grainy.texture = 0.6
        for (row, (name, k, v)) in [("pencil", PenKind.pencil, PenSettings.standard(.pencil)), ("brush", .brush, .standard(.brush)), ("highlighter", .highlighter, .standard(.highlighter)), ("pen with grain", .pen, grainy), ("pen", .pen, .standard(.pen))].enumerated() {
            st.s.pens[k.rawValue] = v; st.select(.pen(k)); let y = 130.0 + Double(row) * 165, n = c.page.items.count
            st.s.snapShapes = false; rest(round(110, y)); st.s.snapShapes = true
            rest(round(290, y)); rest(along([CGPoint(x: 400, y: y - 55), CGPoint(x: 540, y: y - 55), CGPoint(x: 540, y: y + 55), CGPoint(x: 400, y: y + 55), CGPoint(x: 400, y: y - 52)]))
            rest(along([CGPoint(x: 600, y: y + 55), CGPoint(x: 760, y: y + 55), CGPoint(x: 680, y: y - 55), CGPoint(x: 602, y: y + 53)])); rest(along([CGPoint(x: 810, y: y + 30), CGPoint(x: 960, y: y - 30)]))
            rest(along([CGPoint(x: 1010, y: y + 40), CGPoint(x: 1150, y: y - 20), CGPoint(x: 1108, y: y - 30), CGPoint(x: 1143, y: y - 18), CGPoint(x: 1124, y: y + 22)])); rest(along([CGPoint(x: 1200, y: y), CGPoint(x: 1300, y: y)]), then: CGPoint(x: 1320, y: y + 50))
            let i = Array(c.page.items.dropFirst(n)); check("\(name): seven drawn (\(i.count))", i.count == 7); guard i.count == 7, case .ink(let was, let s0) = i[0].kind else { check("\(name): the rough one is ink", false); continue }
            let r0 = s0.map(\.r).reduce(0, +) / CGFloat(s0.count), a0 = s0.map(\.a).reduce(0, +) / CGFloat(s0.count); var odd: [String] = []
            for (what, x) in zip(["circle", "box", "triangle", "line", "arrow", "line moved on"], i.dropFirst()) {
                switch x.kind {
                case .ink(let q, let s): if name == "pen" || q.texture != was.texture || q.opacity != was.opacity || "\(q.nib)" != "\(was.nib)" || q.color != was.color || abs(s[0].r - r0) > r0 * 0.12 || abs(s[0].a - a0) > 0.06 || Set(s.map { ($0.r * 1000).rounded() }).count > 1 { odd.append(what) }
                case .shape(let q, let z, _, _, _): if name != "pen" || abs(z.size / 2 - r0) > r0 * 0.12 || "\(q)" == "star" { odd.append(what) }
                default: odd.append(what) }
            }
            check("\(name): each clean shape keeps its pen \(odd)", odd.isEmpty)
            let rough = look(i[0].bounds), clean = look(i[1].bounds)
            check(String(format: "\(name): as strong and as grainy as before (%.2f %.2f, was %.2f %.2f)", clean.ink, clean.grain, rough.ink, rough.grain), abs(clean.ink - rough.ink) < 0.07 && abs(clean.grain - rough.grain) < 0.06)
            check("\(name): the circle is whole", trace(i[1], CGPoint(x: 290, y: y), 61))
        }
        png(c.image, "tidy")
        // What is done with ink afterwards
        let n = c.page.items.count; c.undo(); check("one undo takes one shape", c.page.items.count == n - 1); c.redo(); check("and brings it back", c.page.items.count == n)
        st.s.eraser.size = 20; st.select(.eraser(.precise)); stroke(c, [CGPoint(x: 290, y: 60), CGPoint(x: 290, y: 75), CGPoint(x: 290, y: 90)]) { _ in 1 }; pump(0.2); check("the eraser cuts it like any stroke (\(c.page.items.count))", alpha(c, CGPoint(x: 290, y: 70)) < 0.05 && alpha(c, CGPoint(x: 228, y: 130)) + alpha(c, CGPoint(x: 228, y: 131)) + alpha(c, CGPoint(x: 229, y: 130)) > 0.1)
        c.clearAll(); a.setBoard(true, full: true); pump(0.5); c.look(Sight().zoomed(to: 2, at: CGPoint(x: 700, y: 450))); pump(0.4); st.select(.pen(.pencil)); rest(round(600, 400)); if case .ink(let q, let s)? = c.page.items.first?.kind { check(String(format: "drawn on a zoomed page it is half the size (%.2f)", s[0].r), abs(s[0].r - 0.83) < 0.06 && q.texture == 0.7 && s.count > 100) } else { check("ink on a zoomed page", false) }
        done()
    }
    private static func trace(_ i: Item, _ m: CGPoint, _ r: CGFloat) -> Bool { let p = i.trace.points; return p.count > 40 && p.allSatisfy { abs(hypot($0.x - m.x, $0.y - m.y) - r) < 5 } && p.first!.distance(p.last!) < 1.5 }
}
