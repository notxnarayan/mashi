#if SELFTEST
import AppKit
import PDFKit
import SwiftUI

/// Checks for what 1.3 adds.
extension SelfTest {
    static func fresh(_ a: Conductor) -> CanvasView { a.state.s = .tablet; a.state.s.launchedBefore = true; a.state.s.mouseDraws = false; a.state.s.mouseChosen = true; a.setDrawing(true); pump(0.3); return a.overlays[0].canvas }
    static func done() -> Never { print(bad == 0 ? "ALL PASSED" : "\(bad) FAILED"); fflush(stdout); exit(bad == 0 ? 0 : 1) }
    static func dot(_ p: CGPoint) -> [CGPoint] { [p, CGPoint(x: p.x + 0.5, y: p.y)] }
    static func box(_ i: [Item]) -> CGRect { i.reduce(CGRect.null) { $0.union($1.bounds) } }

    // MARK: Pages, looking around, pictures, PDF
    static func board(_ a: Conductor) {
        let c = fresh(a), st = a.state, o = a.overlays[0]
        check("no page controls without the board", a.pager == nil)
        stroke(c, wave(300, 300, 200)); let glass = c.page
        a.perform(.pageNext); check("page keys do nothing over your apps", c.page === glass)
        a.setBoard(true, full: true); pump(0.35)
        check("page controls come with the board", a.pager?.alphaValue == 1 && st.pageCount == 1)
        stroke(c, wave(300, 300, 200)); a.perform(.pageNew); pump(0.3)
        check("a new page is empty and shown", c.page.items.isEmpty && st.page == 1 && st.pageCount == 2)
        stroke(c, wave(300, 300, 200)); stroke(c, wave(300, 400, 200)); a.perform(.pageNew); stroke(c, wave(300, 500, 100))
        a.perform(.pageBack); check("back shows page two", c.page.items.count == 2 && st.page == 1)
        a.perform(.pageBack); a.perform(.pageBack); check("stops at the first", st.page == 0 && c.page.items.count == 1)
        a.perform(.pageNext); a.perform(.pageDrop); check("deleting a page removes it", st.pageCount == 2 && c.page.items.count == 1)
        a.perform(.undo); check("undo brings the page back, whole", st.pageCount == 3 && st.page == 1 && c.page.items.count == 2)
        a.perform(.undo); check("undo after that is the page's own", c.page.items.count == 1); a.perform(.redo)
        a.perform(.pageDrop); stroke(c, wave(300, 600, 60)); let n = c.page.items.count
        a.perform(.undo); check("once you draw, undo is about drawing again", st.pageCount == 2 && c.page.items.count == n - 1)
        a.setBoard(false); pump(0.3); check("over your apps nothing changed, controls gone", c.page === glass && glass.items.count == 1 && a.pager == nil)
        a.setBoard(true, full: true); pump(0.2); check("the board opens where it was", st.pageCount == 2)

        // Looking around
        a.perform(.pageNew); a.perform(.clear); st.select(.pen(.pen))
        stroke(c, ring(CGPoint(x: 700, y: 450), 60, 60)); let r0 = box(c.page.items)
        c.look(Sight(zoom: 1, x: 100, y: 50)); pump(0.3)
        check("moving the board moves what you see", alpha(c, CGPoint(x: 860, y: 500)) > 0.5 && alpha(c, CGPoint(x: 760, y: 450)) < 0.1)
        stroke(c, ring(CGPoint(x: 800, y: 500), 30, 30))
        let r1 = c.page.items.last!.bounds
        check("ink lands under the pen on a moved board", abs(r1.midX - 700) < 1 && abs(r1.midY - 450) < 1)
        c.look(Sight().zoomed(to: 2, at: CGPoint(x: 700, y: 450))); pump(0.5)
        check("zoom keeps the spot under the pointer", alpha(c, CGPoint(x: 820, y: 450)) > 0.5)
        stroke(c, [CGPoint(x: 700, y: 450), CGPoint(x: 750, y: 450), CGPoint(x: 800, y: 450)]) { _ in 1 }
        let l = c.page.items.last!
        check("a stroke at 200% is half as big on the page", abs(l.bounds.width - 54) < 5 && l.trace.reach < 2)
        check("and shows where it was drawn", alpha(c, CGPoint(x: 750, y: 450)) > 0.9)
        let seen = c.image!; Pictures.forget(); c.rebuild(); check("zoomed page equals a fresh redraw", drift(seen, c.image!) <= 3)
        // Fractional zoom and offset
        c.look(Sight(zoom: 1.37, x: -211.3, y: 97.7)); pump(0.5); let odd = c.image!; Pictures.forget(); c.rebuild(); check("so does an odd zoom", drift(odd, c.image!) <= 3)
        // Erase, lasso and undo while zoomed
        st.select(.eraser(.precise)); let e = CGPoint(x: 700, y: 450).applying(c.sight.t)
        let was = c.page.items.count; stroke(c, [CGPoint(x: e.x + 40, y: e.y + 40), CGPoint(x: e.x + 40, y: e.y), CGPoint(x: e.x + 40, y: e.y - 40)]) { _ in 1 }
        check("erasing works while zoomed", alpha(c, CGPoint(x: e.x + 40, y: e.y)) < 0.05); a.perform(.undo); check("undo too", c.page.items.count == was)
        st.select(.lasso); stroke(c, dot(CGPoint(x: 760, y: 450).applying(c.sight.t)))
        check("a tap finds the doodle while zoomed (\(c.selection.count))", !c.selection.isEmpty)
        let before = box(c.picked), g = c.seen.center
        stroke(c, [g, CGPoint(x: g.x + 50, y: g.y), CGPoint(x: g.x + 137, y: g.y)]); pump(0.2)
        check("dragging it follows the pen exactly", abs((box(c.picked).midX - before.midX) * c.sight.zoom - 137) < 1)
        let moved = c.image!; Pictures.forget(); c.rebuild(); check("and it is left sharp", drift(moved, c.image!) <= 3)
        c.deselect(); a.perform(.zoomFit); pump(0.5); check("back to actual size", c.sight.isHome && st.zoom == 1)
        c.look(Sight(zoom: 0.4, x: 0, y: 0)); pump(0.2); st.select(.pen(.pen)); stroke(c, wave(1200, 700, 150)); c.glide(to: Sight()); pump(0.4)
        a.perform(.zoomFit); pump(0.5); let all = box(c.page.items).applying(c.sight.t)
        check("again shows everything", c.bounds.contains(all))
        a.perform(.zoomIn); pump(0.4); check("zoom steps (\(st.zoom))", [0.5, 0.75, 1].contains(st.zoom)); _ = r0
        a.perform(.hand); stroke(c, [CGPoint(x: 400, y: 400), CGPoint(x: 450, y: 420), CGPoint(x: 500, y: 430)]); let count = c.page.items.count
        check("move board: one drag moves, then the pen is back", c.hand == .away && c.page.items.count == count)
        a.key(.hand, down: true); let s0 = c.sight; stroke(c, [CGPoint(x: 400, y: 400), CGPoint(x: 450, y: 420), CGPoint(x: 500, y: 430)]); a.key(.hand, down: false)
        check("holding its key moves the board", abs(c.sight.x - s0.x - 100) < 1 && c.page.items.count == count && c.hand == .away)
        // How long a step takes on a full page
        a.perform(.pageNew); busy(c, st); var cost: [Double] = []
        for i in 0..<30 { cost.append(ms { c.look(Sight(zoom: 1, x: CGFloat(i) * 7, y: 0)); c.displayIfNeeded() }) }
        var zoomCost: [Double] = []
        for i in 0..<30 { zoomCost.append(ms { c.look(Sight(zoom: 1 + CGFloat(i) * 0.02, x: 0, y: 0)); c.displayIfNeeded() }) }
        cost.sort(); zoomCost.sort(); print(String(format: "     68 strokes: moving %.1f ms a step (worst %.1f), zooming %.1f ms (worst %.1f)", cost[15], cost[29], zoomCost[15], zoomCost[29]))
        check("moving and zooming stay smooth", cost[15] < 17 && zoomCost[15] < 25)
        let end = Date(); c.look(Sight(zoom: 1.7, x: 0, y: 0)); let old = c.image!; pump(3) { c.image! !== old }
        print("     sharp again", Int(Date().timeIntervalSince(end) * 1000), "ms after stopping")
        let sharp = c.image!; Pictures.forget(); c.rebuild(); check("a full page is sharp and right after zooming", drift(sharp, c.image!) <= 3)
        c.look(Sight(zoom: 2.2, x: 0, y: 0)); stroke(c, wave(300, 300, 200)); let quick = c.image!; Pictures.forget(); c.rebuild(); check("so is one drawn on while still zooming", drift(quick, c.image!) <= 3); a.perform(.undo)
        c.look(Sight()); pump(1)

        // Pictures in and out
        a.perform(.pageNew); st.select(.pen(.brush)); stroke(c, wave(500, 450, 200)); st.select(.lasso); stroke(c, dot(CGPoint(x: 550, y: 450 + 0)))
        c.select([c.page.items[0].id]); a.perform(.copy)
        let png = Stage.clipboard.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) }
        check("copy makes a see-through picture", png != nil && png!.hasAlpha && png!.colorAt(x: 1, y: 1)!.alphaComponent == 0 && png!.pixelsWide > 380)
        c.deselect(); st.select(.pen(.brush)); a.perform(.paste)
        check("pasting brings ink back as ink, selected", c.page.items.count == 2 && c.selection == [c.page.items[1].id] && c.page.items[1].id != c.page.items[0].id && st.tool == .lasso)
        a.perform(.letGo); pump(0.1); check("then your pen is back", st.tool == .pen(.brush))
        let big = Texture.context(800, 500); big.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1)); big.fill(CGRect(x: 0, y: 0, width: 800, height: 500)); big.setFillColor(.white); big.fill(CGRect(x: 60, y: 60, width: 200, height: 120))
        Stage.clipboard.clearContents(); Stage.clipboard.setData(NSBitmapImageRep(cgImage: big.makeImage()!).representation(using: .png, properties: [:])!, forType: .png)
        a.perform(.paste); check("a picture from elsewhere comes in", { if case .photo = c.page.items.last!.kind { return true }; return false }() && c.selection.count == 1)
        a.perform(.letGo); pump(0.1); a.perform(.undo); check("one undo takes it out again", c.page.items.count == 2)
        a.setBoard(false); let away = c.page.items.count; a.setBoard(true, full: true)
        a.land(big.makeImage()!, CGRect(x: 500, y: 200, width: 400, height: 250), on: o)
        check("a screenshot opens the board and lands where it was", st.boardOn && c.page.items.last!.bounds.insetBy(dx: 1, dy: 1) == CGRect(x: 500, y: 200, width: 400, height: 250) && glass.items.count == away)
        live("live-photo"); let photo = c.page.items.last!
        a.perform(.letGo); pump(0.1); st.select(.eraser(.precise)); stroke(c, wave(520, 320, 200, 0)) { _ in 1 }
        check("a picture can be rubbed out in part", c.page.items.contains { $0.id == photo.id && !$0.cuts.isEmpty } && alpha(c, CGPoint(x: 600, y: 320)) < 0.05 && alpha(c, CGPoint(x: 600, y: 400)) > 0.9)
        st.select(.pen(.pen)); stroke(c, ring(CGPoint(x: 800, y: 260), 20, 20)); st.select(.lasso); stroke(c, ring(CGPoint(x: 800, y: 260), 34, 34))
        check("circling a note on a picture takes the note, not the picture", c.selection == [c.page.items.last!.id]); a.perform(.letGo)

        // Choosing part of the screen, without capturing anything
        var got: CGRect?? = nil
        let pick = RegionPicker(on: NSScreen.screens[0]) { got = $0 }; pump(0.25)
        drag(pick.panel, CGPoint(x: 300, y: 300), CGPoint(x: 700, y: 520), wait: 0.05)
        check("dragging picks that part of the screen", got == .some(CGRect(x: 300, y: 300, width: 400, height: 220)))
        got = nil; let two = RegionPicker(on: NSScreen.screens[0]) { got = $0 }; pump(0.2); drag(two.panel, CGPoint(x: 300, y: 300), CGPoint(x: 300, y: 300), wait: 0.05); check("a tap cancels", got == .some(nil))
        let three = RegionPicker(on: NSScreen.screens[0]) { _ in }; pump(0.2); let v = three.view
        v.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 400, y: 300), modifierFlags: [], timestamp: 0, windowNumber: three.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        v.mouseDragged(with: NSEvent.mouseEvent(with: .leftMouseDragged, location: CGPoint(x: 900, y: 600), modifierFlags: [], timestamp: 0, windowNumber: three.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        shot(v, "picker"); three.close(nil)

        // PDF of every page with something on it
        let sheets = a.pages[o.name]!.boards.map(\.items).filter { !$0.isEmpty }
        let t = Date(), d = Conductor.pdf(sheets, c.bounds.size, .dark, .dots); try? d.write(to: out.appendingPathComponent("board.pdf"))
        let doc = PDFDocument(data: d)
        check("PDF has every page (\(doc?.pageCount ?? 0)), \(d.count / 1024) KB in \(Int(Date().timeIntervalSince(t) * 1000)) ms", doc?.pageCount == sheets.count)
        for i in 0..<min(8, doc?.pageCount ?? 0) { let p = doc!.page(at: i)!, r = p.bounds(for: .mediaBox); png_(p.thumbnail(of: CGSize(width: r.width * 1.0, height: r.height * 1.0), for: .mediaBox), "pdf-\(i)") }
        a.perform(.pdf); pump(8) { (try? FileManager.default.contentsOfDirectory(atPath: out.path))?.contains { $0.hasPrefix("Board ") && $0.hasSuffix(".pdf") } == true }
        check("Save PDF writes the file", (try? FileManager.default.contentsOfDirectory(atPath: out.path))?.contains { $0.hasPrefix("Board ") && $0.hasSuffix(".pdf") } == true)
        a.save(withScreen: false); check("Save image writes the file", (try? FileManager.default.contentsOfDirectory(atPath: out.path))?.contains { $0.hasPrefix("Drawing ") } == true)
        // Looks
        for p in [BoardPattern.dots, .grid, .lines] { st.s.boardPattern = p; pump(0.1); c.look(Sight(zoom: 1.6, x: 40.5, y: -30)); pump(0.5); live("board-\(p.rawValue)") }
        c.look(Sight()); pump(0.4)
        done()
    }
    static func png_(_ i: NSImage, _ n: String) { png(i.cgImage(forProposedRect: nil, context: nil, hints: nil), n) }

    // MARK: What is on disk
    static func disk(_ a: Conductor) {
        let c = fresh(a), st = a.state
        func again() -> (pages: [String: Sheets], boardOn: Bool) { Session.finish(); return Session.load() }
        let name = a.overlays[0].name
        a.setBoard(true, full: true); stroke(c, wave(300, 300, 200)); a.perform(.pageNew); stroke(c, wave(300, 400, 200)); stroke(c, wave(300, 500, 200)); a.perform(.undo)
        c.look(Sight(zoom: 1.5, x: 10, y: 20)); a.perform(.pageNew)
        let i = Texture.context(300, 200); i.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); i.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        a.bring([Item(.photo(Photo(i.makeImage()!), CGRect(x: 100, y: 100, width: 150, height: 100), CGAffineTransform(rotationAngle: 0.1)))], to: c); a.perform(.letGo); a.perform(.pageBack)
        Session.save(a.pages, boardOn: true, wait: true)
        var s = again().pages[name]!
        check("every page comes back, on the one you left", s.boards.count == 3 && s.at == 1 && s.boards.map(\.items.count) == [1, 1, 1])
        check("with its history and where you were looking", s.boards[1].canRedo && s.boards[1].sight.zoom == 1.5 && s.boards.allSatisfy(\.moves) && !s.glass.moves)
        if case .photo(let p, let r, let t) = s.boards[2].items[0].kind { check("and its pictures", p.image.width == 300 && r.width == 150 && abs(t.b - sin(0.1)) < 1e-9) } else { check("and its pictures", false) }
        // A file from 1.2
        if let old = ProcessInfo.processInfo.environment["MASHI_OLD"] {
            try? FileManager.default.removeItem(at: Session.url); try! FileManager.default.copyItem(atPath: old, toPath: Session.url.path)
            let l = Session.load(); print("     from 1.2:", l.pages.mapValues { "\($0.glass.items.count) over apps, \($0.boards.map(\.items.count)) board, undo \($0.glass.canUndo)" })
            check("a session from 1.2 opens", !l.pages.isEmpty && FileManager.default.fileExists(atPath: Session.url.path) && l.pages.values.allSatisfy { $0.boards.count == 1 })
        }
        // Lighter autosave
        Session.save(a.pages, boardOn: true, wait: true); let whole = Session.lastBytes
        st.s.lightSave = true; a.perform(.pageNext); a.perform(.pageBack); busy(c, st); a.saveSoon(); pump(1.2); Session.finish()
        Session.save(a.pages, boardOn: true, wait: true); let full = Session.lastBytes
        a.perform(.pageBack); stroke(c, wave(500, 600, 100)); pump(1.2); Session.finish()
        print("     whole file \(full / 1024) KB (was \(whole / 1024)), lighter autosave of one small page \(Session.lastBytes / 1024) KB in \(Session.lastFiles) files")
        check("only the changed page is written", Session.lastFiles <= 3 && Session.lastBytes < full / 5)
        s = again().pages[name]!      // as if it had stopped without quitting
        check("nothing is lost if it stops there", s.boards[0].items.count == c.page.items.count && s.boards[1].items.count == a.pages[name]!.boards[1].items.count && s.at == 0)
        check("and undo still goes back", s.boards[0].canUndo && { s.boards[0].undo(); return s.boards[0].items.count == c.page.items.count - 1 }())
        a.perform(.pageNew); stroke(c, wave(500, 300, 100)); a.perform(.pageNext); a.perform(.pageDrop); pump(1.2); Session.finish(); s = again().pages[name]!
        check("added and deleted pages too (\(s.boards.map(\.items.count)))", s.boards.map(\.key) == a.pages[name]!.boards.map(\.key) && s.boards.map(\.items.count) == a.pages[name]!.boards.map(\.items.count))
        Session.save(a.pages, boardOn: true, wait: true)
        check("quitting writes it whole and tidies up", !FileManager.default.fileExists(atPath: Session.recent.path) && again().pages[name]!.boards.map(\.items.count) == a.pages[name]!.boards.map(\.items.count))
        // Left-overs from an older writing must never win
        st.s.lightSave = true; stroke(c, wave(500, 350, 100)); pump(1.2); Session.finish()
        let keep = Session.recent.appendingPathExtension("copy"); try? FileManager.default.copyItem(at: Session.recent, to: keep)
        a.perform(.clear); Session.save(a.pages, boardOn: true, wait: true); try? FileManager.default.moveItem(at: keep, to: Session.recent)
        check("old left-overs are ignored", again().pages[name]!.board.items.isEmpty)
        done()
    }

    // MARK: Pens of every kind
    static func pens(_ a: Conductor) {
        let c = fresh(a), st = a.state, s = Stylus.shared
        /// The same signals a driver would send.
        func send(_ t: CGEventType, _ p: CGPoint, _ pr: Double, tilt: CGPoint = .zero, turn: Double = 0, marked: Bool = true, at: Double) -> NSEvent {
            let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: CGPoint(x: p.x + Stage.away, y: NSScreen.screens[0].frame.height - p.y), mouseButton: .left)!
            e.setDoubleValueField(.mouseEventPressure, value: marked ? pr : 1)
            if marked { e.setIntegerValueField(.mouseEventSubtype, value: 1); e.setDoubleValueField(.tabletEventPointPressure, value: pr)
                e.setDoubleValueField(.tabletEventTiltX, value: tilt.x); e.setDoubleValueField(.tabletEventTiltY, value: tilt.y); e.setDoubleValueField(.tabletEventRotation, value: turn) }
            e.timestamp = CGEventTimestamp(at * 1e9)
            return NSEvent(cgEvent: e)!
        }
        func near(_ on: Bool, vendor: Int, model: Int, caps: Int, eraser: Bool = false) -> NSEvent {
            let e = CGEvent(source: nil)!; e.type = .tabletProximity
            e.setIntegerValueField(.tabletProximityEventEnterProximity, value: on ? 1 : 0); e.setIntegerValueField(.tabletProximityEventVendorID, value: Int64(vendor)); e.setIntegerValueField(.tabletProximityEventTabletID, value: Int64(model))
            e.setIntegerValueField(.tabletProximityEventCapabilityMask, value: Int64(caps)); e.setIntegerValueField(.tabletProximityEventPointerType, value: eraser ? 3 : 1)
            return NSEvent(cgEvent: e)!
        }
        var clock = 100.0
        func line(_ y: CGFloat, pressure: (Double) -> Double, tilt: CGPoint = .zero, turn: Double = 0, marked: Bool = true, step: CGFloat = 5, separate: Bool = false) {
            for i in 0...60 {
                let f = Double(i) / 60, p = CGPoint(x: 300 + CGFloat(i) * step, y: y); clock += 0.008
                if separate { let e = CGEvent(source: nil)!; e.type = .tabletPointer; e.setDoubleValueField(.tabletEventPointPressure, value: pressure(f)); a.sense(NSEvent(cgEvent: e)!, outside: false) }
                let e = send(i == 0 ? .leftMouseDown : .leftMouseDragged, p, pressure(f), tilt: tilt, turn: turn, marked: marked, at: clock)
                a.sense(e, outside: false); i == 0 ? c.mouseDown(with: e) : c.mouseDragged(with: e)
            }
            let u = send(.leftMouseUp, CGPoint(x: 300 + 60 * step, y: y), 0, marked: marked, at: clock + 0.01); a.sense(u, outside: false); c.mouseUp(with: u)
        }
        func reach() -> [CGFloat] { if case .ink(_, let q)? = c.page.items.last?.kind { return q.map(\.r) }; return [] }
        st.select(.pen(.pen)); st.s.pens["pen"]!.size = 20

        // Your own first: what is set stays with it
        st.s.curve.firmness = 0.4
        a.sense(near(true, vendor: 0x56A, model: 0x37A, caps: 0x0441), outside: false)
        check("the first tablet keeps the settings you have", st.tablet == "Wacom tablet" && st.s.curve.firmness == 0.4 && st.s.tablets.count == 1)
        line(700) { 0.1 + 0.8 * $0 }; var r = reach()
        check("pressure sets the width (\(r.first!) to \(r.max()!))", r.max()! > r.first! * 1.6 && s.can == ["pressure"])
        a.sense(near(false, vendor: 0x56A, model: 0x37A, caps: 0x0441), outside: false); pump(0.25); check("out of range the mouse gets through", a.overlays[0].panel.ignoresMouseEvents)

        // One with tilt, rotation and an eraser end
        a.sense(near(true, vendor: 0x256C, model: 9, caps: 0x2581), outside: false)
        check("another tablet starts with its own feel", st.tablet == "Huion or Gaomon tablet" && st.s.curve == PressureCurve())
        st.s.curve.firmness = -0.5
        st.select(.pen(.pencil)); st.s.pens["pencil"] = .standard(.pencil); st.s.pens["pencil"]!.size = 10
        line(640) { _ in 0.6 }; let up = reach().max()!
        line(600, pressure: { 0.55 + 0.1 * $0 }, tilt: CGPoint(x: 0.7, y: 0.6)); let over = reach().max()!
        check("leaning the pen shades wider (\(up) to \(over))", over > up * 1.8 && s.can.contains("tilt"))
        st.s.tilt = false; line(560, pressure: { 0.55 + 0.1 * $0 }, tilt: CGPoint(x: 0.7, y: 0.6)); check("unless that is switched off", reach().max()! < up * 1.25); st.s.tilt = true
        st.select(.pen(.highlighter)); line(520, pressure: { 0.5 + 0.1 * $0 }, turn: 30)
        if case .ink(let k, _)? = c.page.items.last?.kind, case .chisel(let g) = k.nib { check("turning the barrel turns the highlighter", abs(g - 75 * .pi / 180) < 0.01) } else { check("turning the barrel turns the highlighter", false) }
        a.sense(near(false, vendor: 0x256C, model: 9, caps: 0x2581), outside: false); a.sense(near(true, vendor: 0x256C, model: 9, caps: 0x2581, eraser: true), outside: false)
        st.select(.pen(.pen)); let n = c.page.items.count; line(520) { 0.5 + 0.4 * $0 }
        check("the eraser end erases, whatever tool is chosen", c.page.items.count <= n && alpha(c, CGPoint(x: 450, y: 520)) < 0.1 && st.tool == .pen(.pen))
        a.sense(near(true, vendor: 0x256C, model: 9, caps: 0x2581), outside: false); line(480) { 0.3 + 0.4 * $0 }; check("turned back it draws", c.page.items.last!.bounds.midY > 470 && c.page.items.last!.bounds.midY < 490)

        // One that says it has pressure but always reports the same
        a.sense(near(true, vendor: 0x28BD, model: 3, caps: 0x0441), outside: false)
        line(440) { _ in 1 }; line(400, pressure: { _ in 1 }, step: 2); let slow = reach().suffix(20).reduce(0, +) / 20; line(360, pressure: { _ in 1 }, step: 14); let fast = reach().suffix(20).reduce(0, +) / 20
        check("no real pressure: speed takes over (slow \(slow), fast \(fast))", slow > fast * 1.25 && !s.can.contains("pressure"))
        // One whose mouse events look like a mouse's, with the pen's own sent beside them
        a.sense(near(true, vendor: 0x2FEB, model: 1, caps: 0x0441), outside: false)
        let m = c.page.items.count; line(320, pressure: { 0.1 + 0.8 * $0 }, marked: false, separate: true); r = reach()
        check("a driver that leaves its events unmarked still draws, with pressure", c.page.items.count == m + 1 && r.max()! > r.first! * 1.6)
        a.sense(near(false, vendor: 0x2FEB, model: 1, caps: 0x0441), outside: false)
        let k = c.page.items.count; line(280, pressure: { _ in 0 }, marked: false); check("and a plain mouse still does not", c.page.items.count == k)
        // Back to yours
        a.sense(near(true, vendor: 0x56A, model: 0x37A, caps: 0x0441), outside: false)
        check("your tablet has its own feel back", st.s.curve.firmness == 0.4); a.sense(near(true, vendor: 0x256C, model: 9, caps: 0x2581), outside: false); check("and the other its own", st.s.curve.firmness == -0.5)
        let kept = Settings.read(try! JSONEncoder().encode(st.s))!; check("all of it is remembered", kept.tablets.count == 4 && kept.tablet == st.s.tablet)

        // Set by feel
        let fit = PressureCurve.fitted(light: (0..<40).map { 0.08 + Double($0 % 5) * 0.01 }, normal: (0..<40).map { 0.3 + Double($0 % 7) * 0.01 }, hard: (0..<40).map { 0.6 + Double($0 % 9) * 0.01 })!
        check("a curve set by feel suits the hand", abs(fit.map(0.33) - 0.5) < 0.05 && fit.map(0.05) < 0.02 && fit.map(0.68) > 0.95)
        check("and is refused when there is nothing to go by", PressureCurve.fitted(light: Array(repeating: 1, count: 40), normal: Array(repeating: 1, count: 40), hard: Array(repeating: 1, count: 40)) == nil)

        // Buttons on the pen
        func button(_ kind: CGEventType, _ p: CGPoint) -> NSEvent { let e = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: CGPoint(x: p.x + Stage.away, y: NSScreen.screens[0].frame.height - p.y), mouseButton: .right)!; e.setIntegerValueField(.mouseEventSubtype, value: 1); return NSEvent(cgEvent: e)! }
        st.s.penButton = .menu; let mid = CGPoint(x: 700, y: 450)
        c.rightMouseDown(with: button(.rightMouseDown, mid)); check("the pen's button opens the menu", a.ring?.menu.id == "tools"); pump(0.35)
        c.rightMouseDragged(with: button(.rightMouseDragged, CGPoint(x: 790, y: 450))); c.rightMouseUp(with: button(.rightMouseUp, CGPoint(x: 790, y: 450)))
        check("and picks where you let go", a.ring == nil && st.tool == .shape(.arrow))
        st.s.penButton = .undo; let u = c.page.items.count; c.rightMouseDown(with: button(.rightMouseDown, mid)); c.rightMouseUp(with: button(.rightMouseUp, mid)); check("or undoes", c.page.items.count != u || c.page.canRedo)
        a.setBoard(true, full: true); st.s.penButton = .hand; c.rightMouseDown(with: button(.rightMouseDown, mid)); c.rightMouseDragged(with: button(.rightMouseDragged, CGPoint(x: 760, y: 480))); c.rightMouseUp(with: button(.rightMouseUp, CGPoint(x: 760, y: 480)))
        check("or moves the board", abs(c.sight.x - 60) < 1 && abs(c.sight.y - 30) < 1 && c.page.items.isEmpty)
        done()
    }

    // MARK: Switches, saved pens, the dial
    static func extras(_ a: Conductor) {
        let c = fresh(a), st = a.state
        check("all three switches start off", !st.s.holdKeys && !st.s.snapShapes && !st.s.lightSave)
        // Settings from 1.2, with a key of yours where a new one would go
        var mine = Settings(); mine.keys = mine.keys.filter { k, _ in !(Action.boardOnly + [.shot, .copy, .paste, .dial, .eraserDial]).map(\.id).contains(k) }; mine.keys["clear"] = KeyCombo(0x31)      // Space
        var raw = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(mine)) as! [String: Any]; for k in ["keysFor", "holdKeys", "snapShapes", "lightSave", "saved", "otherButton", "tilt", "speedWidth", "tablet", "tablets"] { raw[k] = nil }
        let up = Settings.read(try! JSONSerialization.data(withJSONObject: raw))!
        check("your settings from 1.2 open, your keys stay yours", up.keys["clear"] == KeyCombo(0x31) && up.keys["hand"] == KeyCombo(0x2E) && up.keys["dial"] != nil && Set(up.keys.values).count == up.keys.count && !up.holdKeys)
        if let f = ProcessInfo.processInfo.environment["MASHI_YOURS"], let d = NSDictionary(contentsOfFile: f)?["settings.v1"] as? Data {
            let y = Settings.read(d); let o = (try! JSONSerialization.jsonObject(with: d) as! [String: Any])["keys"] as! [String: Any]
            check("your real settings open with all \(o.count) of your keys", y != nil && o.keys.allSatisfy { y!.keys[$0] != nil } && Set(y!.keys.values).count == y!.keys.count)
            print("     new keys you get:", Action.all.filter { o[$0.id] == nil }.compactMap { x in y?.keys[x.id].map { "\(x.title) \($0.label)" } }.joined(separator: ", "))
        }

        // 1. Holding a key
        let e = Action.tool(.eraser(.precise)); st.select(.pen(.brush))
        a.key(e, down: true); pump(0.35); a.key(e, down: false); check("switched off, holding a key just switches", st.tool == .eraser(.precise))
        st.s.holdKeys = true; st.select(.pen(.brush))
        a.key(e, down: true); check("holding E erases", st.tool == .eraser(.precise)); pump(0.35); a.key(e, down: false); check("letting go is back on the brush", st.tool == .pen(.brush) && st.s.lastPen == .brush)
        a.key(e, down: true); a.key(e, down: false); check("a quick tap still switches", st.tool == .eraser(.precise)); st.select(.pen(.brush))
        a.key(e, down: true); stroke(c, wave(300, 300, 50)); a.key(e, down: false); check("erasing once, however quickly, gives the pen back", st.tool == .pen(.brush))
        a.key(e, down: true); c.mouseDown(with: event(.leftMouseDown, CGPoint(x: 300, y: 300), 0.5)); pump(0.3); a.key(e, down: false); check("let go mid-stroke: the stroke finishes first", st.tool == .eraser(.precise)); c.mouseUp(with: event(.leftMouseUp, CGPoint(x: 300, y: 300), 0)); check("then the pen is back", st.tool == .pen(.brush))
        stroke(c, ring(CGPoint(x: 700, y: 450), 40, 40)); let v = Action.tool(.lasso)
        a.key(v, down: true); stroke(c, ring(CGPoint(x: 700, y: 450), 70, 70)); a.key(v, down: false); pump(0.05)
        check("a borrowed lasso stays while something is selected (\(st.tool), \(c.selection.count), \(st.selected))", st.tool == .lasso && c.selection.count == 1)
        a.perform(.letGo); pump(0.1); check("and goes back after", st.tool == .pen(.brush))
        a.key(e, down: true); a.setDrawing(false); check("turning drawing off gives it back too", st.tool == .pen(.brush)); a.key(e, down: false); a.setDrawing(true); pump(0.3)
        st.s.holdKeys = false

        // 2. Draw and hold
        func rough(_ p: [CGPoint], wait: Double = 0.65) -> Item? {
            let n = c.page.items.count; c.mouseDown(with: event(.leftMouseDown, p[0], 0.5)); for q in p.dropFirst() { c.mouseDragged(with: event(.leftMouseDragged, q, 0.5)) }
            pump(wait); c.mouseUp(with: event(.leftMouseUp, p.last!, 0)); return c.page.items.count == n + 1 ? c.page.items.last : nil
        }
        func kind(_ i: Item?) -> String { guard let i else { return "none" }; switch i.kind { case .shape(let k, _, let p, let q, let t): return "\(k.rawValue) \(Int(abs(p.x - q.x)))x\(Int(abs(p.y - q.y)))" + (t.isIdentity ? "" : " turned \(Int((atan2(t.b, t.a) * 180 / .pi).rounded()))°"); default: return "ink" } }
        func join(_ p: [CGPoint], shake: CGFloat = 2.5) -> [CGPoint] {
            var o: [CGPoint] = []; for (x, y) in zip(p, p.dropFirst()) { let n = max(2, Int(x.distance(y) / 6)); for i in 0..<n { let t = CGFloat(i) / CGFloat(n), k = CGFloat(o.count); o.append(CGPoint(x: x.x + (y.x - x.x) * t + sin(k * 0.7) * shake, y: x.y + (y.y - x.y) * t + cos(k * 0.9) * shake)) } }; return o + [p.last!]
        }
        st.select(.pen(.pen)); let m = CGPoint(x: 700, y: 450), round = ring(m, 80, 76, wobble: 0.04)
        check("switched off, a circle stays as drawn", kind(rough(round)) == "ink")
        st.s.snapShapes = true
        check("drawn without a pause it stays too", kind(rough(round, wait: 0.05)) == "ink")
        let turned = { (p: CGPoint, d: CGFloat) -> CGPoint in let t = d * .pi / 180; return CGPoint(x: m.x + (p.x - m.x) * cos(t) - (p.y - m.y) * sin(t), y: m.y + (p.x - m.x) * sin(t) + (p.y - m.y) * cos(t)) }
        let sq = [CGPoint(x: 600, y: 380), CGPoint(x: 820, y: 384), CGPoint(x: 816, y: 520), CGPoint(x: 603, y: 516), CGPoint(x: 602, y: 384)]
        let cases: [(String, [CGPoint])] = [
            ("ellipse", round), ("ellipse", ring(m, 130, 60, wobble: 0.03)), ("ellipse", ring(m, 130, 60, wobble: 0.03).map { turned($0, 30) }),
            ("rectangle", join(sq)), ("rectangle", join(sq.map { turned($0, 25) })), ("rectangle", join([CGPoint(x: 640, y: 390), CGPoint(x: 762, y: 392), CGPoint(x: 760, y: 512), CGPoint(x: 642, y: 510), CGPoint(x: 641, y: 392)])),
            ("triangle", join([CGPoint(x: 600, y: 380), CGPoint(x: 800, y: 383), CGPoint(x: 702, y: 540), CGPoint(x: 602, y: 384)])), ("triangle", join([CGPoint(x: 600, y: 540), CGPoint(x: 800, y: 537), CGPoint(x: 698, y: 380), CGPoint(x: 602, y: 536)])),
            ("diamond", join([CGPoint(x: 700, y: 380), CGPoint(x: 830, y: 450), CGPoint(x: 700, y: 520), CGPoint(x: 570, y: 450), CGPoint(x: 698, y: 382)])),
            ("line", join([CGPoint(x: 500, y: 400), CGPoint(x: 800, y: 406)])), ("line", join([CGPoint(x: 500, y: 400), CGPoint(x: 700, y: 560)])),
            ("arrow", join([CGPoint(x: 500, y: 400), CGPoint(x: 760, y: 500), CGPoint(x: 715, y: 512), CGPoint(x: 760, y: 500), CGPoint(x: 735, y: 460)], shake: 1.5)), ("arrow", join([CGPoint(x: 500, y: 400), CGPoint(x: 760, y: 400), CGPoint(x: 720, y: 430)], shake: 1.5)),
            ("ink", wave(500, 450, 260)), ("ink", (0...80).map { let t = CGFloat($0) / 80 * 5 * .pi; return CGPoint(x: 700 + cos(t) * t * 6, y: 450 + sin(t) * t * 6) }),
            ("ink", join([CGPoint(x: 600, y: 380), CGPoint(x: 660, y: 560), CGPoint(x: 700, y: 430), CGPoint(x: 745, y: 560), CGPoint(x: 800, y: 380)])), ("ink", ring(m, 80, 80, turns: 0.6))]
        var drawn: [Item] = []
        for (want, p) in cases { let i = rough(p), k = kind(i); check("rests as \(want): \(k)", k.hasPrefix(want)); if let i { drawn.append(i) } }
        if case .shape(_, _, let p, let q, _) = drawn[9 < drawn.count ? 9 : 0].kind { check("a nearly level line is level", p.y == q.y) }
        let keep = c.page.items.count; a.perform(.undo); check("one undo removes the shape", c.page.items.count == keep - 1); a.perform(.redo)
        a.perform(.clear); for (n, i) in drawn.enumerated() { let t = CGAffineTransform(translationX: CGFloat(n % 6) * 235 - 560, y: CGFloat(n / 6) * -260 + 270).concatenating(CGAffineTransform(scaleX: 0.9, y: 0.9)); c.page.items.append(i.moved(t, fresh: true)) }; c.rebuild(); png(c.image, "snapped")
        a.perform(.clear); st.s.snapShapes = false

        // The lines between slots
        for n in [1, 2, 5, 8, 12] {
            let d: CGFloat = 238, r = CGRect(x: 0, y: 0, width: d, height: d), s = Swell(at: 0.3, amount: 1, width: Swell.width(n)), band = Band(swell: s, size: d).path(in: r)
            var ends: [CGPoint] = []; Dividers(swell: s, size: d, count: n).path(in: r).forEach { if case .move(let p) = $0 { ends.append(p) } else if case .line(let p) = $0 { ends.append(p) } }
            let nearest = ends.map { p in (0..<n).map { i in let o = RingMenu.offset(i, of: n, Band.middle(0, d)); return p.distance(CGPoint(x: d / 2 + o.width, y: d / 2 + o.height)) }.min()! }.min() ?? 99
            check("\(n) slots: \(ends.count / 2) lines, inside the ring, clear of the icons (\(Int(nearest)))", ends.count == (n > 1 ? n * 2 : 0) && ends.allSatisfy { band.contains($0, eoFill: true) } && nearest > 15)
        }

        // 5. Saved pens
        st.select(.pen(.highlighter)); st.setColour(RGB(0xF2DC3D)); st.s.pens["highlighter"]!.size = 36
        let p = st.keepPen()!; check("a kept pen names itself (\(p.name))", p.name == "Wide yellow highlighter")
        st.s.pens["highlighter"]!.size = 9; st.select(.eraser(.soft)); st.s.rings[0].items = ["saved." + p.id, "undo", "dial", "eraserDial"]; st.bind(.saved(p.id), to: KeyCombo(0x26))
        a.perform(.ring("tools")); pump(0.25); let k = a.ring!.panel.contentView as! RingCatcher
        drag(a.ring!.panel, k.center, CGPoint(x: k.center.x, y: k.center.y + 85), wait: 0.05)
        check("one flick in a menu sets tool, colour and size", st.tool == .pen(.highlighter) && st.pen(.highlighter).size == 36)
        check("saved pens survive a save", Settings.read(try! JSONEncoder().encode(st.s))!.saved == st.s.saved)

        // 4. The dial
        a.perform(.ring("tools")); pump(0.25); let w = a.ring!.panel, q = (w.contentView as! RingCatcher)
        drag(w, q.center, CGPoint(x: q.center.x, y: q.center.y - 85), wait: 0.05)
        check("the size slot turns the menu into a dial", a.ring?.isDial == true && st.pen(.highlighter).size == 36)
        for i in 0...20 { let t = -Double.pi / 2 + Double(i) / 20 * 0.8; q.moved(cos(t) * 90, sin(t) * 90, false) }
        let bigger = st.pen(.highlighter).size; check("going round makes it bigger, live (\(bigger))", bigger > 45); pump(0.3); live("dial-pen", clear: false, near: q.center)
        q.released(); check("a tap keeps it", a.ring == nil && st.pen(.highlighter).size == bigger); pump(0.3)
        a.perform(.eraserDial); pump(0.3); let r = a.ring!.panel.contentView as! RingCatcher, was = st.s.eraser.size
        for i in 0...20 { let t = -Double(i) / 20 * 1.2; r.moved(cos(t) * 90, sin(t) * 90, false) }
        check("the other way makes the eraser smaller (\(was) to \(st.s.eraser.size)), pen untouched", st.s.eraser.size < was && st.pen(.highlighter).size == bigger); pump(0.3); live("dial-eraser", clear: false, near: r.center)
        a.perform(.letGo); check("esc puts it back", st.s.eraser.size == was && a.ring == nil)
        for i in 0..<400 { _ = i }; a.perform(.dial); pump(0.1); let z = a.ring!.panel.contentView as! RingCatcher
        for i in 0...200 { let t = Double(i) * 0.1; z.moved(cos(t) * 90, sin(t) * 90, false) }; check("it stops at the biggest", st.pen(.highlighter).size == 150); a.perform(.dial); check("its key again keeps and closes", a.ring == nil && st.pen(.highlighter).size == 150)
        st.dropPen(p.id); check("removing a pen clears its key and slots", st.s.keys["saved." + p.id] == nil && !st.s.rings[0].items.contains("saved." + p.id))
        done()
    }

    // MARK: Drawing strokes on several cores
    static func race(_ a: Conductor) {
        let c = fresh(a), st = a.state; a.setBoard(true, full: true); busy(c, st); pump(0.3)
        let items = c.page.items, space = c.inkSpace, scale: CGFloat = 4.4
        func bytes(_ p: Pictures.Picture?) -> Data { p.map { $0.image.dataProvider!.data! as Data } ?? Data() }
        Pictures.forget(); let alone = items.map { bytes(Pictures.prepare([$0], scale, space)[0]) }
        var off: [Int: Int] = [:], runs = 0; let end = Date() + 10
        while Date() < end { runs += 1; Pictures.forget()
            let g = DispatchGroup(); let two = runs % 2 == 0
            if two { DispatchQueue.global(qos: .userInteractive).async(group: g) { _ = Pictures.prepare(items, scale, space) } }
            let p = Pictures.prepare(items, scale, space); g.wait()
            for (n, x) in p.enumerated() where bytes(x) != alone[n] { off[n, default: 0] += 1 } }
        print("     \(runs) rounds, strokes that ever came out different:", off.sorted { $0.key < $1.key }.map { n, k in "\(n)x\(k)" })
        check("strokes come out the same however they are drawn", off.isEmpty)
        // The case that failed, over and over
        var bad: [Int] = []; let until = Date() + 12; var k = 0
        while Date() < until { k += 1
            c.look(Sight(zoom: 1.7, x: 0, y: 0)); if k % 3 > 0 { pump(Double(k % 5) * 0.08) }
            c.look(Sight(zoom: 2.2, x: 0, y: 0)); stroke(c, wave(300, 300, 200)); let q = c.image!; Pictures.forget(); c.rebuild(); bad.append(drift(q, c.image!)); a.perform(.undo) }
        check("drawing while zooming, \(bad.count) times", bad.allSatisfy { $0 <= 3 })
        done()
    }

    // MARK: How the new parts look
    static func newLooks(_ a: Conductor) {
        let c = fresh(a), st = a.state
        for (k, col, s) in [(PenKind.pen, 0xE5303A, 2.0), (.highlighter, 0xF2DC3D, 36), (.brush, 0x2F62C9, 18), (.pen, 0xFFFFFF, 8)] as [(PenKind, UInt32, Double)] { st.select(.pen(k)); st.setColour(RGB(col)); st.s.pens[k.rawValue]!.size = s; _ = st.keepPen() }
        for i in 0..<2 { st.bind(.saved(st.s.saved[i].id), to: KeyCombo(i == 0 ? 0x26 : 0x28)) }
        st.tablet = "CTL-472"; st.tabletCan = ["pressure"]; st.s.tablet = "x"
        a.setBoard(true, full: true); a.perform(.pageNew); a.perform(.pageNew); a.perform(.pageBack); st.select(.pen(.pen)); stroke(c, wave(500, 450, 300)); pump(0.4)
        live("pager", only: a.pager, clear: false)
        for f in [Flyout.pens, .board, .save] { st.flyout = f; pump(0.05); settle(a.flyouts[f]); pump(0.3); live("panel13-" + f.rawValue, only: a.flyouts[f], clear: false) }
        st.flyout = nil; st.select(.lasso); c.select(Set(c.page.items.map(\.id))); pump(0.3); live("bar13", only: a.bar, clear: false); c.deselect()
        for t in [SettingsView.Tab.keys, .extras, .pressure, .rings, .shortcuts, .general] { a.openSettings(); a.settingsWindow?.contentView = a.settingsPage(t); pump(0.5); live("page13-" + t.rawValue.prefix(4), only: a.settingsWindow, clear: false) }
        a.settingsWindow?.close()
        st.s.rings[0].items = st.s.saved.map { "saved." + $0.id } + ["dial", "eraserDial", "shot", "pageNext"]
        a.perform(.ring("tools")); pump(0.3); let k = a.ring!.panel.contentView as! RingCatcher; k.moved(60, 60, true); pump(0.5); live("ring13", clear: false, near: k.center); a.ring?.close(choosing: false)
        done()
    }
}
#endif
#if SELFTEST
enum PDFKitText { static func read(_ d: Data) -> String { PDFDocument(data: d)?.string ?? "" } }
#endif
