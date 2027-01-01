#if SELFTEST
import AppKit
import SwiftUI

/// Checks for what 1.4 adds: the small board, names, and getting along with Siri and Spotlight.
extension SelfTest {
    private static func hold(_ h: Handle, by d: CGPoint) {
        func e(_ t: NSEvent.EventType, _ p: CGPoint) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        let a = CGPoint(x: 500, y: 500)
        h.mouseDown(with: e(.leftMouseDown, a))
        for i in 1...8 { h.mouseDragged(with: e(.leftMouseDragged, CGPoint(x: a.x + d.x * CGFloat(i) / 8, y: a.y + d.y * CGFloat(i) / 8))) }
        h.mouseUp(with: e(.leftMouseUp, CGPoint(x: a.x + d.x, y: a.y + d.y)))
    }
    /// A stroke given in the small board's own points.
    static func small(_ o: Overlay, _ pts: [CGPoint]) { let q = o.origin; stroke(o.canvas, pts.map { CGPoint(x: $0.x + q.x - Stage.away, y: $0.y + q.y) }) }

    static func pane(_ a: Conductor) {
        let c = fresh(a), st = a.state, host = a.overlays[0], area = NSScreen.screens[0].free
        st.select(.pen(.pen)); stroke(c, wave(300, 300, 200)); let glass = c.page
        a.perform(.board); pump(0.35)
        guard let o = a.pane, let b = o.pane else { check("the board opens as a small window", false); done() }
        let f = o.panel.frame
        check("the board opens as a small window (\(Int(f.width)) x \(Int(f.height)))", st.boardOn && !st.boardFull && f.width < area.width * 0.65 && o.panel.alphaValue == 1 && area.contains(f))
        check("your drawing stays over your apps meanwhile", c.page === glass && !c.page.items.isEmpty)
        check("its controls are inside it", a.pager == nil)
        a.routePointer(); check("clicks beside it still reach your apps", host.panel.ignoresMouseEvents && !o.panel.ignoresMouseEvents)
        check("it lies over the drawing and under the strip", o.panel.level.rawValue > host.panel.level.rawValue && a.strip.level.rawValue > o.panel.level.rawValue)
        // Drawing in it
        let H = o.canvas.bounds.height, W = o.canvas.bounds.width
        small(o, [CGPoint(x: 100, y: H - 80), CGPoint(x: 200, y: H - 80), CGPoint(x: 300, y: H - 80)]); pump(0.1)
        check("ink lands under the pen", alpha(o.canvas, CGPoint(x: 200, y: H - 80)) > 0.9)
        let at = o.canvas.page.items[0].bounds
        check("counted from the page's upper left corner (\(Int(at.midX)), \(Int(host.pageSize.height - at.midY)))", abs(at.midX - 200) < 3 && abs(host.pageSize.height - at.midY - 80) < 3)
        live("pane"); live("pane-only", only: o.panel, clear: false)
        a.perform(.undo); check("undo is about the board you just used", o.canvas.page.items.isEmpty && glass.items.count == 1); a.perform(.redo)
        stroke(c, wave(300, 700, 100)); a.perform(.undo); check("and about your apps after drawing there", glass.items.count == 1 && o.canvas.page.items.count == 1)
        // Moving and resizing
        hold(b.grip, by: CGPoint(x: 130, y: -60)); pump(0.3)
        check("the corner moves it", abs(o.panel.frame.minX - f.minX - 130) < 1 && abs(o.panel.frame.minY - f.minY + 60) < 1 && o.panel.frame.size == f.size)
        small(o, [CGPoint(x: 100, y: H - 160), CGPoint(x: 200, y: H - 160), CGPoint(x: 300, y: H - 160)]); pump(0.1); check("ink is right after moving it", alpha(o.canvas, CGPoint(x: 200, y: H - 160)) > 0.9)
        hold(b.grip, by: CGPoint(x: 4000, y: 4000)); pump(0.4); check("it cannot be lost off the screen", area.contains(o.panel.frame))
        hold(b.grip, by: CGPoint(x: -700, y: -300)); pump(0.3); let g = o.panel.frame
        hold(b.corner, by: CGPoint(x: 120, y: -90)); pump(0.3)
        check("the other corner makes it bigger, its top staying put", abs(o.panel.frame.width - g.width - 120) < 1 && abs(o.panel.frame.height - g.height - 90) < 1 && abs(o.panel.frame.maxY - g.maxY) < 1)
        check("the page fills it (\(Int(o.canvas.bounds.width)) of \(Int(W)))", o.canvas.bounds.width == W + 120 && alpha(o.canvas, CGPoint(x: 200, y: o.canvas.bounds.height - 80)) > 0.9)
        live("pane-big", only: o.panel, clear: false)
        hold(b.corner, by: CGPoint(x: -2000, y: 2000)); pump(0.3); check("but not too small for its controls", o.panel.frame.size == PaneBox.least); live("pane-least", only: o.panel, clear: false)
        hold(b.corner, by: CGPoint(x: 220, y: -140)); pump(0.3); let spot = o.panel.frame
        // Full screen and back
        let pageHere = o.canvas.page, was = pageHere.items.map(\.bounds)
        a.perform(.boardSize); pump(0.4)
        check("full screen shows the same page", st.boardFull && a.pane == nil && c.page === pageHere && was == c.page.items.map(\.bounds) && a.pager?.alphaValue == 1 && !host.panel.ignoresMouseEvents)
        check("with the ink where it was on the page", alpha(c, CGPoint(x: 200, y: c.bounds.height - 80)) > 0.9); live("pane-full")
        stroke(c, wave(900, 200, 300)); a.perform(.boardSize); pump(0.5)
        let p = a.pane!, seen = p.canvas.bounds, all = box(p.canvas.page.items).applying(p.canvas.sight.t)
        check("small again it shows everything drawn (\(Int(p.canvas.sight.zoom * 100))%)", !st.boardFull && c.page === glass && seen.contains(all) && p.canvas.page === pageHere)
        check("where you left it", p.panel.frame == spot); live("pane-back", only: p.panel, clear: false)
        a.perform(.zoomFit); pump(0.4); check("actual size is a key away", p.canvas.sight == p.canvas.home && st.zoom == 1)
        p.canvas.glide(to: p.canvas.whole); pump(0.4); a.perform(.boardSize); pump(0.4); check("a page shown small opens at its real size on the whole screen", c.sight.isHome && st.zoom == 1); a.perform(.boardSize); pump(0.4)
        pageChecks(a, a.pane!, pageHere, glass)
    }
    private static func pageChecks(_ a: Conductor, _ p: Overlay, _ pageHere: Page, _ glass: Page) {
        let st = a.state, host = a.overlays[0], c = host.canvas, area = NSScreen.screens[0].free
        a.perform(.zoomFit); if p.canvas.sight != p.canvas.home { pump(0.4); a.perform(.zoomFit) }; pump(0.4)
        // Pages in it
        a.perform(.pageNew); pump(0.35); check("a new page", st.pageCount == 2 && p.canvas.page.items.isEmpty && p.canvas.sight == p.canvas.home)
        small(p, [CGPoint(x: 60, y: 60), CGPoint(x: 160, y: 90)]); a.perform(.pageBack); pump(0.35); check("and back", p.canvas.page === pageHere && st.page == 0)
        a.perform(.overview); pump(0.6); check("the row of pages sits by the window", a.tray != nil && !a.tray!.frame.intersects(p.panel.frame) && area.contains(a.tray!.frame)); live("pane-tray")
        hold(p.pane!.grip, by: CGPoint(x: 10, y: 0)); pump(0.2); check("and closes when it moves", a.tray == nil)
        p.canvas.look(p.canvas.sight.zoomed(to: 2, at: CGPoint(x: 200, y: 200))); pump(0.4); check("zooming in it", st.zoom == 2); let z = p.canvas.image!; Pictures.forget(); p.canvas.rebuild(); check("is sharp", drift(z, p.canvas.image!) <= 3)
        // Lasso, words and ruler in it
        a.perform(.zoomFit); pump(0.4); st.select(.lasso); small(p, dot(CGPoint(x: 200, y: p.canvas.bounds.height - 80))); pump(0.3)
        let bar = a.bar?.frame ?? .zero; check("the lasso's bar is beside what it holds", st.selected == 1 && abs(bar.midX - (p.origin.x + 200)) < 160 && abs(bar.midY - (p.origin.y + p.canvas.bounds.height - 80)) < 90 && area.contains(bar)); live("pane-lasso")
        p.canvas.deselect(); st.select(.text); small(p, dot(CGPoint(x: 120, y: 150))); pump(0.2)
        let n = p.canvas.note; check("a note opens where you tapped", n != nil && abs(n!.panel.frame.minX + NoteEditor.pad - (p.origin.x + 120)) < 2); n?.view.insertText("hello", replacementRange: NSRange(location: 0, length: 0)); p.canvas.finishNote(); check("and stays", { if case .text = p.canvas.page.items.last!.kind { return true }; return false }())
        a.perform(.ruler); pump(0.3); check("the ruler lies on the board you are using", p.canvas.ruler != nil && c.ruler == nil && a.rulerPanel!.frame.intersects(p.panel.frame)); a.perform(.ruler); pump(0.2)
        // Hiding and coming back
        a.setDrawing(false); pump(0.4); check("it hides with the drawing", !p.panel.isVisible); a.setDrawing(true); pump(0.4); check("and comes back", p.panel.isVisible && p.panel.alphaValue == 1 && a.pane === p)
        a.state.s.perApp = true; pump(0.1); a.came(forward: "app.x"); check("a drawing for each app leaves the board alone", p.canvas.page === pageHere && c.page !== glass); a.state.s.perApp = false; pump(0.1)
        a.setBoard(false); pump(0.3); check("closing it leaves your drawing", a.pane == nil && !st.boardOn && !p.panel.isVisible && c.page === glass)
        a.perform(.board); pump(0.3); check("opening again it is where it was", a.pane?.panel.frame.minX == p.panel.frame.minX && a.pane?.canvas.page === pageHere)
        // Looking elsewhere in the small one, then full screen
        st.select(.pen(.pen)); a.pane!.canvas.look(Sight(zoom: 1, x: -1600, y: 900)); pump(0.3); small(a.pane!, [CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 100)]); let far = a.pane!.canvas.page.items.last!.bounds
        a.perform(.boardSize); pump(0.4); check("full screen keeps what you were looking at in view", c.bounds.contains(far.applying(c.sight.t)))
        a.setBoard(false); pump(0.2)
        // A picture of part of the screen comes into it whole
        a.perform(.board); pump(0.3); a.perform(.pageNew); let i = Texture.context(1600, 1000).makeImage()!; a.land(i, CGRect(x: 100, y: 100, width: 800, height: 500), on: host); let q = a.pane!.canvas
        check("a screenshot lands in it whole", q.bounds.contains(box(q.page.items).insetBy(dx: 2, dy: 2).applying(q.sight.t)) && c.page === glass)
        for k in 0..<9 { a.perform(k % 3 == 0 ? .board : .boardSize); pump(0.03) }; a.setBoard(false); pump(0.4); check("rapid switching settles", a.pane == nil && a.pager == nil && c.page === glass && !st.boardFull)
        // Time: strokes in it are as quick as on the screen
        a.perform(.board); pump(0.3); let t0 = CACurrentMediaTime(); st.select(.pen(.pen)); for k in 0..<20 { small(a.pane!, wave(60, 60 + CGFloat(k) * 8, 300, 6)) }; let ms = (CACurrentMediaTime() - t0) / 20 / 71 * 1000
        check("drawing in it keeps up (\(String(format: "%.2f", ms)) ms a point)", ms < 3)
        done()
    }

    static func guests(_ a: Conductor) {
        let c = fresh(a), st = a.state, host = a.overlays[0]
        // Who may close Mashi
        check("X and the menu close it", Quitting.allowed(from: nil, ending: false) && Quitting.allowedNow())
        check("so do the Dock, a script and the login window", ["/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock", "/usr/bin/osascript", "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"].allSatisfy { Quitting.allowed(from: $0, ending: false) })
        check("the helper that closes idle apps does not", !Quitting.allowed(from: "/usr/libexec/linkd", ending: false))
        check("shutting down always works", Quitting.allowed(from: "/usr/libexec/linkd", ending: true))
        // Siri looks past every window
        a.perform(.board); st.flyout = .pens; a.openSettings(); pump(0.4)
        let ask = NSSelectorFromString("_ignoreForIntelligence"), mine = NSApp.windows.filter { $0.isVisible }
        func past(_ w: NSWindow) -> Bool { typealias F = @convention(c) (NSObject, Selector) -> Bool; return unsafeBitCast(w.method(for: ask), to: F.self)(w, ask) }
        check("macOS still asks this question of windows", NSWindow.instancesRespond(to: ask) && !past(NSWindow()))
        check("Siri looks past all \(mine.count) of them", mine.count >= 4 && mine.allSatisfy(past))
        a.settingsWindow?.close(); st.flyout = nil
        // Telling which windows are search boxes
        func w(_ pid: Int32, _ n: Int, _ layer: Int, _ size: CGSize, _ alpha: Double = 1) -> [String: Any] { ["kCGWindowOwnerPID": pid, "kCGWindowNumber": n, "kCGWindowLayer": layer, "kCGWindowAlpha": alpha, "kCGWindowBounds": ["X": 0.0, "Y": 0.0, "Width": Double(size.width), "Height": Double(size.height)]] }
        let big = CGSize(width: 680, height: 60), knows: (pid_t) -> Bool = { $0 == 7 }
        check("a search box is noticed", Guest.open([w(3, 1, 0, big), w(7, 2, 23, big)], knows: knows) == Guest(window: 2, layer: 23))
        check("ordinary apps, hidden and tiny windows are not", Guest.open([w(3, 1, 0, big), w(7, 2, 23, big, 0), w(7, 3, 23, CGSize(width: 20, height: 20))], knows: knows) == nil)
        let shot = { (s: CGSize, takes: Bool) in Guest.open([w(7, 5, 24, s)], knows: knows, shoots: { _ in true }, takes: { _, _ in takes }) }
        check("taking a screenshot is noticed, what it leaves behind is not", shot(big, true)?.window == 5 && shot(big, false) == nil && shot(CGSize(width: 220, height: 140), true) == nil)
        var t = CACurrentMediaTime(); for _ in 0..<20 { _ = Guest.look() }; t = (CACurrentMediaTime() - t) / 20 * 1000; check("looking is cheap (\(String(format: "%.2f", t)) ms, away from drawing)", t < 8)
        // Opening over a drawing
        st.select(.pen(.pen)); let p = a.pane!
        c.mouseDown(with: event(.leftMouseDown, CGPoint(x: 300, y: 300), 0.5)); c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 400, y: 300), 0.5)); c.mouseUp(with: event(.leftMouseUp, CGPoint(x: 400, y: 300), 0))
        let before = HotKeys.shared.wanted; check("keys are Mashi's while drawing (\(before.count))", before.contains(.tool(.lasso)) && before.contains(.undo))
        a.guestChanged(Guest(window: 99, layer: 23)); check("with Spotlight or Siri open every letter is theirs", HotKeys.shared.wanted == [.toggle])
        check("and they show over the drawing and the board", [host.panel, p.panel].allSatisfy { $0.level.rawValue == 22 } && host.panel.isVisible)
        a.sense(raw(.mouseMoved, CGPoint(x: 500, y: 500), pen: true, 0, d: CGPoint(x: 30, y: 0)), outside: true); check("a pen in the air does not take the keys back", HotKeys.shared.wanted == [.toggle])
        a.guestChanged(nil); check("when they go it is as before", HotKeys.shared.wanted == before && host.panel.level == .ink && p.panel.level == .board)
        a.guestChanged(Guest(window: 99, layer: 0)); check("the same for one that is an ordinary window", host.panel.level.rawValue == 0); a.setBoard(false); a.setBoard(true); check("a board opened meanwhile stays under it", a.pane!.panel.level.rawValue == 0); a.guestChanged(nil)
        a.guestChanged(Guest(window: 99, layer: 2000)); check("one above everything needs no room", host.panel.level == .ink); a.guestChanged(nil)
        st.s.holdKeys = true; a.key(.tool(.eraser(.precise)), down: true); a.guestChanged(Guest(window: 99, layer: 23)); check("a key held as it opens is let go", st.tool == .pen(.pen) && HotKeys.shared.wanted == [.toggle]); a.key(.tool(.eraser(.precise)), down: false); a.guestChanged(nil); check("and works after", st.tool == .pen(.pen) && HotKeys.shared.wanted == before)
        a.guestChanged(Guest(window: 99, layer: 23)); a.setDrawing(false); pump(0.3); a.setDrawing(true); pump(0.3); check("turning drawing off and on with it open is safe", HotKeys.shared.wanted == before && host.panel.level == .ink)
        // Another app by keyboard
        st.s.freeKeysOnClick = true; pump(1.3); a.sense(raw(.mouseMoved, CGPoint(x: 200, y: 200), pen: false, d: CGPoint(x: 40, y: 0)), outside: true); pump(0.4); a.sense(raw(.mouseMoved, CGPoint(x: 300, y: 200), pen: false, d: CGPoint(x: 40, y: 0)), outside: true)
        a.came(forward: "app.one"); check("going to another app with ⌘Tab frees the keys", HotKeys.shared.wanted == [.toggle] || st.keysPaused)
        pump(0.4); for i in 0..<6 { a.sense(raw(.mouseMoved, CGPoint(x: 600 + CGFloat(i) * 20, y: 500), pen: true, 0, d: CGPoint(x: 20, y: 0)), outside: true) }; check("the pen brings them back", HotKeys.shared.wanted.count > 5)
        done()
    }

    static func names(_ a: Conductor) {
        _ = fresh(a); let st = a.state
        func spots(_ v: NSView) -> [NameSpot] { v.subviews.flatMap { ($0 as? NameSpot).map { [$0] } ?? spots($0) } }
        func enter() -> NSEvent { NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)! }
        a.strip.contentView!.layoutSubtreeIfNeeded(); pump(0.2)
        let s = spots(a.strip.contentView!).sorted { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY }
        print("     ", s.map(\.name).joined(separator: " | "))
        check("every icon on the strip has a name (\(s.count))", s.count == 13 && s.allSatisfy { !$0.name.isEmpty && $0.name.count < 24 })
        check("each notices the pointer with any app in front", s.allSatisfy { $0.updateTrackingAreas(); return $0.trackingAreas.contains { $0.options.contains(.activeAlways) } })
        s[0].mouseEntered(with: enter()); pump(0.15); check("not at once", Names.shared.panel == nil); pump(0.6)
        let p = Names.shared.panel; check("then it shows beside the icon", Names.shared.text == s[0].name && p != nil && p!.frame.minX > a.strip.frame.maxX && abs(p!.frame.midY - a.strip.convertToScreen(s[0].convert(s[0].bounds, to: nil)).midY) < 2 && p!.ignoresMouseEvents); live("name")
        s[0].mouseExited(with: enter()); s[3].mouseEntered(with: enter()); pump(0.12); check("the next one at once", Names.shared.text == s[3].name && Names.shared.panel === p); live("name-lasso")
        s[3].mouseExited(with: enter()); pump(0.35); check("gone when you leave", Names.shared.panel == nil && !p!.isVisible)
        for r in 0..<40 { let v = s[r % s.count]; v.mouseEntered(with: enter()); pump(0.01); v.mouseExited(with: enter()) }; pump(0.6); check("sweeping over them leaves none behind", Names.shared.panel == nil)
        s[8].mouseEntered(with: enter()); pump(0.6); a.setDrawing(false); pump(0.4); check("it goes with the strip", Names.shared.panel == nil); a.setDrawing(true); pump(0.4)
        a.perform(.board); pump(0.4); let b = spots(a.pane!.panel.contentView!); print("     ", b.map(\.name).joined(separator: " | ")); check("the board's buttons have names", b.count >= 8)
        if let x = b.first(where: { $0.name.hasPrefix("Full") }) { x.mouseEntered(with: enter()); pump(0.6); check("theirs show above", (Names.shared.panel?.frame.minY ?? 0) > a.pane!.panel.convertToScreen(x.convert(x.bounds, to: nil)).maxY); live("name-pane"); x.mouseExited(with: enter()) } else { check("full screen button", false) }
        st.flyout = .shapes; pump(0.4); check("shapes too", spots(a.flyouts[.shapes]!.contentView!).count >= 11)
        // A real click on the strip's board icon opens it at once
        a.setBoard(false); st.flyout = nil; pump(0.4); let i = s.first { $0.name.hasPrefix("Board") }!, at = i.convert(CGPoint(x: i.bounds.midX, y: i.bounds.midY), to: nil)
        drag(a.strip, at, at, wait: 0.05); pump(0.4); check("a click on Board opens the small window", a.pane != nil && st.flyout == .board && !st.boardFull); live("click-board")
        drag(a.strip, at, at, wait: 0.05); pump(0.4); check("another only puts its panel away", a.pane != nil && st.flyout == nil)
        done()
    }

    static func newSettings(_ a: Conductor) {
        _ = fresh(a); let st = a.state; st.s.saved = []; a.openSettings()
        check("the app's own font is used, not one of the system's", Letters.isHere && Letters.font(12) != .system(size: 12, weight: .regular, design: .rounded))
        for t in SettingsView.Tab.allCases { a.settingsWindow?.contentView = a.settingsPage(t); pump(0.5); live("set-" + t.rawValue.prefix(4), only: a.settingsWindow, clear: false) }
        let w = a.settingsWindow!; check("settings has no title bar and the strip's glass", w.styleMask == .borderless && w.frame.size == SettingsView.size && w.canBecomeKey)
        st.flyout = .pens; a.settingsWindow?.contentView = a.settingsPage(.general); pump(0.5); live("set-beside")
        // Its buttons answer real clicks
        func click(_ x: CGFloat, _ y: CGFloat) { drag(w, CGPoint(x: x, y: w.frame.height - y), CGPoint(x: x, y: w.frame.height - y), wait: 0.05); pump(0.4) }
        func face(_ n: String) -> Data? { live(n, only: w, clear: false); return try? Data(contentsOf: out.appendingPathComponent(n + ".png")) }
        print("     visible \(w.isVisible) alpha \(w.alphaValue) frame \(w.frame) content \(w.contentView!.frame) flyout \(String(describing: st.flyout))")
        let one = face("side-1"), same = face("side-1b"); click(70, 112); let two = face("side-2"); check("the side buttons turn the page", one != nil && one == same && one != two)
        click(25, 25); check("its X closes it", !w.isVisible); a.openSettings(); pump(0.3); check("and it opens again", w.isVisible)
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13)!
        check("⌘W closes it", w.performKeyEquivalent(with: e) && !w.isVisible)
        // Settings kept by 1.3
        var old = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as! [String: Any]; old["glassGrain"] = 0.4; old["keysFor"] = 13; var k = old["keys"] as! [String: Any]; k["boardSize"] = nil; old["keys"] = k
        let r = Settings.read(try! JSONSerialization.data(withJSONObject: old)); check("settings from 1.3 open, with a key for full screen", r?.keys["boardSize"] == Action.defaults["boardSize"] && r?.keysFor == 16)
        k["ruler"] = ["code": 3, "mods": 512]; old["keys"] = k; let r2 = Settings.read(try! JSONSerialization.data(withJSONObject: old)); check("never taking one of yours", r2?.keys["boardSize"] == nil && r2?.keys["ruler"] == KeyCombo(3, 512))
        done()
    }
    /// Opens things the way a person does, again and again, and looks whether anything comes up empty.
    /// A short look on the real display: the pointer goes down the strip, and comes back to where it was.
    static func here(_ a: Conductor) {
        _ = fresh(a); let was = CGEvent(source: nil)!.location, top = NSScreen.screens[0].frame.maxY, f = a.strip.frame; pump(0.4)
        var off: CGFloat = 0, seen: [CGFloat] = [], t: [Double] = [], grown = false
        for i in 0...150 { let y = f.maxY - 8 - CGFloat(i) / 150 * (f.height - 16); if i % 30 == 0 { print("     step", i, "want", Int(f.maxY - y), "wave", Wave.shared.at.map { Int($0) } ?? -1, "pointer", Int(f.maxY - NSEvent.mouseLocation.y), "x", Int(NSEvent.mouseLocation.x - f.minX)) }; CGWarpMouseCursorPosition(CGPoint(x: f.midX, y: top - y)); let t0 = CACurrentMediaTime(); pump(0.014); t.append(CACurrentMediaTime() - t0); if let s = Wave.shared.at { seen.append(s); off = max(off, abs(s - (f.maxY - NSEvent.mouseLocation.y))) }; if i == 75 { live("here-mid", only: a.strip, clear: false); grown = true } }
        print("     followed \(seen.count) of 151, longest step \(t.max()! * 1000) ms", grown)
        check("the icons follow the real pointer (at most \(Int(off)) pt behind)", seen.count > 140 && off < 12)
        let m = StripMetrics(large: false); CGWarpMouseCursorPosition(CGPoint(x: f.midX, y: top - (f.maxY - m.middle(3, 0)))); pump(0.9); print("     want", Int(m.middle(3, 0)), "wave", Wave.shared.at ?? -1, "pointer", Int(f.maxY - NSEvent.mouseLocation.y)); check("the name shows at the real pointer (\(Names.shared.text))", Names.shared.text.hasPrefix("Board") && Names.shared.panel?.isVisible == true); live("here-name", only: Names.shared.panel, clear: false)
        CGWarpMouseCursorPosition(CGPoint(x: f.maxX + 260, y: top - f.midY)); pump(0.6); check("and all goes when it leaves", Wave.shared.at == nil && Names.shared.panel == nil)
        CGWarpMouseCursorPosition(was); a.openSettings(); pump(0.9); live("here-set", only: a.settingsWindow, clear: false); a.settingsWindow?.close(); done()
    }
    static func hide(_ a: Conductor) {
        let c = fresh(a), st = a.state; func away() -> Bool { a.sheets.allSatisfy { $0.canvas.alphaValue == 0 } }; func here() -> Bool { a.sheets.allSatisfy { $0.canvas.alphaValue == 1 } }
        st.select(.pen(.pen)); stroke(c, wave(300, 300, 200)); stroke(c, wave(300, 400, 200)); let n = c.page.items.map(\.id)
        a.perform(.ink); pump(0.3); check("the key hides the drawings", st.inkHidden && away() && a.strip.alphaValue == 1 && st.drawing); live("hidden")
        check("and changes nothing in them", c.page.items.map(\.id) == n && c.page.canUndo)
        st.select(.pen(.brush)); a.perform(.sizeUp); check("picking tools leaves them hidden", st.inkHidden)
        a.perform(.ink); pump(0.3); check("the same key brings them back", !st.inkHidden && here()); live("shown")
        a.perform(.ink); pump(0.3); stroke(c, wave(300, 500, 200)); check("drawing brings them back with the new stroke", !st.inkHidden && here() && c.page.items.count == 3)
        for x in [Action.undo, .redo, .board, .board] { a.perform(.ink); a.perform(x); pump(0.25); check("\(x.title) brings them back", !st.inkHidden && here()) }
        a.perform(.ink); pump(0.2); a.setDrawing(false); pump(0.3); a.setDrawing(true); pump(0.3); check("turning drawing on shows them", !st.inkHidden && here() && c.page.items.count == 3)
        a.perform(.board); pump(0.4); a.perform(.ink); pump(0.3); check("the small board's ink hides too, the board stays", away() && a.pane?.panel.alphaValue == 1); a.perform(.ink); pump(0.3); a.setBoard(false)
        st.select(.lasso); c.select([c.page.items[0].id]); pump(0.1); a.perform(.ink); pump(0.2); check("a selection is put down first", st.selected == 0 && c.page.items.count == 3); a.perform(.ink)
        for _ in 0..<9 { a.perform(.ink); pump(0.03) }; pump(0.4); check("quick presses end right", st.inkHidden && away()); a.perform(.ink); pump(0.3); check("and back", here())
        var old = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as! [String: Any]; old["keysFor"] = 14; var k = old["keys"] as! [String: Any]; k["ink"] = nil; k["pen.highlighter"] = ["code": 8, "mods": 0]; k["clear"] = nil; old["keys"] = k
        check("H where it is free", Settings.read(try! JSONSerialization.data(withJSONObject: old))?.keys["ink"] == KeyCombo(4))
        k["pen.highlighter"] = ["code": 4, "mods": 0]; old["keys"] = k; check("⇧H where it is not", Settings.read(try! JSONSerialization.data(withJSONObject: old))?.keys["ink"]?.label == "⇧H")
        k["ink"] = ["code": 9, "mods": 512]; old["keys"] = k; check("a key of yours is kept", Settings.read(try! JSONSerialization.data(withJSONObject: old))?.keys["ink"] == KeyCombo(9, 512))
        check("it can go in a circle menu", Action(id: "ink") == .ink)
        done()
    }
    static func edges(_ a: Conductor) {
        _ = fresh(a); a.perform(.board); pump(0.4); let o = a.pane!, b = o.pane!
        let area = NSScreen.screens[0].free; o.panel.setFrame(NSRect(x: area.midX - 300, y: area.midY - 200, width: 600, height: 400), display: true); pump(0.1)
        small(o, [CGPoint(x: 100, y: 200), CGPoint(x: 200, y: 200), CGPoint(x: 300, y: 200)]); let ink = o.canvas.page.items[0].bounds
        for e in b.edges {
            let f = o.panel.frame, q = CGPoint(x: e.frame.midX, y: e.frame.midY), p = e.at == .topLeft ? CGPoint(x: 3, y: b.bounds.maxY - 3) : e.at == .topRight ? CGPoint(x: b.bounds.maxX - 3, y: b.bounds.maxY - 3) : q
            check("\(e.at.rawValue) is under the pointer at its edge", b.hitTest(b.convert(p, to: b.superview)) === e)
            hold(e, by: CGPoint(x: -40, y: 30)); pump(0.25); let g = o.panel.frame
            let l = [NSCursor.FrameResizePosition.left, .topLeft].contains(e.at), r = [NSCursor.FrameResizePosition.right, .topRight].contains(e.at), t = [NSCursor.FrameResizePosition.top, .topLeft, .topRight].contains(e.at), m = e.at == .bottom
            check("and pulls only its side", abs(g.minX - f.minX - (l ? -40 : 0)) < 1 && abs(g.maxX - f.maxX - (r ? -40 : 0)) < 1 && abs(g.maxY - f.maxY - (t ? 30 : 0)) < 1 && abs(g.minY - f.minY - (m ? 30 : 0)) < 1)
        }
        check("the page itself is not taken", b.hitTest(b.convert(CGPoint(x: 12, y: b.bounds.maxY - 12), to: b.superview)) is CanvasView && b.hitTest(b.convert(CGPoint(x: 30, y: 20), to: b.superview)) === b.grip && b.hitTest(b.convert(CGPoint(x: b.bounds.maxX - 12, y: 12), to: b.superview)) === b.corner)
        check("the ink is untouched", o.canvas.page.items[0].bounds == ink)
        for e in b.edges { let f = o.panel.frame; hold(e, by: CGPoint(x: e.at == .left || e.at == .topLeft ? 3000 : -3000, y: e.at == .bottom ? 3000 : -3000)); pump(0.3)
            let g = o.panel.frame; check("never too small (\(Int(g.width)) x \(Int(g.height)))", g.width >= PaneBox.least.width && g.height >= PaneBox.least.height && area.contains(g)); o.panel.setFrame(f, display: true) }
        live("edges", only: o.panel, clear: false); done()
    }
    static func wave(_ a: Conductor) {
        _ = fresh(a); let m = StripMetrics(large: false)
        func spot(_ v: NSView) -> WaveSpot? { (v as? WaveSpot) ?? v.subviews.lazy.compactMap { spot($0) }.first }
        a.strip.contentView!.layoutSubtreeIfNeeded(); pump(0.2); guard let w = spot(a.strip.contentView!) else { check("the strip follows the pointer", false); done() }
        check("it covers the strip (\(w.frame.size))", w.bounds.size == CGSize(width: m.width, height: m.height)); w.updateTrackingAreas()
        check("with any app in front", w.trackingAreas.allSatisfy { $0.options.contains([.activeAlways, .mouseMoved]) })
        func go(_ y: CGFloat) { w.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: CGPoint(x: m.width / 2, y: m.height - y), modifierFlags: [], timestamp: 0, windowNumber: a.strip.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!) }
        pump(0.4); live("wave-rest", only: a.strip, clear: false)
        check("the middles are right", m.middle(0, 0) == m.pad + m.cell / 2 && m.middle(3, 0) == m.top(of: .board) + m.cell / 2 && m.middle(4, 1) == m.height - m.pad - m.cell / 2)
        for (i, p) in [(0, m.middle(0, 2)), (1, m.middle(1, 0)), (2, m.middle(3, 0) + 12)] { go(p); pump(0.5); check("it is where the pointer is", abs((Wave.shared.at ?? -1) - p) < 1); live("wave-\(i)", only: a.strip, clear: false) }
        func text() -> String { Names.shared.text.components(separatedBy: "  (")[0] }
        go(m.middle(0, 3)); pump(0.6); check("the name goes with it", text() == "Lasso"); go(m.middle(3, 0)); pump(0.15); check("even when an icon was never told (\(text()))", text() == "Board")
        Names.shared.hide(); go(m.middle(3, 0) + 3); pump(0.6); check("after a press it stays away on that icon", Names.shared.panel == nil); go(m.middle(3, 1)); pump(0.6); check("and comes at the next", text() == "Save")
        go(m.middle(3, 0)); pump(0.1); check("or when you come back", text() == "Board")
        let s = (0..<4).map { Wave.size(CGFloat($0) * m.cell, cell: m.cell) }; print("     sizes", s); check("the one under it most, the next a little, the third hardly", s[0] == 1.45 && s[1] > 1.1 && s[1] < 1.2 && s[2] < 1.01)
        let t0 = CACurrentMediaTime(); for i in 0..<240 { go(CGFloat(i) * 1.9); pump(0.004) }; print("     240 moves took", CACurrentMediaTime() - t0)
        w.mouseExited(with: NSEvent.enterExitEvent(with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!); pump(0.6); live("wave-after", only: a.strip, clear: false)
        check("everything is back after", Wave.shared.at == nil && (try? Data(contentsOf: out.appendingPathComponent("wave-after.png"))) == (try? Data(contentsOf: out.appendingPathComponent("wave-rest.png"))))
        go(100); a.setDrawing(false); pump(0.3); check("and when the strip goes", Wave.shared.at == nil); done()
    }
    /// The real panels over a busy backdrop, and how each lets it through.
    static func plate(_ a: Conductor) {
        _ = fresh(a); let st = a.state; st.flyout = .pens; a.openSettings(); pump(0.3); st.flyout = .pens; pump(0.5); print("     panels", a.flyouts.keys.map(\.rawValue))
        func img(_ w: NSWindow) -> CGImage? { typealias Shot = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?; let f = unsafeBitCast(dlsym(dlopen(nil, RTLD_LAZY), "CGWindowListCreateImageFromArray"), to: Shot.self)
            let l = UnsafeMutablePointer<UnsafeRawPointer?>.allocate(capacity: 1); l[0] = UnsafeRawPointer(bitPattern: w.windowNumber); defer { l.deallocate() }; return f(.null, CFArrayCreate(nil, l, 1, nil), 1)?.takeRetainedValue() }
        func at(_ w: NSWindow!, _ n: String, _ x: CGFloat, _ y: CGFloat) -> String {
            // macOS sometimes hands back an empty picture, of any window. An empty one is asked for again, and said.
            for i in 0..<30 { let r = once(w, n, x, y); if r != "none", !r.hasSuffix(" 0.000") { if i > 0 { print("     \(n): empty \(i) times first") }; return r }; pump(0.1) }
            return "none"
        }
        func once(_ w: NSWindow!, _ n: String, _ x: CGFloat, _ y: CGFloat) -> String { guard let w, let i = img(w) else { return "none" }; png(i, "plate-" + n); let r = NSBitmapImageRep(data: NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!)!, k = CGFloat(i.width) / w.frame.width, c = r.colorAt(x: min(i.width - 1, Int(x * k)), y: min(i.height - 1, Int(y * k)))!; return String(format: "%.3f %.3f", c.redComponent, c.alphaComponent) }
        let s = at(a.strip, "strip", 22, 43), p = at(a.settingsWindow!, "settings", 120, 500), f = at(a.flyouts[.pens], "pens", 6, 60); print("     strip", s, "settings", p, "pens", f)
        func same(_ x: String, _ y: String) -> Bool { let p = x.split(separator: " ").compactMap { Double($0) }, q = y.split(separator: " ").compactMap { Double($0) }; return p.count == 2 && q.count == 2 && zip(p, q).allSatisfy { abs($0 - $1) < 1.5 / 255 } }       // one step of rounding
        check("strip, panels and Settings are one and the same", same(s, p) && same(p, f))
        st.s.hubLook.solid = 0.8; pump(0.3); let p1 = at(a.settingsWindow!, "settings", 120, 500); check("the hub changes alone", same(p1, p)); st.s.settingsLook = st.s.hubLook; pump(0.3); let s2 = at(a.strip, "strip", 22, 43), p2 = at(a.settingsWindow!, "settings", 120, 500); print("     at 80%", s2, p2); check("and the two match again", same(s2, p2) && !same(s2, s)); 
        // Glass, each on its own
        for (i, l) in [Look(style: .clear), Look(style: .thick), Look(style: .clear, dark: 0.95)].enumerated() {
            st.s.hubLook = Look(); st.s.settingsLook = l; pump(0.4); live("look-set-\(i)", only: a.settingsWindow, clear: false); check("Settings in \(l.style.title) leaves the hub plain", same(at(a.strip, "x", 22, 43), s))
            st.s.hubLook = l; st.s.settingsLook = Look(); pump(0.4); live("look-hub-\(i)", only: a.strip, clear: false); check("and the other way round", same(at(a.settingsWindow!, "x", 120, 500), p))
        }
        var q = Look(); q.opacity = 0.8; q.style = .clear; check("plain and glass each keep their own opacity", q.opacity == 0.7 && { q.opacity = 0.3; q.style = .plain; return q.opacity == 0.8 }() && Look(solid: 0.1).opacity == 0.75)
        // The real button
        st.s.hubLook = Look(style: .thick, dark: 0.5); st.advanced = true; a.settingsWindow?.contentView = a.settingsPage(.general); pump(0.5); live("look-page", only: a.settingsWindow, clear: false)
        func press(_ x: CGFloat, _ y: CGFloat) { let w = a.settingsWindow!; drag(w, CGPoint(x: x, y: w.frame.height - y), CGPoint(x: x, y: w.frame.height - y), wait: 0.05); pump(0.3) }
        // It is further down the page than the window is tall.
        func roll(_ v: NSView) -> NSScrollView? { (v as? NSScrollView) ?? v.subviews.lazy.compactMap { roll($0) }.first }
        if let r = roll(a.settingsWindow!.contentView!) { r.contentView.scroll(to: CGPoint(x: 0, y: 120)); r.reflectScrolledClipView(r.contentView); pump(0.3) } else { check("the page scrolls", false) }
        let before = st.s.settingsLook; for y in stride(from: CGFloat(482), to: 562, by: 6) where st.s.settingsLook == before { press(790, y) }
        check("the button makes both the same (\(st.s.settingsLook.style.title))", st.s.settingsLook == st.s.hubLook && st.s.hubLook == Look(style: .thick, dark: 0.5))
        let kept = Settings.read(try! JSONEncoder().encode(st.s)); check("both are remembered", kept?.hubLook == st.s.hubLook && kept?.settingsLook == st.s.settingsLook)
        var old = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as! [String: Any]; old["hubLook"] = nil; old["settingsLook"] = nil; old["glass"] = "clear"; old["glassOpacity"] = 0.6; let n14 = Settings.read(try! JSONSerialization.data(withJSONObject: old)); check("settings from 1.4 start plain", n14?.hubLook == Look() && n14?.settingsLook == Look())
        st.s.hubLook = Look(); st.s.settingsLook = Look(); a.settingsWindow?.contentView = a.settingsPage(.shortcuts); pump(0.4); st.flyout = .pens; pump(0.5); _ = at(a.strip, "strip", 22, 43); _ = at(a.settingsWindow!, "settings", 120, 500)
        done()
    }
    static func blanks(_ a: Conductor) {
        _ = fresh(a); let st = a.state; var n = 0
        func look(_ w: NSWindow?, _ what: String, _ wait: Double = 0.35) { pump(wait); n += 1; live("b-\(what)-\(n)", only: w, clear: false)
            guard ProcessInfo.processInfo.environment["MASHI_DIG"] != nil, let w, empty("b-\(what)-\(n)") else { return }
            live("dig-strip", only: a.strip, clear: false)
            func info() -> String { let i = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(w.windowNumber)) as? [[String: Any]])?.first; return "on \(i?["kCGWindowIsOnscreen"] ?? "-") alpha \(i?["kCGWindowAlpha"] ?? "-") mem \(i?["kCGWindowMemoryUsage"] ?? "-") sharing \(i?["kCGWindowSharingState"] ?? "-")" }
            print("     empty:", Date().formatted(.dateTime.hour().minute().second().secondFraction(.fractional(3))), what, n, "strip empty", empty("dig-strip"), info(), "layers", w.contentView?.layer?.sublayers?.count ?? -1)
            for t in [0.05, 0.3, 1.0, 2.0] { pump(t); live("dig-\(n)-\(t)", only: w, clear: false); print("     after \(t) more: empty", empty("dig-\(n)-\(t)"), info()) }
        }
        func empty(_ f: String) -> Bool { guard let r = (try? Data(contentsOf: out.appendingPathComponent(f + ".png"))).flatMap({ NSBitmapImageRep(data: $0) }) else { return true }
            for i in 1..<20 { if (r.colorAt(x: r.pixelsWide * i / 20, y: r.pixelsHigh / 2)?.brightnessComponent ?? 1) < 0.3 { return false } }; return true }
        for _ in 0..<5 {
            a.openSettings(); let w = a.settingsWindow!; look(w, "open")
            for y in [112, 148, 184, 220, 256, 76] as [CGFloat] { drag(w, CGPoint(x: 70, y: w.frame.height - y), CGPoint(x: 70, y: w.frame.height - y), wait: 0.02); look(w, "tab") }
            w.close(); pump(0.1)
            a.perform(.board); look(a.pane?.panel, "pane"); a.perform(.boardSize); look(a.pager, "pager"); a.perform(.boardSize); look(a.pane?.panel, "small"); a.setBoard(false)
            for f in Flyout.allCases { st.flyout = f; pump(0.35); if let p = a.flyouts[f] { look(p, "fly", 0) } }; st.flyout = nil; pump(0.1)
        }
        check("\(n) pictures", n > 50); done()
    }
    private static func shotData(_ w: NSWindow) -> Data { let v = w.contentView!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: r); return r.tiffRepresentation! }

    /// Waits to be asked to quit by another program. See quit.sh.
    static func quitTest(_ a: Conductor) { _ = fresh(a); if let h = ProcessInfo.processInfo.environment["MASHI_HELPER"] { Quitting.helpers.append(h) }; print("ready"); fflush(stdout) }
}
#endif

#if SELFTEST
extension Settings {
    /// As it is for someone with a tablet, which most checks are about.
    static var tablet: Settings { var s = Settings(); s.mouseDraws = false; s.mouseChosen = true; return s }
}
#endif
