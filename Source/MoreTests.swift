#if SELFTEST
import AppKit
import SwiftUI

/// Checks for notes, laser, ruler, page pictures and drawings for each app.
extension SelfTest {
    static func text(_ i: Item?) -> String? { if case .text(let n, _)? = i?.kind { return n.text }; return nil }
    /// Where there is ink, in pixels.
    static func inked(_ i: CGImage) -> CGRect {
        let c = Texture.context(i.width, i.height); c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        let p = c.data!.bindMemory(to: UInt8.self, capacity: c.bytesPerRow * c.height); var x0 = i.width, x1 = -1, y0 = i.height, y1 = -1
        for y in 0..<c.height { for x in 0..<c.width where p[y * c.bytesPerRow + x * 4 + 3] > 90 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        return x1 < 0 ? .zero : CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    static func wordsTest(_ a: Conductor) {
        let c = fresh(a), st = a.state, front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func type(_ s: String) { c.note!.view.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
        st.select(.text); check("text has its own pointer", Pointer.current() == .iBeam)
        stroke(c, dot(CGPoint(x: 400, y: 600))); check("a tap opens a place to type", c.note != nil && st.typing && c.page.items.isEmpty)
        check("your app stays in front", NSWorkspace.shared.frontmostApplication?.processIdentifier == front && !NSApp.isActive && c.note!.panel.canBecomeKey)
        type("Hello Wacom\nsecond line, gjpq"); pump(0.05)
        let f = c.note!.panel.frame; check("the frame grows with the words", f.width > 180 && f.height > 60 && abs(f.maxY - (c.window!.frame.minY + c.note!.top.y + NoteEditor.pad)) < 0.5)
        // What is typed and what is kept must be in the same place
        let v = c.note!.view; v.insertionPointColor = .clear; v.setSelectedRange(NSRange(location: 0, length: 0))
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep)
        let k = CGFloat(rep.pixelsWide) / v.bounds.width, typed = inked(rep.cgImage!), topY = c.note!.top.y, leftX = c.note!.top.x
        live("note-typing", clear: false, near: CGPoint(x: 520, y: 560))
        stroke(c, dot(CGPoint(x: 900, y: 300)))
        check("tapping elsewhere keeps it and starts nothing new", c.note == nil && !st.typing && c.page.items.count == 1 && text(c.page.items[0]) == "Hello Wacom\nsecond line, gjpq")
        let s = c.inkScale, whole = inked(c.image!), h = CGFloat(c.image!.height)
        let was = CGRect(x: typed.minX / k + leftX, y: topY - typed.maxY / k, width: typed.width / k, height: typed.height / k), now = CGRect(x: whole.minX / s, y: (h - whole.maxY) / s, width: whole.width / s, height: whole.height / s)
        check("the words do not jump when you finish (\(String(format: "%.1f, %.1f", now.minX - was.minX, now.minY - was.minY)))", abs(now.minX - was.minX) <= 1 && abs(now.minY - was.minY) <= 1 && abs(now.width - was.width) <= 1.5 && abs(now.height - was.height) <= 1.5)
        check("all of it lies inside its bounds", c.page.items[0].bounds.contains(now))
        a.perform(.undo); check("one undo takes it out", c.page.items.isEmpty); a.perform(.redo); check("redo brings it back", c.page.items.count == 1)
        stroke(c, dot(CGPoint(x: 1000, y: 300))); a.perform(.undo); check("an empty note leaves nothing", c.note == nil)
        if c.page.items.isEmpty { a.perform(.redo) }

        // Changing it
        let old = c.page.items[0]; stroke(c, dot(CGPoint(x: 440, y: 600))); check("tapping words opens them again", c.note?.view.string.hasPrefix("Hello") == true && c.editing === old && inked(c.image!) == .zero)
        c.finishNote(); check("unchanged, it is left alone", c.page.items[0] === old && inked(c.image!).width > 100)
        stroke(c, dot(CGPoint(x: 440, y: 600))); st.setColour(RGB(0x2F62C9)); st.s.text.bold = true; st.nudgeSize(true); type("!"); c.finishNote()
        if case .text(let n, _) = c.page.items[0].kind { check("words, colour and size can all be changed", n.text.hasSuffix("!") && n.style.color == RGB(0x2F62C9) && n.style.bold && n.style.size == 28 && c.page.items[0].id == old.id) } else { check("words, colour and size can all be changed", false) }
        stroke(c, dot(CGPoint(x: 440, y: 600))); c.note!.view.selectAll(nil); c.note!.view.deleteBackward(nil); c.finishNote(); check("emptied, it goes", c.page.items.isEmpty); a.perform(.undo); check("and undo has it back", c.page.items.count == 1)

        // Lasso, erasers, recolour, size, copy
        st.select(.lasso); let mid = CGPoint(x: c.page.items[0].bounds.midX, y: c.page.items[0].bounds.midY)
        stroke(c, dot(mid)); check("the lasso picks words up", c.selection.count == 1 && st.selected == 1); pump(0.2); live("note-picked", clear: false, near: mid)
        st.setColour(RGB(0x5C8A4A)); check("and recolours them", c.page.items[0].color == RGB(0x5C8A4A))
        let g = CGPoint(x: c.pose.corners[2].x, y: c.pose.corners[2].y), w0 = c.page.items[0].bounds.width; stroke(c, [g, CGPoint(x: g.x + 60, y: g.y + 20), CGPoint(x: g.x + 120, y: g.y + 40)]); pump(0.6)
        check("and resizes them, still sharp", c.page.items[0].bounds.width > w0 * 1.3); let seen = c.image!; Pictures.forget(); c.rebuild(); check("same as a fresh redraw", drift(seen, c.image!) <= 3)
        a.perform(.copy); a.perform(.letGo); a.perform(.paste); check("copied words paste as words", c.page.items.count == 2 && text(c.page.items[1]) == text(c.page.items[0])); a.perform(.discard); a.perform(.letGo)
        let at = CGPoint(x: c.page.items[0].bounds.midX, y: c.page.items[0].bounds.midY)
        c.mouseDown(with: { let e = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: CGPoint(x: at.x + Stage.away, y: NSScreen.screens[0].frame.height - at.y), mouseButton: .left)!; e.setIntegerValueField(.mouseEventSubtype, value: 1); e.setIntegerValueField(.mouseEventClickState, value: 2); e.setDoubleValueField(.tabletEventPointPressure, value: 0.5); return NSEvent(cgEvent: e)! }())
        check("twice with the lasso opens them", c.note != nil && st.tool == .text); c.finishNote()
        st.select(.eraser(.precise)); stroke(c, [CGPoint(x: at.x, y: at.y + 80), CGPoint(x: at.x, y: at.y), CGPoint(x: at.x, y: at.y - 80)]) { _ in 1 }; check("part of them can be rubbed out", c.page.items.count == 1 && !c.page.items[0].cuts.isEmpty)
        st.select(.eraser(.stroke)); stroke(c, dot(CGPoint(x: c.page.items[0].bounds.minX + 14, y: at.y))); check("or all at once", c.page.items.isEmpty)

        // Zoomed, long lines, other letters, and the pen carrying on
        a.setBoard(true, full: true); c.look(Sight(zoom: 2, x: -300, y: -200)); pump(0.4); st.select(.text); st.s.text = TextSettings(); st.s.text.face = .serif
        stroke(c, dot(CGPoint(x: 1100, y: 600))); type("A long sentence that has to break before it runs off the screen. മലയാളം, 日本語, עברית"); st.select(.pen(.pen)); stroke(c, wave(300, 300, 100))
        check("starting to draw ends the note and still draws", c.note == nil && c.page.items.count == 2)
        if case .text(let n, let t) = c.page.items[0].kind { let b = c.page.items[0].bounds.applying(c.sight.t); check("on a zoomed board it keeps its size on screen and breaks in time (\(Int(b.maxX)))", n.style.size == 24 && abs(t.scale - 0.5) < 0.001 && b.maxX < 1470 && b.height > 60) }
        st.select(.text); stroke(c, dot(CGPoint(x: 1140, y: 598))); check("opened again at the size you see", c.note?.style.size == 24 && c.note?.style.face == .serif)
        let place = c.note!.top; check("and where you see it", place.distance(CGPoint(x: 1100, y: 600 + Note.line(st.s.text) / 2)) < 1.5); a.perform(.pageNew); check("turning the page keeps what was typed on its own page", c.note == nil && c.page.items.isEmpty && a.pages[a.overlays[0].name]!.boards[0].items.count == 2)
        a.perform(.pageBack); pump(0.4); c.look(Sight(zoom: 1, x: 0, y: 0)); pump(0.4); live("note-board")
        let d = Conductor.pdf([c.page.items], c.bounds.size, .dark, .plain); check("words stay words in the PDF", PDFWords.read(d).contains("long sentence"))
        Session.save(a.pages, boardOn: true, wait: true); let back = Session.load().pages[a.overlays[0].name]!.boards[0].items
        check("and survive a restart", text(back[0]) == text(c.page.items[0]) && back[0].bounds == c.page.items[0].bounds && back[0].color == c.page.items[0].color)
        done()
    }

    static func point(_ a: Conductor) {
        let c = fresh(a), st = a.state
        // Laser
        st.select(.laser); stroke(c, wave(300, 300, 50)); let undo = c.page.canUndo
        check("the laser lights up and leaves the page alone", c.laser.isLit && c.page.items.isEmpty && !undo && !st.canUndo); pump(0.1)
        c.mouseDown(with: event(.leftMouseDown, CGPoint(x: 500, y: 500), 0.5)); for i in 1...40 { c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 500 + CGFloat(i) * 6, y: 500 + sin(CGFloat(i) * 0.3) * 40), 0.5)); pump(0.008) }
        live("laser", clear: false, near: CGPoint(x: 620, y: 500)); let t = Date(); pump(1.6)
        check("held still, the tip stays lit", c.laser.isLit && c.laser.count <= 2); c.mouseUp(with: event(.leftMouseUp, CGPoint(x: 740, y: 500), 0)); let up = Date(); pump(3) { !c.laser.isLit }
        check("let go, it fades by itself (\(String(format: "%.2f", Date().timeIntervalSince(up))) s) and cleans up", !c.laser.isLit && Date().timeIntervalSince(up) < 1.8 && c.layer!.sublayers?.contains { $0.zPosition == 30 } != true); _ = t
        st.setColour(RGB(0x33DD66)); st.nudgeSize(true); check("its colour and size are its own", st.s.laser.color == RGB(0x33DD66) && st.s.laser.size > 9 && st.pen(.pen).color == PenSettings.standard(.pen).color && st.tool == .laser)
        var cost: [Double] = []; c.mouseDown(with: event(.leftMouseDown, CGPoint(x: 300, y: 300), 0.5)); for i in 1...200 { cost.append(ms { c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 300 + CGFloat(i % 50) * 9, y: 300 + CGFloat(i)), 0.5)) }) }; c.mouseUp(with: event(.leftMouseUp, CGPoint(x: 500, y: 500), 0)); cost.sort()
        check(String(format: "it is quick (%.2f ms a point, worst %.2f)", cost[100], cost[199]), cost[190] < 4)

        // Ruler
        a.perform(.ruler); pump(0.3); let r = a.ruler; check("the ruler appears in the middle", st.rulerOn && a.rulerPanel?.ignoresMouseEvents == true && abs(r.center.x - 735) < 1)
        r.center = CGPoint(x: 700, y: 450); a.placeRuler()
        st.select(.pen(.pen)); stroke(c, (0...30).map { CGPoint(x: 450 + CGFloat($0) * 15, y: 450 + Ruler.wide / 2 + 9 + sin(CGFloat($0)) * 6) }) { _ in 0.6 }
        func off(_ i: Item?) -> CGFloat { if case .ink(_, let s)? = i?.kind { let d = s.map { r.place($0.p).v }; return d.max()! - d.min()! }; return 99 }
        check("a line started beside it is dead straight", c.page.items.count == 1 && off(c.page.items.last) < 0.01)
        if case .ink(_, let s)? = c.page.items.last?.kind { let low = s.map { r.place($0.p).v - $0.r }.min()!; check("and runs along the edge, not under it (\(String(format: "%.1f", low - Ruler.wide / 2)))", low >= Ruler.wide / 2 - 0.01 && low < Ruler.wide / 2 + 3) }
        stroke(c, wave(300, 700, 200)); check("further away you draw freely", off(c.page.items.last) > 20)
        let n = c.page.items.count, was = a.rulerPanel!.frame.origin; stroke(c, [CGPoint(x: 700, y: 450), CGPoint(x: 730, y: 480), CGPoint(x: 760, y: 520)])
        check("by its middle it moves", r.center == CGPoint(x: 760, y: 520) && c.page.items.count == n && a.rulerPanel!.frame.origin == CGPoint(x: was.x + 60, y: was.y + 70) && !r.held)
        let e = CGPoint(x: 760 + 300, y: 520); stroke(c, (0...20).map { let t = CGFloat($0) / 20 * 0.79; return CGPoint(x: 760 + cos(t) * 300, y: 520 + sin(t) * 300) }); _ = e
        check("by its end it turns, and settles at 45° (\(r.degrees))", abs(r.angle - .pi / 4) < 0.0001 && r.center == CGPoint(x: 760, y: 520) && c.page.items.count == n)
        let q = { (u: CGFloat, v: CGFloat) in CGPoint(x: 760 + u * cos(r.angle) - v * sin(r.angle), y: 520 + u * sin(r.angle) + v * cos(r.angle)) }
        st.select(.shape(.arrow)); stroke(c, [q(-200, -36), q(0, -44), q(210, -30)]); if case .shape(_, _, let p1, let p2, _)? = c.page.items.last?.kind { check("lines and arrows follow it too", abs(atan2(p2.y - p1.y, p2.x - p1.x) - .pi / 4) < 0.0001) } else { check("lines and arrows follow it too", false) }
        st.select(.eraser(.precise)); stroke(c, [q(-250, -34), q(0, -50), q(260, -34)]) { _ in 1 }; check("and so does the eraser", c.page.items.count == n || c.page.items.last!.cuts.isEmpty == false)
        st.select(.pen(.pen)); pump(0.2); live("ruler"); live("ruler-near", clear: false, near: CGPoint(x: 760, y: 520))
        a.setDrawing(false); pump(0.3); check("it leaves with your drawing", a.rulerPanel == nil && c.ruler == nil); a.setDrawing(true); pump(0.3); check("and comes back with it, where it was", a.rulerPanel != nil && r.center == CGPoint(x: 760, y: 520) && r.degrees == 45)
        a.perform(.ruler); pump(0.2); check("its key puts it away", !st.rulerOn && a.rulerPanel == nil); let z = c.page.items.count; stroke(c, [CGPoint(x: 700, y: 450), CGPoint(x: 730, y: 480), CGPoint(x: 760, y: 520)]); check("then you draw there again", c.page.items.count == z + 1)

        // Pages at a glance
        a.setBoard(true, full: true); pump(0.3); for i in 0..<5 { if i > 0 { a.perform(.pageNew) }; st.setColour(st.s.palette[i]); stroke(c, ring(CGPoint(x: 700, y: 450), 80 + CGFloat(i) * 40, 80)); }
        a.perform(.overview); pump(2) { a.thumbs.images.count == 5 }; pump(0.35)
        check("every page has a picture", a.tray != nil && a.thumbs.images.count == 5 && st.order.count == 5); live("tray"); live("panel-tray", only: a.tray, clear: false)
        let keys = st.order; func click(_ i: Int) { let w = a.tray!, y = w.frame.height / 2, x = 6 + PageTray.cell * (CGFloat(i) + 0.5); drag(w, CGPoint(x: x, y: y), CGPoint(x: x, y: y), wait: 0.05) }
        var lost: [String] = []; for i in 0..<60 { let n = [0, 3, 1, 4, 2][i % 5]; click(n); pump(0.5) { st.page == n }; if st.page != n { lost.append("\(i):\(n) at \(st.page)\(c.isDrawing ? " drawing" : "")") } }
        check("no click is lost \(lost)", lost.isEmpty)
        lost = []; for i in 0..<40 { a.perform(.overview); pump(0.2); a.perform(.overview); pump(i % 2 == 0 ? 0.35 : 0.12); let n = [0, 3, 1, 4, 2][i % 5]; click(n); pump(0.5) { st.page == n }; if st.page != n { lost.append("\(i):\(n) at \(st.page)") } }
        check("nor the first one after it opens \(lost)", lost.isEmpty)
        click(1); pump(0.3); check("a click opens that page", st.page == 1 && c.page.key == keys[1])
        let x = 6 + PageTray.cell * 1.5; drag(a.tray!, CGPoint(x: x, y: 60), CGPoint(x: x + PageTray.cell * 2, y: 60), wait: 0.05); pump(0.3)
        check("dragging moves it, and you stay on it (\(st.order.map { keys.firstIndex(of: $0)! }))", st.order == [keys[0], keys[2], keys[3], keys[1], keys[4]] && st.page == 3 && c.page.key == keys[1])
        let drawn = a.thumbs.drawn; a.perform(.undo); pump(1) { a.thumbs.drawn > drawn }; pump(0.2); check("only a changed page is drawn again", a.thumbs.drawn == drawn + 1)
        a.perform(.pageDrop); pump(0.2); check("a deleted page goes from the row", st.order.count == 4 && !st.order.contains(keys[1])); a.perform(.pageNew); pump(2) { (a.tray?.frame.width ?? 0) > 780 }; check("a new one joins it", st.order.count == 5 && a.tray!.frame.width > 700)
        stroke(c, wave(500, 700, 100)); pump(0.3); check("it closes when you draw", a.tray == nil && !st.tray)
        for _ in 0..<16 { a.perform(.pageNew) }; a.perform(.overview); pump(0.6); check("many pages stay on the screen", a.tray!.frame.width <= 1470 - 170); live("tray-many"); a.setBoard(false); pump(0.3); check("and it goes with the board", a.tray == nil && !st.tray)
        for t in [Tool.shape(.arrow), .text, .laser] { st.select(t); st.flyout = .shapes; pump(0.05); settle(a.flyouts[.shapes]); pump(0.3); live("panel-shapes-\(t.title)", only: a.flyouts[.shapes], clear: false); st.flyout = nil; pump(0.2) }
        a.openSettings(); a.settingsWindow?.contentView = a.settingsPage(.extras); pump(0.5); live("page-extras", only: a.settingsWindow, clear: false); a.settingsWindow?.contentView = a.settingsPage(.keys); pump(0.4); live("page-keys", only: a.settingsWindow, clear: false); a.settingsWindow?.close()
        done()
    }

    static func apps(_ a: Conductor) {
        let c = fresh(a), st = a.state, name = a.overlays[0].name
        check("switched off to begin with", !st.s.perApp)
        a.came(forward: "app.one"); stroke(c, wave(300, 300, 100)); let shared = c.page; a.came(forward: "app.two"); check("then every app shares one drawing", c.page === shared)
        st.s.perApp = true; pump(0.1); check("switched on, this app starts clean", c.page !== shared && c.page.items.isEmpty && shared.items.count == 1)
        stroke(c, wave(300, 400, 100)); stroke(c, wave(300, 500, 100)); let two = c.page
        a.came(forward: "app.one"); check("another app has its own", c.page.items.isEmpty); stroke(c, wave(300, 600, 100)); let one = c.page
        a.came(forward: "app.two"); check("and each comes back", c.page === two && c.page.items.count == 2); a.perform(.undo); check("with its own undo", two.items.count == 1 && one.items.count == 1); a.perform(.redo)
        c.mouseDown(with: event(.leftMouseDown, CGPoint(x: 600, y: 600), 0.5)); c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 640, y: 600), 0.5)); a.came(forward: "app.one"); check("switching mid-stroke waits for the stroke", c.page === two)
        c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 700, y: 620), 0.5)); c.mouseUp(with: event(.leftMouseUp, CGPoint(x: 700, y: 620), 0)); check("which stays where it was drawn", c.page === one && two.items.count == 3 && one.items.count == 1)
        a.setBoard(true, full: true); let board = c.page; a.came(forward: "app.two"); check("the board is not changed by it", c.page === board); a.setBoard(false); check("under it the right drawing waits", c.page === two)
        a.came(forward: "app.never"); a.came(forward: "app.one")
        Session.save(a.pages, boardOn: false, wait: true); var s = Session.load().pages[name]!
        check("all are kept, and empty ones are not (\(s.apps.keys.sorted()))", s.glass.items.count == 1 && s.apps.mapValues(\.items.count) == ["app.one": 1, "app.two": 3] && s.apps["app.two"]!.canUndo)
        st.s.lightSave = true; a.saveSoon(); pump(1); Session.finish(); stroke(c, wave(300, 700, 100)); a.came(forward: "app.three"); stroke(c, wave(300, 700, 100)); pump(1.1); Session.finish(); s = Session.load().pages[name]!
        check("with the lighter autosave too (\(Session.lastFiles) files)", s.apps.mapValues(\.items.count) == ["app.one": 2, "app.two": 3, "app.three": 1] && s.glass.items.count == 1)
        st.s.perApp = false; pump(0.1); check("switched off, the shared drawing is back", c.page === shared && c.page.items.count == 1); st.s.perApp = true; pump(0.1); check("and on again, theirs are", c.page.items.count == 1 && c.page !== shared)
        var cost: [Double] = []; for i in 0..<20 { cost.append(ms { a.came(forward: i % 2 == 0 ? "app.one" : "app.two") }) }; cost.sort(); check(String(format: "switching apps takes %.1f ms", cost[10]), cost[10] < 30)
        done()
    }
}
enum PDFWords { static func read(_ d: Data) -> String { PDFKitText.read(d) } }
#endif
