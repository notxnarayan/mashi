import AppKit
import ScreenCaptureKit
import SwiftUI

// What sits on top of the plain board: pages, looking around, pictures in and out, and PDF.

extension Conductor {
    private func ready() -> Overlay? {
        guard let o = boardSheet else { say("Open the paper board first"); return nil }
        return o.canvas.isDrawing ? nil : o
    }

    // MARK: Pages

    func syncPages() {
        guard let o = boardSheet ?? active, let s = pages[o.name] else { return }
        if state.page != s.at { state.page = s.at }
        if state.pageCount != s.boards.count { state.pageCount = s.boards.count }
        let order = s.boards.map(\.key)
        if state.order != order { state.order = order; if tray != nil { placeTray() } }
        let z = Double(o.canvas.page.moves ? o.canvas.sight.zoom : 1)
        if state.zoom != z { state.zoom = z }
    }
    private func turn(_ o: Overlay, to n: Int, forward: Bool) {
        pages[o.name]!.at = n
        o.turn(to: pages[o.name]!.board, forward: forward, shown: state.boardOn)
        if o.pane != nil { lastUsed = o; overlays.first { $0.id == o.id }?.turn(to: pages[o.name]!.board, forward: forward, shown: false) }
        syncPages(); syncHistory(); saveSoon()
    }
    func flip(_ by: Int) {
        guard let o = ready(), let s = pages[o.name], s.boards.indices.contains(s.at + by) else { return }
        dropped = nil
        turn(o, to: s.at + by, forward: by > 0)
    }
    func openPage(_ n: Int) {
        guard let o = ready(), let s = pages[o.name], s.boards.indices.contains(n), n != s.at else { return }
        dropped = nil
        turn(o, to: n, forward: n > s.at)
    }
    /// The page you are on stays the one you are on.
    func movePage(_ from: Int, to: Int) {
        guard let o = ready(), var s = pages[o.name], from != to, s.boards.indices.contains(from), s.boards.indices.contains(to) else { return }
        dropped = nil
        let here = s.board
        s.boards.insert(s.boards.remove(at: from), at: to)
        s.at = s.boards.firstIndex { $0 === here } ?? 0
        pages[o.name] = s
        syncPages(); syncHistory(); saveSoon()
    }
    func addPage() {
        if !state.boardOn { setBoard(true) }
        guard let o = ready(), let s = pages[o.name] else { return }
        guard s.boards.count < 200 else { say("200 pages is the most a board can hold"); return }
        dropped = nil
        pages[o.name]!.boards.insert(Sheets.blank(), at: s.at + 1)
        turn(o, to: s.at + 1, forward: true)
    }
    /// Undo brings a deleted page back until something else is done.
    func dropPage() {
        guard let o = ready(), let s = pages[o.name] else { return }
        if s.boards.count == 1 { o.canvas.clearAll(); return }
        let gone = s.board
        pages[o.name]!.boards.remove(at: s.at)
        turn(o, to: min(s.at, s.boards.count - 2), forward: s.at < s.boards.count - 1)
        dropped = gone.items.isEmpty ? nil : (o.name, s.at, gone)
        if dropped != nil { say("Page deleted. Undo brings it back.", for: 3) }
        syncHistory()
    }
    func restorePage() -> Bool {
        guard let d = dropped, state.boardOn, let o = boardSheet, o.name == d.display else { return false }
        dropped = nil
        let n = min(d.at, pages[d.display]!.boards.count)
        pages[d.display]!.boards.insert(d.page, at: n)
        turn(o, to: n, forward: false)
        return true
    }

    // MARK: Looking around

    func zoom(_ up: Bool) {
        guard let c = ready()?.canvas else { return }
        // Round steps, so 100% is always one of them.
        let steps: [CGFloat] = [0.1, 0.15, 0.25, 0.35, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6], z = c.sight.zoom
        guard let next = up ? steps.first(where: { $0 > z * 1.02 }) : steps.last(where: { $0 < z * 0.98 }) else { return }
        c.glide(to: c.sight.zoomed(to: next, at: CGPoint(x: c.bounds.midX, y: c.bounds.midY)))
    }
    /// Back to actual size, or from there out to everything on the page.
    func zoomFit() { guard let c = ready()?.canvas else { return }; c.glide(to: c.sight == c.home ? c.whole : c.home) }

    /// The page controls exist only while the board is open.
    func placePager() {
        guard state.drawing, state.boardFull, !picking, let o = active, let s = NSScreen.screens.first(where: { Overlay.id($0) == o.id }) else {
            if let p = pager { pager = nil; p.ignoresMouseEvents = true; p.glide(to: p.frame.offsetBy(dx: 0, dy: -8), alpha: 0, 0.14) { p.orderOut(nil) } }
            return
        }
        let isNew = pager == nil, p = pager ?? QuietPanel(frame: .zero, level: .strip)
        if isNew { p.contentView = FirstClickHost(rootView: Pager(small: false).padding(.horizontal, 6).frame(height: 34).fixedSize().sheet(17).environmentObject(state)); p.hasShadow = true; p.alphaValue = 0; pager = p }
        p.contentView?.layoutSubtreeIfNeeded()
        let size = p.contentView!.fittingSize, v = s.free
        let f = NSRect(x: (v.midX - size.width / 2).rounded(), y: v.minY + 12, width: size.width, height: size.height)
        guard isNew || p.frame != f else { return }
        p.setFrame(isNew ? f.offsetBy(dx: 0, dy: -10) : f, display: true)
        if isNew { p.orderFrontRegardless(); p.glide(to: f, alpha: 1, 0.2) }
    }

    // MARK: Pictures in and out

    private static let ink = NSPasteboard.PasteboardType("io.github.notxnarayan.mashi.ink")

    func copySelection() {
        guard let c = active?.canvas, !c.isDrawing else { return }
        let items = c.picked
        guard !items.isEmpty, let png = Conductor.picture(items, detail: max(2, c.inkScale)) else { say("Select something with the lasso first"); return }
        let b = Stage.clipboard
        b.clearContents()
        b.setData(png, forType: .png)
        if let d = Session.pack(items) { b.setData(d, forType: Conductor.ink) }
        say(items.count == 1 ? "Copied" : "Copied \(items.count) strokes")
    }
    /// Just the ink, on nothing.
    static func picture(_ items: [Item], detail: CGFloat) -> Data? {
        let r = items.reduce(CGRect.null) { $0.union($1.bounds) }.integral
        guard !r.isNull, r.width > 0, r.height > 0 else { return nil }
        let k = min(detail, sqrt(60_000_000 / (r.width * r.height)))
        let c = Texture.context(Int(r.width * k), Int(r.height * k), Texture.sRGB)
        c.scaleBy(x: k, y: k); c.translateBy(x: -r.minX, y: -r.minY)
        for i in items { i.draw(c, in: r) }
        guard let i = c.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: i); rep.size = r.size
        return rep.representation(using: .png, properties: [:])
    }
    /// Mashi's own ink stays ink. Anything else that is a picture comes in as one.
    func pasteIn() {
        guard let o = active, !o.canvas.isDrawing else { return }
        let b = Stage.clipboard, c = o.canvas
        let here = CGPoint(x: Stage.pointer.x - o.origin.x, y: Stage.pointer.y - o.origin.y)
        let at = c.onPage(c.bounds.insetBy(dx: 60, dy: 60).contains(here) ? here : CGPoint(x: c.bounds.midX, y: c.bounds.midY))
        if let d = b.data(forType: Conductor.ink), let items = Session.unpack(d), !items.isEmpty {
            let r = items.reduce(CGRect.null) { $0.union($1.bounds) }
            let m = CGAffineTransform(translationX: (at.x - r.midX).rounded(), y: (at.y - r.midY).rounded())
            bring(items.map { $0.moved(m, fresh: true) }, to: c)
        } else if let n = NSImage(pasteboard: b), let i = n.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let size = n.size.width > 0 ? n.size : CGSize(width: i.width / 2, height: i.height / 2)
            let k = min(1, c.bounds.width * 0.7 / size.width, c.bounds.height * 0.7 / size.height) / c.sight.zoom
            let w = size.width * k, h = size.height * k
            bring([Item(.photo(Photo(i), CGRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h), .identity))], to: c)
        } else { say("Nothing on the clipboard to paste") }
    }
    /// New things arrive selected, ready to be placed. When you let go of them your own tool is back.
    func bring(_ items: [Item], to c: CanvasView) {
        dropped = nil
        if state.tool != .lasso { borrow(.tool(.lasso)); borrowed?.waiting = true; state.select(.lasso) }
        c.add(items)
    }

    /// Drag over any part of the screen and it lands on the board.
    func shoot() {
        guard !picking, !sheets.contains(where: { $0.canvas.isDrawing }) else { return }
        guard !Stage.real || CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            say("Allow Mashi under Screen Recording in System Settings, then reopen it", for: 5); return
        }
        let p = Stage.pointer
        guard let s = NSScreen.screens.first(where: { $0.area.contains(p) }) ?? NSScreen.main, let o = overlays.first(where: { $0.id == Overlay.id(s) }) else { return }
        state.flyout = nil
        sheets.forEach { $0.canvas.deselect() }
        picking = true
        // Mashi steps aside, board and all, so you can see what you are picking.
        let mine = sheets.map(\.panel) + [strip!] + [rulerPanel].compactMap { $0 }
        mine.forEach { $0.glide(to: $0.frame, alpha: 0, 0.12) }
        placePager(); placeTray()
        region = RegionPicker(on: s) { [weak self] r in
            guard let self else { return }
            region = nil
            HotKeys.shared.dropExtra()
            func back() {
                self.picking = false
                if self.state.drawing { mine.forEach { $0.glide(to: $0.frame, alpha: 1, 0.16) } }
                self.placePager(); self.placeTray(); self.refreshKeys(); self.routePointer()
            }
            guard let r else { back(); return }
            Task { @MainActor in
                do {
                    let i = try await Conductor.capture(o.id, s, r)
                    back()
                    self.land(i, r, on: o)
                } catch { back(); self.say("Couldn't capture the screen: \(error.localizedDescription)", for: 5) }
            }
        }
        HotKeys.shared.add(.letGo, KeyCombo(53))
    }
    /// `r` is where it was on the screen, so it lands in the same place.
    func land(_ i: CGImage, _ r: CGRect, on o: Overlay) {
        if !state.boardOn { lastUsed = o; setBoard(true) }
        guard let b = boardSheet else { return }
        lastUsed = b
        if b.pane != nil {      // in the small window it comes in the middle, all of it
            let c = b.canvas, k = min(1, c.bounds.width * 0.8 / r.width, c.bounds.height * 0.8 / r.height) / c.sight.zoom, m = c.onPage(CGPoint(x: c.bounds.midX, y: c.bounds.midY))
            bring([Item(.photo(Photo(i), CGRect(x: m.x - r.width * k / 2, y: m.y - r.height * k / 2, width: r.width * k, height: r.height * k), .identity))], to: c)
            return
        }
        let c = b.canvas, a = c.onPage(r.origin), z = c.sight.zoom
        bring([Item(.photo(Photo(i), CGRect(x: a.x, y: a.y, width: r.width / z, height: r.height / z), .identity))], to: c)
    }
    static func capture(_ id: CGDirectDisplayID, _ s: NSScreen, _ r: CGRect?) async throws -> CGImage {
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let d = c.displays.first(where: { $0.displayID == id }) else { throw CocoaError(.featureUnsupported) }
        let f = SCContentFilter(display: d, excludingApplications: c.applications.filter { $0.processID == getpid() }, exceptingWindows: [])
        let cfg = SCStreamConfiguration(), k = s.backingScaleFactor, size = r?.size ?? s.frame.size
        if let r { cfg.sourceRect = CGRect(x: r.minX, y: s.frame.height - r.maxY, width: r.width, height: r.height) }
        cfg.width = Int(size.width * k); cfg.height = Int(size.height * k)
        cfg.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: f, configuration: cfg)
    }

    // MARK: PDF

    func savePDF() {
        state.flyout = nil
        guard let o = boardSheet ?? active, let all = pages[o.name]?.boards else { return }
        let sheets = all.map(\.items).filter { !$0.isEmpty }, size = o.pageSize, tone = state.s.boardTone, pattern = state.s.boardPattern
        guard !sheets.isEmpty else { say("Nothing on the board to save yet"); return }
        let to = Conductor.file("Board", "pdf")
        DispatchQueue.global(qos: .userInitiated).async {
            let d = Conductor.pdf(sheets, size, tone, pattern)
            var said = "Saved \(sheets.count) \(sheets.count == 1 ? "page" : "pages") to Desktop"
            do { try d.write(to: to, options: .atomic) } catch { said = "Couldn't save: \(error.localizedDescription)" }
            DispatchQueue.main.async { self.say(said, for: 3) }
        }
    }
    /// Plain ink stays as sharp outlines. Grain, sprays and rubbed-out strokes go in as detailed pictures.
    static func pdf(_ sheets: [[Item]], _ size: CGSize, _ tone: BoardTone, _ pattern: BoardPattern) -> Data {
        let out = NSMutableData()
        guard let use = CGDataConsumer(data: out), let c = CGContext(consumer: use, mediaBox: nil, nil) else { return Data() }
        for items in sheets {
            let ink = items.reduce(CGRect.null) { $0.union($1.bounds) }, home = CGRect(origin: .zero, size: size)
            let r = (home.contains(ink) ? home : home.union(ink.insetBy(dx: -30, dy: -30))).integral
            var box = CGRect(origin: .zero, size: r.size)
            c.beginPage(mediaBox: &box)
            c.setFillColor(Texture.ground(tone).cg()); c.fill(box)
            Texture.mark(c, r.size, tone, pattern, Sight(x: -r.minX, y: -r.minY), home: size.height)
            c.translateBy(x: -r.minX, y: -r.minY)
            for i in items {
                if i.isPlain { i.draw(c, in: r); continue }
                let b = i.bounds.integral, k = min(3, sqrt(24_000_000 / max(1, b.width * b.height)))
                let p = Texture.context(max(1, Int(b.width * k)), max(1, Int(b.height * k)), Texture.sRGB)
                p.scaleBy(x: k, y: k); p.translateBy(x: -b.minX, y: -b.minY)
                i.draw(p, in: b)
                if let m = p.makeImage() { c.draw(m, in: b) }
            }
            c.endPage()
        }
        c.closePDF()
        return out as Data
    }
    static func file(_ name: String, _ ext: String) -> URL {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        #if SELFTEST
        let folder = SelfTest.out
        #else
        let folder = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        #endif
        return folder.appendingPathComponent("\(name) \(f.string(from: Date())).\(ext)")
    }
}

extension Item {
    /// Can be written to a PDF as an outline, which knows nothing of rubbing out or layering.
    var isPlain: Bool {
        guard cuts.isEmpty else { return false }
        switch kind {
        case .ink(let st, let s):
            if case .spray = st.nib { return false }
            return !st.erases && st.texture <= 0.01 && !s.contains { $0.a < 0.985 }
        case .shape(_, let st, _, _, _): return st.opacity >= 0.99 && st.fill != .tint
        case .photo, .text: return true
        case .cut: return false
        }
    }
}

// MARK: Choosing part of the screen

final class RegionPicker {
    let panel: QuietPanel, view: RegionView
    private var done = false
    private let finish: (CGRect?) -> Void
    init(on s: NSScreen, finish: @escaping (CGRect?) -> Void) {
        self.finish = finish
        panel = QuietPanel(frame: s.area, level: NSWindow.Level(rawValue: NSWindow.Level.flyout.rawValue + 1))
        view = RegionView(frame: NSRect(origin: .zero, size: s.frame.size))
        panel.contentView = view
        panel.setFrame(s.area, display: false)
        panel.ignoresMouseEvents = false
        panel.alphaValue = 0
        view.picked = { [weak self] in self?.close($0) }
        panel.orderFrontRegardless()
        panel.glide(to: s.area, alpha: 1, 0.14)
    }
    func close(_ r: CGRect?) {
        guard !done else { return }
        done = true
        panel.ignoresMouseEvents = true
        panel.orderOut(nil)
        finish(r)
    }
}
final class RegionView: NSView {
    var picked: (CGRect?) -> Void = { _ in }
    private var from: CGPoint?, to = CGPoint.zero
    private var frameNow: CGRect? { from.map { CGRect(x: min($0.x, to.x), y: min($0.y, to.y), width: abs($0.x - to.x), height: abs($0.y - to.y)).integral.intersection(bounds) } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }
    override func cursorUpdate(with e: NSEvent) { NSCursor.crosshair.show() }
    override func mouseMoved(with e: NSEvent) { NSCursor.crosshair.show() }
    override func mouseDown(with e: NSEvent) { from = convert(e.locationInWindow, from: nil); to = from!; needsDisplay = true }
    override func mouseDragged(with e: NSEvent) { to = convert(e.locationInWindow, from: nil); needsDisplay = true }
    override func mouseUp(with e: NSEvent) { to = convert(e.locationInWindow, from: nil); let r = frameNow; picked((r?.width ?? 0) > 8 && (r?.height ?? 0) > 8 ? r : nil) }
    override func rightMouseDown(with e: NSEvent) { picked(nil) }
    override func draw(_ d: NSRect) {
        NSColor(white: 0, alpha: 0.38).setFill(); bounds.fill()
        guard let r = frameNow, r.width > 0, r.height > 0 else {
            let t = NSAttributedString(string: "Drag over what you want on the board.  Esc cancels.", attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.92)])
            let s = t.size(); t.draw(at: CGPoint(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2))
            return
        }
        r.fill(using: .clear)
        NSColor(white: 1, alpha: 0.9).setStroke()
        let p = NSBezierPath(rect: r.insetBy(dx: -0.5, dy: -0.5)); p.lineWidth = 1; p.stroke()
    }
}

// MARK: Page controls

struct Pager: View {
    let small: Bool
    @EnvironmentObject var state: AppState
    var body: some View {
        HStack(spacing: 0) {
            key(.pageBack).disabled(state.page == 0)
            Button { Conductor.shared.perform(.overview) } label: {
                Text("\(state.page + 1) / \(state.pageCount)").font(.mashi(11.5)).monospacedDigit().foregroundStyle(Tone.text).frame(minWidth: 44).frame(height: 28).fixedSize()
            }.buttonStyle(PressStyle(on: state.tray, radius: 14)).named("All pages" + tip(.overview))
                .accessibilityLabel("Page \(state.page + 1) of \(state.pageCount). Shows all pages.")
            key(.pageNext).disabled(state.page + 1 >= state.pageCount)
            key(.pageNew, "plus")
            line
            key(.zoomOut, "minus")
            Button { Conductor.shared.perform(.zoomFit) } label: {
                Text("\(Int((state.zoom * 100).rounded()))%").font(.mashi(11.5)).monospacedDigit().foregroundStyle(Tone.text).frame(width: 44, height: 28)
            }.buttonStyle(PressStyle(radius: 14)).named("Actual size" + tip(.zoomFit))
            key(.zoomIn, "plus")
            line
            Button { Conductor.shared.perform(.boardSize) } label: { face(small ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left") }
                .buttonStyle(PressStyle(radius: 14)).named((small ? "Full screen" : "Small window") + tip(.boardSize)).accessibilityLabel(small ? "Full screen" : "Small window")
            Button { Conductor.shared.setBoard(false) } label: { face("xmark") }
                .buttonStyle(PressStyle(radius: 14)).named("Close board" + tip(.board)).accessibilityLabel("Close board")
        }
    }
    private var line: some View { Rectangle().fill(Tone.line).frame(width: 1, height: 16).padding(.horizontal, 5) }
    private func face(_ s: String) -> some View { Image(systemName: s).font(.system(size: 11, weight: .medium)).foregroundStyle(Tone.text).frame(width: 28, height: 28) }
    private func tip(_ a: Action) -> String { state.s.keys[a.id].map { "  (\($0.label))" } ?? "" }
    private func key(_ a: Action, _ icon: String? = nil) -> some View {
        Button { Conductor.shared.perform(a) } label: { Image(systemName: icon ?? a.symbol).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Tone.text).frame(width: 28, height: 28) }
            .buttonStyle(PressStyle(radius: 14)).named(a.title + tip(a)).accessibilityLabel(a.title)
    }
}
