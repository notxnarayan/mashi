#if SELFTEST
import AppKit

/// Pen, mouse and trackpad used at the same time.
extension SelfTest {
    /// An event as the driver or the trackpad sends it. `d` is how far the pointer went.
    static func raw(_ type: CGEventType, _ p: CGPoint, pen: Bool, _ pressure: Double = 0, d: CGPoint = .zero) -> NSEvent {
        let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: p.x, y: NSScreen.screens[0].frame.height - p.y), mouseButton: .left)!
        e.setIntegerValueField(.mouseEventSubtype, value: pen ? 1 : 0)
        e.setIntegerValueField(.mouseEventDeltaX, value: Int64(d.x)); e.setIntegerValueField(.mouseEventDeltaY, value: Int64(-d.y))
        if pen { e.setDoubleValueField(.tabletEventPointPressure, value: pressure); e.setDoubleValueField(.mouseEventPressure, value: pressure) }
        return NSEvent(cgEvent: e)!
    }
    static func mix(_ a: Conductor) {
        let c = fresh(a), st = a.state, o = a.overlays[0]
        st.select(.pen(.pen)); a.routePointer(); pump(0.4)
        var flips = 0, was = o.panel.ignoresMouseEvents, cur = CGPoint(x: 400, y: 400)
        func see() { if o.panel.ignoresMouseEvents != was { was.toggle(); flips += 1 } }
        // The pen lies on the tablet and trembles while the trackpad is in use.
        let lying = CGPoint(x: 900, y: 300)
        func tremble(_ i: Int) { let q = CGPoint(x: lying.x + CGFloat(i % 3 - 1), y: lying.y + CGFloat(i % 2)); a.sense(raw(.mouseMoved, q, pen: true, d: CGPoint(x: q.x - cur.x, y: q.y - cur.y)), outside: o.panel.ignoresMouseEvents); see() }
        func finger(_ t: CGEventType = .mouseMoved, _ dx: CGFloat = 4) { cur.x += dx; a.sense(raw(t, cur, pen: false, d: CGPoint(x: dx, y: 0)), outside: o.panel.ignoresMouseEvents); see() }
        for i in 0..<100 { finger(); tremble(i); pump(0.004) }
        check("a pen lying on the tablet does not fight the trackpad (\(flips) switches in 100 moves)", flips == 0)
        flips = 0; finger(.leftMouseDown, 0); for i in 0..<30 { tremble(i); finger(.leftMouseDragged); pump(0.004) }; finger(.leftMouseUp, 0)
        check("nor cut a trackpad press in two (\(flips) switches)", flips == 0 && o.panel.ignoresMouseEvents)
        // Picking the pen up again, and putting it down.
        func pen(_ q: CGPoint, _ t: CGEventType = .mouseMoved) { a.sense(raw(t, q, pen: true, 0.4, d: CGPoint(x: q.x - cur.x, y: q.y - cur.y)), outside: o.panel.ignoresMouseEvents); cur = q; see() }
        pump(0.3); for i in 1...8 { pen(CGPoint(x: 900 + CGFloat(i) * 3, y: 300)) }; check("the pen takes over within a few points", !o.panel.ignoresMouseEvents)
        flips = 0; for i in 9...60 { pen(CGPoint(x: 900 + CGFloat(i) * 3, y: 300)); if i % 4 == 0 { finger(.mouseMoved, 1) }; if i == 30 { finger(.leftMouseDown, 0); finger(.leftMouseUp, 0) } }
        check("a palm on the trackpad does not take it from a moving pen", flips == 0)
        pump(1.9); check("a pen left lying gives the clicks back by itself", o.panel.ignoresMouseEvents); see(); flips = 0; let there = cur; for i in 0..<60 { pen(CGPoint(x: there.x + CGFloat(i % 3 - 1), y: there.y)); pump(0.008) }; check("and stays out of the way", flips == 0)
        pen(CGPoint(x: 300, y: 700)); check("put down somewhere else it draws at once", !o.panel.ignoresMouseEvents); pen(CGPoint(x: 300, y: 700), .leftMouseDown); flips = 0; for _ in 0..<10 { finger() }; pump(2); check("a pen pressed and held still keeps its turn", flips == 0 && !o.panel.ignoresMouseEvents); pen(CGPoint(x: 300, y: 700), .leftMouseUp)
        pump(0.3); finger(); check("after it, the trackpad takes over on its first move", o.panel.ignoresMouseEvents)
        // Two fingers scroll while the pen lies there and is jogged, even hard enough to press.
        func scroll(_ phase: Int64) { let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0)!; e.location = CGPoint(x: cur.x, y: NSScreen.screens[0].frame.height - cur.y)
            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1); e.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase); a.sense(NSEvent(cgEvent: e)!, outside: true); see() }
        var lay = CGPoint(x: 902, y: 302)
        func jog(_ t: CGEventType, _ q: CGPoint) { let e = raw(t, q, pen: true, 0.3, d: CGPoint(x: q.x - lay.x, y: q.y - lay.y)); lay = q; a.sense(e, outside: o.panel.ignoresMouseEvents); if t == .leftMouseDown { c.mouseDown(with: e) } else if t == .leftMouseUp { c.mouseUp(with: e) }; see() }
        let spot = CGPoint(x: 902, y: 302), drawn = c.page.items.count; pen(spot); pump(1.9); for _ in 0..<5 { finger(); pump(0.01) }; flips = 0
        check("nothing is in the way before you scroll", a.shield?.isVisible != true); scroll(1); jog(.mouseMoved, spot)
        check("while you scroll, the spot the pen lies on is covered", a.shield?.isVisible == true && a.shield!.frame.contains(CGPoint(x: spot.x + Stage.away, y: spot.y)) && a.shield!.frame.width < 100 && a.shield!.ignoresMouseEvents == false)
        for i in 0..<60 { scroll(2); jog(.mouseMoved, CGPoint(x: spot.x + CGFloat(i % 4) * 7, y: spot.y)); if i % 15 == 7 { jog(.leftMouseDown, spot); jog(.leftMouseUp, spot) }; pump(0.004) }
        check("a pen jogged while you scroll takes nothing over (\(flips) switches)", flips == 0 && o.panel.ignoresMouseEvents)
        check("and draws nothing", !c.isDrawing && c.page.items.count == drawn)
        scroll(4); check("the cover goes as the fingers lift", a.shield?.isVisible == false)
        jog(.leftMouseDown, spot); jog(.leftMouseUp, spot); check("a knock just after is no press either", flips == 0 && c.page.items.count == drawn)
        scroll(1); for i in 1...6 { pen(CGPoint(x: 902 + CGFloat(i) * 9, y: 302)) }; check("really picked up in the middle of a scroll, it takes over", !o.panel.ignoresMouseEvents && a.shield?.isVisible == false); scroll(4); pen(spot); pump(1.9); finger()
        scroll(1); scroll(2); pump(0.9); check("a scroll whose end is lost leaves no cover behind", a.shield?.isVisible == false)
        for i in 1...8 { pen(CGPoint(x: 902 + CGFloat(i) * 3, y: 302)) }; check("picked up again, the pen is back at once", !o.panel.ignoresMouseEvents)
        pen(cur, .leftMouseDown); check("and its press counts", !a.turns.stray); pen(cur, .leftMouseUp)
        flips = 0; for i in 1...20 { pen(CGPoint(x: cur.x + 3, y: cur.y)); if i % 3 == 0 { scroll(2) } }; check("a palm that scrolls does not take the pen away while it moves", flips == 0); scroll(4)
        pump(0.35); scroll(1); check("put down, scrolling gives the pointer back straight away", o.panel.ignoresMouseEvents); scroll(4)
        pump(0.5); a.sense(raw(.leftMouseDown, cur, pen: false), outside: true); check("a real trackpad click is never called stray", !a.turns.stray); a.sense(raw(.leftMouseUp, cur, pen: false), outside: true)
        // A tablet that works like a mouse: its pen moves on from wherever the pointer is.
        flips = 0; for i in 0..<60 { finger(); cur.x += CGFloat(i % 2 * 2 - 1); a.sense(raw(.mouseMoved, cur, pen: true, d: CGPoint(x: CGFloat(i % 2 * 2 - 1), y: 0)), outside: true); see(); pump(0.002) }; check("the same for tablets set to work like a mouse (\(flips))", flips == 0)
        // Hovering at the edge of its reach
        func edge(_ into: Bool) { let e = CGEvent(source: nil)!; e.type = .tabletProximity; e.setIntegerValueField(.tabletProximityEventEnterProximity, value: into ? 1 : 0); a.sense(NSEvent(cgEvent: e)!, outside: true); see() }
        pump(0.5); pen(CGPoint(x: 1000, y: 700)); flips = 0; for i in 0..<20 { edge(i % 2 == 1); pump(0.01) }; check("no flicker at the edge of the pen's reach (\(flips))", flips == 0); edge(false); pump(0.3); check("lifted away, clicks go through again", o.panel.ignoresMouseEvents)
        // A finger brushes the trackpad during a stroke.
        c.mouseDown(with: event(.leftMouseDown, CGPoint(x: 300, y: 300), 0.5)); for i in 1...10 { c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 300 + CGFloat(i) * 10, y: 300), 0.5)) }
        c.mouseDragged(with: raw(.leftMouseDragged, CGPoint(x: 14900, y: 800), pen: false)); c.mouseUp(with: raw(.leftMouseUp, CGPoint(x: 14900, y: 800), pen: false))
        check("a brush of the trackpad does not end a stroke", c.isDrawing)
        for i in 11...20 { c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 300 + CGFloat(i) * 10, y: 300), 0.5)) }; c.mouseUp(with: event(.leftMouseUp, CGPoint(x: 500, y: 300), 0))
        check("or bend it", c.page.items.count == 1 && c.page.items[0].bounds.width < 230 && c.page.items[0].bounds.width > 190 && c.page.items[0].bounds.height < 20)
        c.mouseDown(with: event(.leftMouseDown, CGPoint(x: 300, y: 500), 0.5)); c.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 400, y: 500), 0.5)); c.mouseUp(with: raw(.leftMouseUp, CGPoint(x: 14900, y: 800), pen: false)); pump(0.6); check("a stroke whose own release is lost still ends", !c.isDrawing && c.page.items.count == 2)
        // Someone new, without a tablet
        a.setDrawing(false); pump(0.3); st.s = Settings(); a.setDrawing(true); pump(1.8)
        finger(); check("for someone new the mouse draws from the start", st.s.mouseDraws && !o.panel.ignoresMouseEvents)
        finger(); pump(0.1); check("moving it does not change that", st.s.mouseDraws && !st.s.mouseChosen)
        pen(CGPoint(x: cur.x + 30, y: cur.y)); pen(CGPoint(x: cur.x + 30, y: cur.y)); pump(0.1)
        check("a tablet takes over by itself", !st.s.mouseDraws && st.s.mouseChosen)
        pump(1.8); for _ in 0..<6 { finger() }; pump(0.1); check("and the mouse clicks your apps again", o.panel.ignoresMouseEvents)
        st.s.mouseDraws = true; pen(CGPoint(x: cur.x + 30, y: cur.y)); pump(0.1); check("turned on by you, it stays on", st.s.mouseDraws)
        var old = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as! [String: Any]; old["mouseChosen"] = nil; old["mouseDraws"] = false
        let kept = Settings.read(try! JSONSerialization.data(withJSONObject: old)); old["mouseDraws"] = true; let on = Settings.read(try! JSONSerialization.data(withJSONObject: old))
        check("earlier settings stay as they were", kept?.mouseDraws == false && kept?.mouseChosen == true && on?.mouseDraws == true)
        done()
    }
}
#endif
