#if SELFTEST
import AppKit

/// Does it stay quick after a long time?
extension SelfTest {
    static func footprint() -> Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return Double(i.phys_footprint) / 1_048_576
    }
    static func mid(_ v: [Double]) -> String { let s = v.sorted(); guard !s.isEmpty else { return "-" }; return String(format: "%6.2f usual %6.2f slow %6.2f worst", s[s.count / 2], s[Int(Double(s.count) * 0.98)], s.last!) }
    /// The sheet you see against the drawing it stands for, after everything that can change it.
    static func sheet(_ a: Conductor) {
        let c = fresh(a), st = a.state, w = c.window!
        func same(_ what: String) { w.displayIfNeeded(); CATransaction.flush(); check("what you see is what is there: \(what)", drift(c.shown, c.image!) <= 1) }
        same("nothing yet"); check("an empty sheet holds no pictures", c.filled == 0)
        let tools: [Tool] = [.pen(.pen), .pen(.brush), .pen(.highlighter), .pen(.airbrush), .pen(.pencil), .shape(.arrow), .shape(.ellipse)]
        for i in 0..<21 { st.select(tools[i % 7]); stroke(c, wave(120 + CGFloat(i * 53 % 900), 100 + CGFloat(i * 97 % 700), 240)) }
        same("strokes"); print("     \(c.filled) of 24 pictures in use")
        st.select(.eraser(.precise)); stroke(c, wave(200, 400, 700)) { _ in 1 }; same("erased"); st.select(.eraser(.soft)); stroke(c, wave(200, 300, 700)) { _ in 1 }; same("softly erased")
        let was = c.image!; Pictures.forget(); c.rebuild(); check("cutting a mark from the old picture gives the same as drawing it all again", drift(was, c.image!) <= 3)
        st.select(.eraser(.precise)); let all = c.page.items; for i in 0..<30 { stroke(c, wave(150, 150 + CGFloat(i) * 22, 1100)) { _ in 0.5 } }
        let worn = c.image!; Pictures.forget(); c.rebuild(); check("nor does that wear off after 30 marks on top of each other", drift(worn, c.image!) <= 5); for _ in 0..<30 { a.perform(.undo) }; check("all undone", c.page.items.count == all.count); same("and back again")
        st.select(.eraser(.area)); stroke(c, ring(CGPoint(x: 700, y: 400), 160, 120)); same("an area"); for _ in 0..<3 { a.perform(.undo) }; same("undo"); a.perform(.redo); same("redo")
        st.select(.lasso); stroke(c, ring(CGPoint(x: 600, y: 450), 400, 300)); if st.selected > 0 { let g = CGPoint(x: c.pose.center.x, y: c.pose.center.y); stroke(c, [g, CGPoint(x: g.x + 40, y: g.y + 20), CGPoint(x: g.x + 90, y: g.y + 50)]); pump(0.6) }; a.perform(.letGo); same("moved")
        st.select(.pen(.fading)); stroke(c, wave(300, 500, 300)); same("fading ink leaves nothing behind")
        a.setBoard(true, full: true); same("the board"); st.select(.pen(.pen)); stroke(c, wave(300, 500, 300)); same("ink on it")
        c.look(Sight(zoom: 2.3, x: -300, y: -500)); pump(0.6); same("zoomed"); stroke(c, wave(300, 300, 500)); same("drawn zoomed"); c.look(Sight(zoom: 2.3, x: -420, y: -380)); pump(0.3); same("moved about"); c.glide(to: Sight()); pump(0.8); same("and home")
        a.perform(.pageNew); same("a new page"); check("which holds no pictures", c.filled == 0); a.perform(.pageBack); pump(0.3); same("back"); a.setBoard(false); same("over your apps again"); a.perform(.clear); same("cleared"); check("and lets go of them all", c.filled == 0)
        done()
    }
    static func long(_ a: Conductor) {
        let c = fresh(a), st = a.state, w = c.window!, t0 = CACurrentMediaTime()
        func show() { w.displayIfNeeded(); CATransaction.flush() }
        var why: [String] = []
        func line(_ pts: [CGPoint]) -> (move: [Double], up: Double) {
            var m: [Double] = []
            m.append(ms { c.mouseDown(with: event(.leftMouseDown, pts[0], 0.4)); show() })
            for (i, p) in pts.dropFirst().enumerated() { let e = event(.leftMouseDragged, p, 0.4 + 0.3 * sin(Double(i) * 0.1)); var x = 0.0, y = 0.0; m.append(ms { x = ms { c.mouseDragged(with: e) }; y = ms { w.displayIfNeeded() }; CATransaction.flush() }); if m.last! > 16 { why.append(String(format: "%d: handling %.0f drawing %.0f sending %.0f", i, x, y, m.last! - x - y)) } }
            let e = event(.leftMouseUp, pts.last!, 0); return (m, ms { c.mouseUp(with: e); show() })
        }
        if ProcessInfo.processInfo.environment["MASHI_PART"] != "strokes" {
            st.select(.pen(.pen)); print("N= many strokes (ms)")
            for block in 0..<6 {
                var m: [Double] = [], u: [Double] = [], gaps: [Double] = []
                for i in 0..<200 {
                    let n = block * 200 + i, x = 100 + CGFloat(n * 37 % 1250), y = 100 + CGFloat(n * 53 % 700)
                    let r = line((0..<24).map { CGPoint(x: x + CGFloat($0) * 3, y: y + sin(CGFloat($0) * 0.6) * 14) }); m += r.move; u.append(r.up)
                }
                let s = CACurrentMediaTime(); while CACurrentMediaTime() - s < 1.4 { gaps.append(ms { RunLoop.main.run(until: Date() + 0.004) } - 4) }     // autosave runs in here
                var sv = 0.0; sv = ms { Session.save(a.pages, boardOn: false, light: false, wait: true) }
                st.select(.eraser(.precise)); let er = line((0..<20).map { CGPoint(x: 300 + CGFloat($0) * 12, y: 400) }); a.perform(.undo); st.select(.pen(.pen))
                print("N= \(c.page.items.count): \(why.count) of \(m.count) over 16 ms, move \(mid(m)) | lift \(mid(u)) | pauses \(mid(gaps)) | save \(Int(sv)) | erase move \(mid(er.move)) lift \(Int(er.up)) | \(Int(footprint())) MB"); fflush(stdout)
                if CACurrentMediaTime() - t0 > 40 { break }
            }
            var costs: [Double] = []
            st.select(.eraser(.precise)); for i in 0..<60 { let y = 120 + CGFloat(i * 11 % 700); costs.append(line((0..<16).map { CGPoint(x: 120 + CGFloat(i * 97 % 900) + CGFloat($0) * 18, y: y + sin(CGFloat($0)) * 12) }).up); if CACurrentMediaTime() - t0 > 46 { break } }
            print("N= rubbing out, again and again: first 10 \(mid(Array(costs.prefix(10)))) | last 10 \(mid(Array(costs.suffix(10)))) after \(costs.count)")
        } else {
            // The quick way has to look like the plain way.
            func scribble(_ n: Int, _ r: CGFloat, _ a: (Int) -> CGFloat) -> [Sample] { (0..<n).map { let f = CGFloat($0) * 0.5; return Sample(p: CGPoint(x: 160 + cos(f * 0.05) * (60 + f * 0.08), y: 130 + sin(f * 0.063) * (50 + f * 0.05)), r: r * (0.8 + 0.2 * sin(f * 0.02)), a: a($0)) } }
            for (name, nib, r, tex, op, er, va) in [("pen", InkStyle.Nib.round, 2.0, 0.0, 1.0, false, false), ("brush", .round, 14, 0, 1, false, false), ("see-through", .round, 6, 0, 0.4, false, false), ("pencil", .round, 3, 0.7, 0.95, false, true), ("wide faint", .round, 22, 0, 0.8, false, true), ("highlighter", .chisel(0.6), 10, 0, 0.4, false, false), ("eraser", .round, 12, 0, 1, true, false)] as [(String, InkStyle.Nib, CGFloat, CGFloat, CGFloat, Bool, Bool)] {
                var k = InkStyle(color: RGB(0xE5303A)); k.nib = nib; k.texture = tex; k.opacity = op; k.erases = er
                let s = scribble(1500, r) { va ? 0.55 + 0.45 * sin(CGFloat($0) * 0.013) : 1 }, box = CGRect(x: 0, y: 0, width: 330, height: 270)
                func pic(_ f: (CGContext) -> Void) -> CGImage { let q = Texture.context(660, 540, Texture.sRGB); q.scaleBy(x: 2, y: 2); if er { q.setFillColor(RGB(0x2F62C9).cg()); q.fill(box) }; f(q); return q.makeImage()! }
                var x: CGImage!, y: CGImage!; let t1 = ms { x = pic { Ink.plain($0, s, k, clip: box) } }, t2 = ms { y = pic { Ink.draw($0, s, k, clip: box) } }
                // The truth: eight times finer, then averaged.
                func bytes(_ i: CGImage) -> [UInt8] { [UInt8](i.dataProvider!.data! as Data) }
                let big = Texture.context(660 * 8, 540 * 8, Texture.sRGB); big.scaleBy(x: 16, y: 16); if er { big.setFillColor(RGB(0x2F62C9).cg()); big.fill(box) }
                if tex == 0 { for gx in 0..<33 { for gy in 0..<27 { Ink.plain(big, s, k, clip: CGRect(x: gx * 10, y: gy * 10, width: 10, height: 10)) } } }
                let bi = big.makeImage()!, bb = bytes(bi), xb = bytes(x), yb = bytes(y), row = x.bytesPerRow, brow = bi.bytesPerRow
                var ex = 0, ey = 0, nx = 0, ny = 0, moved = 0, at = CGPoint.zero, most = 0
                for py in 0..<540 { for px in 0..<660 { let o = py * row + px * 4 + 3; if abs(Int(xb[o]) - Int(yb[o])) > 8 { moved += 1 }
                    if abs(Int(xb[o]) - Int(yb[o])) > most { most = abs(Int(xb[o]) - Int(yb[o])); at = CGPoint(x: px, y: py) }
                    if tex == 0 { var sum = 0; for j in 0..<8 { for i in 0..<8 { sum += Int(bb[(py * 8 + j) * brow + (px * 8 + i) * 4 + 3]) } }; let v = sum / 64
                        ex = max(ex, abs(Int(xb[o]) - v)); ey = max(ey, abs(Int(yb[o]) - v)); if abs(Int(xb[o]) - v) > 12 { nx += 1 }; if abs(Int(yb[o]) - v) > 12 { ny += 1 } } } }
                let o = Int(at.y) * row + Int(at.x) * 4 + 3; print("N=   \(name): \(moved) of 356400 pixels differ by more than 8; worst at \(at): old \(xb[o]) new \(yb[o]). Against the truth: old off by up to \(ex) (\(nx) pixels), new up to \(ey) (\(ny) pixels)")
                let d = drift(x, y); check("\(name): looks at least as right as before (\(ey) against \(ex), changed by \(d)), \(Int(t1)) ms became \(Int(t2)) ms", tex == 0 ? ey <= ex + 2 && ny <= nx : d <= 3)
            }
            print("N= one long stroke (ms)")
            for (name, t) in [("pen", Tool.pen(.pen)), ("pencil", .pen(.pencil)), ("brush", .pen(.brush)), ("highlighter", .pen(.highlighter)), ("airbrush", .pen(.airbrush)), ("fading", .pen(.fading)), ("eraser", .eraser(.precise)), ("soft eraser", .eraser(.soft))] {
                st.select(t)
                let r = line((0..<2000).map { let f = CGFloat($0); return CGPoint(x: 700 + cos(f * 0.05) * (150 + f * 0.15), y: 450 + sin(f * 0.063) * (120 + f * 0.1)) })
                print("N= \(name): first 300 \(mid(Array(r.move[1..<300]))) | last 300 \(mid(Array(r.move.suffix(300)))) | lift \(Int(r.up)) | over 16 ms: \(why.count)"); why.suffix(4).forEach { print("N=     \($0)") }; why = []; fflush(stdout)
                if CACurrentMediaTime() - t0 > 44 { break }
            }
            let o = a.overlays[0].panel; print("N= 200 sheet switches: \(Int(ms { for i in 0..<200 { o.ignoresMouseEvents = i % 2 == 0 } })) ms, 200 cursor changes \(Int(ms { for i in 0..<200 { i % 2 == 0 ? NSCursor.arrow.show() : Pointer.current().show() } })) ms")
        }
        done()
    }
}
#endif
