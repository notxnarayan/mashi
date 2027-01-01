import AppKit

/// Whose turn is it, the pen's or the mouse's? They share one pointer, and a pen left on the tablet
/// goes on reporting while a trackpad is in use. So a turn passes only to the one that means it:
/// by pressing, or by really moving. While something is pressed it does not pass at all.
final class Turns {
    private(set) var pen = false
    private var held: Bool?                          // pressed, and by which: true for the pen
    private var mouseAt = -10.0, penMoved = -10.0    // when each was last really used
    private var step = (sum: CGPoint.zero, since: -10.0), slide = (sum: CGPoint.zero, since: -10.0)
    private var last: CGPoint?, leaving: Double?, laid = false

    static let nudge: CGFloat = 4, push: CGFloat = 10     // points: enough to mean it, and enough while the mouse is busy
    static let settle = 1.5, gone = 0.12

    func note(_ e: NSEvent, pen isPen: Bool, at now: Double) {
        // A release that never arrived must not hold the turn for ever.
        if held != nil, Stage.real, NSEvent.pressedMouseButtons == 0 { held = nil }
        switch e.type {
        case .tabletProximity: e.isEnteringProximity ? enter(now) : leave(now)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            guard held == nil else { return }
            // While the pen is busy in the air a press on the trackpad is a stray palm.
            if !isPen, pen, now - penMoved < 0.25 { return }
            held = isPen; take(isPen, now)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            if held == isPen { held = nil }
            if isPen { penMoved = now } else { mouseAt = now }
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .tabletPoint:
            if e.type != .tabletPoint, e.subtype == .tabletProximity { e.isEnteringProximity ? enter(now) : leave(now); return }
            isPen ? penWent(e, now) : mouseWent(e, now)
        default: break
        }
    }
    /// Call when `wake` comes round.
    func check(_ now: Double) {
        guard held == nil else { return }
        if let l = leaving, now - l >= Turns.gone { leaving = nil; pen = false }
        if pen, now - penMoved >= Turns.settle { pen = false; laid = true }     // put down, not held
    }
    /// When to look again, if nothing happens before.
    var wake: Double? { pen && held == nil ? min(penMoved + Turns.settle, (leaving ?? .infinity) + Turns.gone) : nil }
    func forget() { pen = false; held = nil; leaving = nil; last = nil; laid = false; mouseAt = -10; penMoved = -10 }

    private func take(_ p: Bool, _ now: Double) {
        pen = p; leaving = nil; laid = !p
        step = (.zero, now); slide = (.zero, now)
        if p { penMoved = now } else { mouseAt = now }
    }
    private func enter(_ now: Double) {
        leaving = nil
        if held == nil, !laid { take(true, now) }
    }
    private func leave(_ now: Double) { if pen, held == nil { leaving = now } }

    private func penWent(_ e: NSEvent, _ now: Double) {
        let p = NSEvent.mouseLocationOf(e), by = CGPoint(x: e.deltaX, y: -e.deltaY)
        // A tablet that maps to the screen jumps back from wherever the mouse took the pointer, and one that
        // works like a mouse starts from there. Either way the shorter of the two is what the pen itself did.
        let from = last.map { CGPoint(x: p.x - $0.x, y: p.y - $0.y) } ?? CGPoint(x: now - mouseAt < 0.4 ? 0 : Turns.push, y: 0)     // first heard of: only if the mouse is quiet
        let d = hypot(from.x, from.y) <= hypot(by.x, by.y) || by == .zero ? from : by
        last = p
        if held == true { penMoved = now; return }
        guard held == nil else { return }
        if now - step.since > 0.3 { step = (.zero, now) }
        step.sum.x += d.x; step.sum.y += d.y
        let far = hypot(step.sum.x, step.sum.y)
        if pen { leaving = nil; if far >= Turns.nudge { penMoved = now; step = (.zero, now) } }
        else if far >= (now - mouseAt < 0.4 ? Turns.push : Turns.nudge) { take(true, now) }
    }
    private func mouseWent(_ e: NSEvent, _ now: Double) {
        guard held != true else { return }
        guard pen, held == nil else { mouseAt = now; return }
        if now - slide.since > 0.3 { slide = (.zero, now) }
        slide.sum.x += e.deltaX; slide.sum.y += e.deltaY
        // Not while the pen is being moved about: then it is a palm on the trackpad.
        if now - penMoved >= 0.25, hypot(slide.sum.x, slide.sum.y) >= 1 { take(false, now) }
    }
}
extension NSEvent {
    /// Where on the screen an event happened, whichever window got it.
    static func mouseLocationOf(_ e: NSEvent) -> CGPoint { e.window?.convertPoint(toScreen: e.locationInWindow) ?? e.locationInWindow }
}
