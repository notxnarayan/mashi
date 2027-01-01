import AppKit
import Combine
import ScreenCaptureKit
import SwiftUI

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        let d = Conductor.shared
        app.delegate = d
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class Conductor: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let shared = Conductor()
    let state = AppState.shared
    private(set) var overlays: [Overlay] = []
    var pages: [String: Sheets] = [:]      // by display, kept even while one is unplugged
    private var saving: DispatchWorkItem?
    private(set) var ring: RingHost?
    private(set) var strip: QuietPanel!
    private(set) var flyouts: [Flyout: QuietPanel] = [:]
    private(set) var settingsWindow: NSWindow?
    private var toast: QuietPanel?
    private(set) var bar: QuietPanel?
    private var barPose: Pose?
    private var status: NSStatusItem!
    private var bag = Set<AnyCancellable>()
    private var monitors: [Any] = []
    let turns = Turns()
    private var looking: DispatchWorkItem?
    private(set) var shield: QuietPanel?, shieldOff = false
    private var penNear: Bool { turns.pen }
    weak var lastUsed: Overlay?
    var pane: Overlay?                             // the board, while it is a small window
    var guest: Guest?                              // Spotlight, Siri or the like, while it is open
    private let guests = GuestWatch()
    private var since = 0.0                        // when drawing was turned on
    // On top of the plain board
    var pager: QuietPanel?
    var dropped: (display: String, at: Int, page: Page)?
    var region: RegionPicker?
    var tray: QuietPanel?, thumbing: DispatchWorkItem?
    let thumbs = Thumbs(), ruler = Ruler()
    var rulerPanel: QuietPanel?, rulerBack = false
    var help: QuietPanel?, noteBar: QuietPanel?, tip: String?, tipEnds: DispatchWorkItem?      // see Start.swift
    var front: String?, undressed = false          // the app in front, for drawings of its own
    var picking = false
    /// A tool in hand only for now, and what to go back to.
    struct Borrowed { var hand: AppState.Hand, action: Action, at = Date(), used = false, waiting = false }
    var borrowed: Borrowed?
    private var handHeld = false, keysStale = false, copyAway = false
    private var home: NSScreen?

    var active: Overlay? { lastUsed ?? overlays.first { $0.id == home.map(Overlay.id) } ?? overlays.first }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSEvent.isMouseCoalescingEnabled = false       // every point the tablet reports
        if Stage.real { Pointer.allowInBackground(); Letters.check() }
        let last = Session.load()
        pages = last.pages
        buildOverlays()
        if Stage.real { watchApps(); guests.changed = { [weak self] in self?.guestChanged($0) } }
        if state.s.perApp { dress() }
        buildStrip()
        if Stage.real { buildStatus(); watchPointer() }
        state.recolour = { [weak self] c in self?.active?.canvas.recolourSelection(c) }
        state.$selected.map { $0 > 0 }.removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.refreshKeys() } }.store(in: &bag)
        state.$s.map(\.tool).removeDuplicates().dropFirst().sink { [weak self] t in
            if t != .lasso { DispatchQueue.main.async { if self?.state.tool != .lasso { self?.sheets.forEach { $0.canvas.deselect() } } } }
        }.store(in: &bag)
        Publishers.CombineLatest(state.$barPalette, state.$refining).dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.placeBar() } }.store(in: &bag)
        HotKeys.shared.fire = { [weak self] in self?.pressed($0) }
        HotKeys.shared.release = { [weak self] in self?.released($0) }
        Stylus.shared.changed = { [weak self] k in self?.state.use(tablet: "\(k.vendor):\(k.model)", name: k.name) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screensChanged()
        }
        state.$s.map(\.keys).removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.refreshKeys() } }.store(in: &bag)
        state.$recording.removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.refreshKeys() } }.store(in: &bag)
        state.$flyout.removeDuplicates().sink { [weak self] f in DispatchQueue.main.async { self?.showFlyout(f); self?.placeNote() } }.store(in: &bag)
        state.$s.map { "\($0.boardTone)\($0.boardPattern)" }.removeDuplicates().dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { guard let s = self, s.state.boardOn else { return }; (s.pane.map { [$0] } ?? s.overlays).forEach { $0.showBoard(true, s.state.s, animated: false) }; s.refreshThumbs() }
        }.store(in: &bag)
        state.$s.map(\.perApp).removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.dress() } }.store(in: &bag)
        // Favourite pens bring shortcuts of their own
        state.$s.map { $0.saved.map(\.id) }.removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.refreshKeys() } }.store(in: &bag)
        state.$s.map { "\($0.position)\($0.largeStrip)\($0.simple)\($0.setup)" }.combineLatest(state.$moreOpen) { "\($0)\($1)" }.removeDuplicates().dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.layoutStrip(); self?.refreshKeys() }
        }.store(in: &bag)
        state.$pointing.removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.refreshKeys(); self?.routePointer(); self?.placeNote() } }.store(in: &bag)
        state.$s.map(\.onNote).removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.placeNote() } }.store(in: &bag)
        state.$s.map(\.mouseDraws).removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.routePointer() } }.store(in: &bag)
        if last.boardOn { setBoard(true) }
        refreshKeys()
        syncHistory()
        #if SELFTEST
        SelfTest.run(self)
        #else
        setDrawing(true)
        if !state.s.welcomed { welcome(choose: !state.s.launchedBefore) }
        state.s.launchedBefore = true
        #endif
    }
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { setDrawing(true); return false }
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply { Quitting.allowedNow() ? .terminateNow : .terminateCancel }
    func applicationWillTerminate(_ n: Notification) {
        sheets.forEach { $0.canvas.cancel() }
        state.saveNow(); saveSession(wait: true)
    }

    // MARK: Keeping the drawing

    private func saveSession(wait: Bool = false) {
        saving?.cancel(); saving = nil
        Session.save(pages, boardOn: state.boardOn, light: state.s.lightSave, wait: wait)
    }
    func saveSoon() {
        saving?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveSession() }
        saving = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }
    func quit() {
        sheets.forEach { $0.canvas.cancel() }
        saveSession(wait: true)
        settingsWindow?.close()
        setDrawing(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { NSApp.terminate(nil) }
    }

    // MARK: Windows

    private func buildOverlays() {
        overlays.forEach { $0.panel.orderOut(nil) }
        overlays = NSScreen.screens.map { s in
            let p = pages[Overlay.name(s)] ?? Sheets()
            pages[Overlay.name(s)] = p
            let o = Overlay(screen: s, glass: p.glass, board: p.board)
            wire(o)
            return o
        }
    }
    func wire(_ o: Overlay) {
            o.canvas.mouseMayDraw = { [weak self] in self.map { $0.state.s.mouseDraws && !$0.state.pointing } ?? false }
            o.canvas.isStray = { [weak self] in self?.turns.stray ?? false }
            o.canvas.onSelection = { [weak self, weak o] in self?.selectionChanged(o, $0) }
            o.canvas.onBegin = { [weak self, weak o] in
                self?.showInk(true, at: true)
                if let s = self, s.lastUsed !== o { s.sheets.filter { $0 !== o }.forEach { $0.canvas.deselect() } }
                self?.dropped = nil; self?.borrowed?.used = true
                if self?.state.tray == true { self?.state.tray = false; self?.placeTray() }
                let moved = self?.lastUsed !== o; if moved { DispatchQueue.main.async { self?.syncPages(); self?.placePager() } }
                self?.lastUsed = o; if self?.state.flyout != nil { self?.state.flyout = nil }; self?.syncHistory() }
            o.canvas.onChange = { [weak self] in self?.syncHistory(); self?.saveSoon(); self?.thumbsSoon() }
            o.canvas.onTyping = { [weak self] on in self?.state.typing = on; self?.refreshKeys() }
            o.canvas.onRuler = { [weak self] in self?.placeRuler() }
            o.canvas.onEnd = { [weak self] in self?.routePointer(); self?.settleBorrowed(); self?.syncTablet(); if self?.undressed == true { self?.dress() } }
            o.canvas.onSight = { [weak self, weak o] in
                guard let s = self, let o else { return }
                o.lay(s.state.s, o.canvas.sight); s.syncPages()
            }
            o.canvas.onUndo = { [weak self] in self?.perform(.undo) }
            o.canvas.onMenu = { [weak self] phase, p in self?.penMenu(phase, p) }
    }
    private func screensChanged() {
        lastUsed = nil
        hideRuler(); closePane()
        buildOverlays()
        if state.s.perApp { dress() }
        if state.boardFull { overlays.forEach { $0.showBoard(true, state.s, animated: false) } }
        home = NSScreen.main
        if state.drawing { overlays.forEach { $0.panel.alphaValue = 1; $0.panel.orderFrontRegardless() } }
        if state.boardOn, !state.boardFull, let o = active { openPane(from: o) }
        state.flyout = nil
        layoutStrip(); routePointer(); syncHistory(); syncPages(); placePager(); placeTray()
    }
    func syncHistory() {
        guard let p = active?.canvas.page else { return }
        let undo = p.canUndo || dropped != nil && state.boardOn
        if state.canUndo != undo { state.canUndo = undo }
        if state.canRedo != p.canRedo { state.canRedo = p.canRedo }
        if state.hasInk == p.items.isEmpty { state.hasInk = !p.items.isEmpty }
    }

    private func buildStrip() {
        strip = QuietPanel(frame: .zero, level: .strip)
        strip.hasShadow = true
        strip.contentView = FirstClickHost(rootView: StripView().environmentObject(state))
        strip.alphaValue = 0
        layoutStrip()
    }
    func stripFrame(hidden: Bool = false) -> NSRect {
        let v = (home ?? NSScreen.main ?? NSScreen.screens[0]).free
        let m = StripMetrics(large: state.s.largeStrip)
        let y: CGFloat = switch state.s.position {
        case .top: v.maxY - m.height - 12
        case .middle: v.midY - m.height / 2
        case .bottom: v.minY + 12
        }
        return NSRect(x: v.minX + (hidden ? -m.width - 4 : 8), y: y.rounded(), width: m.width, height: m.height)
    }
    private func layoutStrip() {
        strip.setFrame(stripFrame(hidden: !state.drawing), display: true)
        strip.invalidateShadow(); placeNote()
        if let f = state.flyout, let p = flyouts[f] { p.setFrame(flyoutFrame(f, p.frame.size), display: true) }
    }

    private func flyoutFrame(_ f: Flyout, _ size: NSSize) -> NSRect {
        let s = stripFrame(), v = (home ?? NSScreen.screens[0]).free
        let top = s.maxY - StripMetrics(large: state.s.largeStrip).top(of: f) + 6
        return NSRect(x: s.maxX + 8, y: max(v.minY + 8, min(v.maxY - 8, top) - size.height).rounded(), width: size.width, height: size.height)
    }
    private func showFlyout(_ want: Flyout?) {
        for (k, p) in flyouts where k != want {
            flyouts[k] = nil
            p.ignoresMouseEvents = true
            p.glide(to: p.frame.offsetBy(dx: -8, dy: 0), alpha: 0, 0.13) { p.orderOut(nil) }
        }
        guard let f = want, flyouts[f] == nil, state.drawing else { return }
        let host = FirstClickHost(rootView: FlyoutView(kind: f).environmentObject(state))
        let end = flyoutFrame(f, host.fittingSize)
        let p = QuietPanel(frame: end.offsetBy(dx: -12, dy: 0), level: .flyout)
        p.contentView = host
        p.setFrame(end.offsetBy(dx: -12, dy: 0), display: true)
        p.alphaValue = 0; p.hasShadow = true
        flyouts[f] = p
        p.orderFrontRegardless()
        p.glide(to: end, alpha: 1, 0.2)
    }

    // MARK: On and off

    func setDrawing(_ on: Bool) {
        guard on != state.drawing else { return }
        region?.close(nil); letGoOfKeys()
        state.drawing = on
        if state.pointing { state.pointing = false }
        Names.shared.hide()
        if on {
            showInk(true, at: true)
            since = ProcessInfo.processInfo.systemUptime
            if Stage.real { guests.start() }
            let m = Stage.pointer
            home = NSScreen.screens.first { $0.area.contains(m) } ?? NSScreen.main
            if strip.alphaValue < 0.05 { strip.setFrame(stripFrame(hidden: true), display: true) }
            sheets.forEach { $0.panel.orderFrontRegardless(); $0.panel.glide(to: $0.panel.frame, alpha: 1, 0.18) }
            strip.orderFrontRegardless()
            strip.glide(to: stripFrame(), alpha: 1, 0.28)
            if rulerBack { rulerBack = false; toggleRuler() }
        } else {
            Wave.shared.move(nil); guests.stop(); if guest != nil { guestChanged(nil) }
            state.flyout = nil; state.tray = false; rulerBack = state.rulerOn; hideRuler()
            ring?.close(choosing: false)
            sheets.forEach { o in
                o.canvas.cancel(); o.canvas.deselect()
                o.panel.glide(to: o.panel.frame, alpha: 0, 0.16) { o.panel.orderOut(nil) }
            }
            strip.glide(to: stripFrame(hidden: true), alpha: 0, 0.2) { [strip] in strip?.orderOut(nil) }
        }
        state.keysPaused = false
        settingsWindow?.level = on ? .strip : .normal
        refreshKeys(); routePointer(); syncHistory(); refreshStatus(); syncPages(); placePager(); placeTray()
        placeNote(); Tour.shared.turned(on)
    }

    func perform(_ a: Action) {
        let busy = sheets.contains { $0.canvas.isDrawing }
        if let r = region { r.close(nil); if a == .letGo || a == .shot { return } }
        if let r = ring {
            r.close(choosing: false, keep: a != .letGo)
            if a == .letGo || a == .ring(r.menu.id) || r.isDial && (a == .dial || a == .eraserDial) { return }      // the same key again closes it
        }
        switch a {
        case .undo, .redo, .clear, .paste, .duplicate, .discard, .save, .pdf, .shot, .board, .boardSize, .overview, .pageBack, .pageNext, .pageNew, .pageDrop: showInk(true)
        default: break      // picking a tool changes nothing you would need to see
        }
        switch a {
        case .ink: if !busy { showInk(state.inkHidden, say: true) }
        case .toggle: setDrawing(!state.drawing)
        case .point: setPointing(!state.pointing)
        case .more: setMore(!state.moreOpen)
        case .tool(let t): if !busy { state.select(t) }
        case .colour(let i): if !busy, state.s.palette.indices.contains(i) { state.setColour(state.s.palette[i]) }
        case .sizeUp, .sizeDown:
            if state.selected > 0 { active?.canvas.thickenSelection(a == .sizeUp) } else { state.nudgeSize(a == .sizeUp) }
        case .eraserUp, .eraserDown: state.nudgeEraser(a == .eraserUp); say("Eraser size \(Int(state.s.eraser.size))")
        case .discard: active?.canvas.deleteSelection()
        case .duplicate: active?.canvas.duplicateSelection()
        case .quit: quit()
        case .ring(let i): if !busy { openRing(i) }
        case .letGo: active?.canvas.deselect()
        case .undo: if !restorePage() { active?.canvas.undo() }
        case .dial, .eraserDial: if !busy { openDial(eraser: a == .eraserDial) }
        case .saved(let i): if !busy { state.usePen(i) }
        case .pageBack: flip(-1)
        case .pageNext: flip(1)
        case .pageNew: if !busy { addPage() }
        case .pageDrop: dropPage()
        case .hand: if let b = boardSheet { b.canvas.hand = .once } else { say("Open the paper board first") }
        case .zoomIn, .zoomOut: zoom(a == .zoomIn)
        case .zoomFit: zoomFit()
        case .pdf: savePDF()
        case .shot: shoot()
        case .ruler: if !busy { toggleRuler() }
        case .boardSize: if state.boardOn { resizeBoard() } else { setBoard(true, full: true) }
        case .overview: if state.boardOn { toggleTray() } else { say("Open the paper board first") }
        case .copy: copySelection()
        case .paste: pasteIn()
        case .redo: active?.canvas.redo()
        case .clear: active?.canvas.clearAll()
        case .board: setBoard(!state.boardOn)
        case .save: save(withScreen: false)
        case .settings: openSettings()
        }
        if active?.panel.ignoresMouseEvents == false { Pointer.current().show() }
    }
    /// Puts your drawings out of sight and back. Nothing is changed, and drawing brings them back by itself.
    func showInk(_ on: Bool, say aloud: Bool = false, at once: Bool = false) {
        guard on == state.inkHidden else { return }
        if !on { sheets.forEach { $0.canvas.finishNote(); $0.canvas.deselect() } }
        state.inkHidden = !on
        for o in sheets {
            if once || !o.panel.isVisible { o.canvas.alphaValue = on ? 1 : 0; continue }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.16; o.canvas.animator().alphaValue = on ? 1 : 0 }
        }
        guard aloud, !on else { toast?.orderOut(nil); return }
        say("Drawings hidden. " + (state.s.keys[Action.ink.id].map { "\($0.label) or the pen brings" } ?? "The pen brings") + " them back", for: 2.4)
    }
    /// The board opens as a small window. `full` covers the screen with it.
    func setBoard(_ on: Bool, full: Bool = false) {
        if on, full, state.pointing { state.pointing = false }
        guard !sheets.contains(where: { $0.canvas.isDrawing }) else { return }
        Names.shared.hide()
        dropped = nil; sheets.forEach { $0.canvas.hand = .away }
        if !on || full { closePane() }
        state.boardOn = on; state.boardFull = on && full
        overlays.forEach { $0.showBoard(on && full, state.s) }
        if on, !full, let o = active { openPane(from: o) }
        routePointer(); syncHistory(); saveSoon(); refreshKeys(); syncPages(); placePager(); placeTray()
    }

    // MARK: Keys held down

    private func pressed(_ a: Action) {
        if a == .hand {
            guard let c = boardSheet?.canvas else { return }
            handHeld = true; c.hand = .held
            return
        }
        guard state.s.holdKeys, ring == nil, region == nil, !sheets.contains(where: { $0.canvas.isDrawing }) else { perform(a); return }
        switch a {
        case .tool(let t) where t != state.tool: borrow(a)
        case .saved: borrow(a)
        default: break
        }
        perform(a)
    }
    private func released(_ a: Action) {
        if case .ring(let i) = a, ring?.menu.id == i { ring?.keyReleased() }
        if a == .dial || a == .eraserDial, ring?.isDial == true { ring?.keyReleased() }
        if a == .hand, handHeld {
            handHeld = false; sheets.forEach { $0.canvas.hand = .away }
        } else if let b = borrowed, b.action == a, !b.waiting {
            // A quick tap is a choice. Holding, or drawing while held, was only a loan.
            if b.used || Date().timeIntervalSince(b.at) > 0.28 { borrowed!.waiting = true; settleBorrowed() } else { borrowed = nil }
        } else { return }
        if keysStale { refreshKeys() }
    }
    /// For tests, which take no real keys.
    func key(_ a: Action, down: Bool) { down ? pressed(a) : released(a) }

    func borrow(_ a: Action) {
        // Borrowing again before the first is back: still return to the very first.
        borrowed = Borrowed(hand: borrowed?.hand ?? state.hand, action: a)
    }
    /// Gives your own tool back once nothing is being drawn or held with the borrowed one.
    func settleBorrowed() {
        guard let b = borrowed, b.waiting, !sheets.contains(where: { $0.canvas.isDrawing }) else { return }
        if case .tool(let t) = b.action, state.tool != t { borrowed = nil; return }       // you have picked something else since
        if case .tool(.lasso) = b.action, state.selected > 0 { return }
        borrowed = nil
        var h = b.hand
        if case .tool = b.action { h.pens = state.s.pens }
        state.hand = h
    }
    func letGoOfKeys() {
        if borrowed != nil { borrowed!.waiting = true; sheets.forEach { $0.canvas.cancel(); $0.canvas.deselect() }; state.selected = 0; settleBorrowed(); borrowed = nil }
        handHeld = false; keysStale = false
        sheets.forEach { $0.canvas.hand = .away }
    }

    // MARK: Circle menus

    private func openRing(_ id: String, at spot: CGPoint? = nil) {
        guard state.drawing, let m = state.s.rings.first(where: { $0.id == id }), !m.actions.isEmpty else { return }
        let p = spot ?? Stage.pointer
        guard let s = NSScreen.screens.first(where: { $0.area.contains(p) }) ?? NSScreen.main else { return }
        state.flyout = nil
        ring = RingHost(m, at: p, on: s, state: state) { [weak self] pick in
            self?.ring = nil
            HotKeys.shared.dropExtra()
            if let pick { self?.perform(pick) }
        }
        if state.selected == 0 { HotKeys.shared.add(.letGo, KeyCombo(53)) }
    }
    /// The size dial on its own, without a menu round it.
    private func openDial(eraser: Bool) {
        openRing(RingMenu(id: "dial", name: "Size", items: [], ownRadius: 105), dial: eraser)
    }
    private func openRing(_ m: RingMenu, dial eraser: Bool) {
        guard state.drawing else { return }
        let p = Stage.pointer
        guard let s = NSScreen.screens.first(where: { $0.area.contains(p) }) ?? NSScreen.main else { return }
        state.flyout = nil
        ring = RingHost(m, at: p, on: s, state: state, dial: eraser ? .eraserDial : .dial) { [weak self] _ in
            self?.ring = nil
            HotKeys.shared.dropExtra()
        }
        if state.selected == 0 { HotKeys.shared.add(.letGo, KeyCombo(53)) }
    }
    /// The button on the pen: hold it, lean towards a slot, let go. A short press leaves the menu open.
    private func penMenu(_ phase: NSEvent.Phase, _ p: CGPoint) {
        switch phase {
        case .began: if ring == nil, let m = state.s.rings.first { openRing(m.id, at: p) }
        case .changed: ring?.steer(p)
        default: ring?.steer(p); ring?.keyReleased()
        }
    }

    /// While Settings is in front the keyboard belongs to it, so names can be typed.
    func windowDidBecomeKey(_ n: Notification) { letGoOfKeys(); refreshKeys() }

    func refreshKeys() {
        // Taking keys again while one is down would lose the moment it is let go.
        if handHeld || borrowed.map({ !$0.waiting }) == true { keysStale = true; return }
        keysStale = false
        if state.recording != nil { HotKeys.shared.register([], keys: [:]); return }
        // While a note is being typed every letter belongs to it.
        // And with Spotlight or Siri open, to them.
        // The pointer is for working in your apps, so their letters are theirs.
        if state.pointing { HotKeys.shared.register([.toggle, .point], keys: state.s.keys); return }
        if state.typing || guest != nil { HotKeys.shared.register([.toggle], keys: state.s.keys); return }
        HotKeys.shared.register(state.drawing && !state.keysPaused && settingsWindow?.isKeyWindow != true ? state.allActions.filter { state.live($0) && (state.selected > 0 || !$0.needsSelection) && (state.boardOn || !$0.needsBoard) && !($0 == .copy && copyAway) } : [.toggle], keys: state.s.keys)
        refreshStatus()
    }

    // MARK: Selection bar

    private func selectionChanged(_ o: Overlay?, _ p: Pose?) {
        let c = o?.canvas, busy = c?.isDrawing ?? false
        if !busy {                                  // while dragging, only the bar steps aside
            let items = c?.picked ?? []
            state.selected = items.count
            state.selectedColour = items.last?.color
            if items.isEmpty { state.refining = false; state.barPalette = false }
        }
        barPose = p
        placeBar()
        if state.selected == 0, !busy { DispatchQueue.main.async { self.settleBorrowed() } }
    }
    func placeBar() {
        guard let p = barPose, state.selected > 0, let o = active, state.drawing else {
            if let b = bar { bar = nil; b.ignoresMouseEvents = true; b.glide(to: b.frame, alpha: 0, 0.1) { b.orderOut(nil) } }
            return
        }
        let isNew = bar == nil
        let b = bar ?? QuietPanel(frame: .zero, level: .flyout)
        if isNew { b.contentView = FirstClickHost(rootView: SelectionBar().environmentObject(state)); b.hasShadow = true; b.alphaValue = 0; bar = b }
        b.contentView?.layoutSubtreeIfNeeded()
        let size = b.contentView!.fittingSize, from = o.origin, all = NSScreen.screens.first { Overlay.id($0) == o.id }?.area ?? o.panel.frame, page = o.canvas.bounds
        let pts = (p.corners + [p.knob(in: page).at]).map { CGPoint(x: $0.x + from.x - all.minX, y: $0.y + from.y - all.minY) }
        let lo = pts.map(\.y).min()!, hi = pts.map(\.y).max()!, middle = CGPoint(x: p.center.x + from.x - all.minX, y: p.center.y + from.y - all.minY), x = middle.x - size.width / 2
        var y = lo - 16 - size.height
        if y < 60 { y = hi + 16 }
        if y + size.height > all.height - 30 { y = max(60, min(all.height - 30 - size.height, middle.y)) }
        let left = strip.frame.maxX - all.minX + 8
        let f = NSRect(x: all.minX + max(left, min(all.width - size.width - 8, x)).rounded(), y: all.minY + y.rounded(), width: size.width, height: size.height)
        if isNew { b.setFrame(f, display: true); b.orderFrontRegardless(); b.glide(to: f, alpha: 1, 0.14) }
        else { b.setFrame(f, display: true); b.invalidateShadow() }
    }

    // MARK: Pen or mouse?

    /// The sheet only catches the pointer while the pen is near the tablet. Otherwise clicks
    /// fall through to whatever is underneath.
    func routePointer() {
        let catches = state.drawing && !state.pointing && (penNear || state.s.mouseDraws || state.boardFull)
        for o in overlays where !o.canvas.isDrawing && o.panel.ignoresMouseEvents == catches { o.panel.ignoresMouseEvents = !catches }
        if !catches, state.drawing { NSCursor.arrow.show() }
    }
    private func watchPointer() {
        let mask: NSEvent.EventTypeMask = [.tabletProximity, .tabletPoint, .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] in self?.sense($0, outside: true) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] in self?.sense($0, outside: false); return $0 }) { monitors.append(m) }
    }
    /// What the pen has turned out to be able to do, for Settings.
    private func syncTablet() { let c = Stylus.shared.can; if state.tabletCan != c { state.tabletCan = c } }

    func sense(_ e: NSEvent, outside: Bool) {
        Stylus.shared.note(e)
        if e.type == .scrollWheel, e.phase == .began { shieldOff = false }
        // A scroll belongs to the window it began in. Should one reach the shield all the same, the shield gives way.
        if e.type == .scrollWheel, let w = shield, w.isVisible, e.window === w { shieldOff = true }
        let near = CanvasView.isPen(e)
        if near, !state.s.mouseChosen {
            state.s.mouseChosen = true; state.s.mouseDraws = false
            say("Tablet found. The pen draws, the mouse clicks.", for: 4)
        }
        turn { turns.note(e, pen: near, at: ProcessInfo.processInfo.systemUptime) }
        if near, penNear, guest == nil, state.keysPaused || copyAway { state.keysPaused = false; copyAway = false; refreshKeys() }
        if outside, e.type == .leftMouseDown, state.drawing {
            if state.flyout != nil { state.flyout = nil }
            if !near, state.s.freeKeysOnClick, !state.keysPaused { state.keysPaused = true; refreshKeys() }
            // You are in another app now, so ⌘C is its own again.
            if !near, state.selected > 0, !copyAway { copyAway = true; refreshKeys() }
        }
    }

    /// Not in the first moments, when macOS puts your own app back in front after Mashi was opened.
    func freeKeys() {
        guard state.drawing, state.s.freeKeysOnClick, !penNear, !state.keysPaused, ProcessInfo.processInfo.systemUptime - since > 1.2 else { return }
        letGoOfKeys(); state.keysPaused = true; refreshKeys()
    }
    /// A pen lying on the tablet can be jogged into a click while you scroll, and macOS sends that to whatever is
    /// under it. So while fingers scroll, a small clear window lies there and takes it.
    private func placeShield() {
        guard state.drawing, !shieldOff, let p = turns.lying else { if shield?.isVisible == true { shield!.orderOut(nil) }; return }
        let r = NSRect(x: p.x + Stage.away - 40, y: p.y - 40, width: 80, height: 80)
        let w = shield ?? QuietPanel(frame: r, level: .ink)
        if shield == nil { shield = w; w.ignoresMouseEvents = false }
        if !w.isVisible || abs(w.frame.midX - r.midX) > 15 || abs(w.frame.midY - r.midY) > 15 { w.setFrame(r, display: false) }
        if !w.isVisible { w.orderFrontRegardless() }
    }
    private func turn(_ change: () -> Void) {
        let was = penNear
        change()
        if was != penNear { routePointer() }
        placeShield()
        guard looking == nil, let at = turns.wake else { return }
        // Looks again by itself, since a pen lying still says nothing.
        let w = DispatchWorkItem { [weak self] in
            guard let s = self else { return }
            s.looking = nil
            s.turn { s.turns.check(ProcessInfo.processInfo.systemUptime) }
        }
        looking = w; DispatchQueue.main.asyncAfter(deadline: .now() + max(0.02, min(0.12, at - ProcessInfo.processInfo.systemUptime)), execute: w)
    }

    // MARK: Menu bar

    private func buildStatus() {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "pencil.tip", accessibilityDescription: "Mashi")
        refreshStatus()
    }
    private func refreshStatus() {
        guard status != nil else { return }
        let m = NSMenu()
        let t = m.addItem(withTitle: (state.drawing ? "Stop drawing" : "Start drawing") + "   " + (state.s.keys[Action.toggle.id]?.label ?? ""), action: #selector(menuToggle), keyEquivalent: "")
        let s = m.addItem(withTitle: "Settings…", action: #selector(menuSettings), keyEquivalent: "")
        let h = m.addItem(withTitle: "Tutorial", action: #selector(menuTour), keyEquivalent: ""); h.target = self
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Mashi", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        t.target = self; s.target = self
        status.menu = m
        status.button?.appearsDisabled = !state.drawing
    }
    @objc private func menuToggle() { setDrawing(!state.drawing) }
    @objc private func menuTour() { startTour() }
    @objc private func menuSettings() { openSettings() }

    // MARK: Settings

    /// Fills the window exactly, under its title bar.
    func settingsPage(_ t: SettingsView.Tab) -> NSView {
        let h = FirstClickHost(rootView: SettingsView(tab: t).environmentObject(state))
        h.sizingOptions = []; h.safeAreaRegions = []
        return h
    }
    func openSettings() {
        state.flyout = nil; Names.shared.hide()
        if settingsWindow == nil {
            let w = GlassWindow(size: SettingsView.size)
            w.title = "Mashi Settings"; w.delegate = self
            w.contentView = settingsPage(.shortcuts)
            w.setContentSize(SettingsView.size)
            w.center()
            if !Stage.real { w.setFrameOrigin(NSPoint(x: Stage.away + 300, y: 200)) }
            settingsWindow = w
        }
        settingsWindow?.level = state.drawing ? .strip : .normal
        guard Stage.real else { settingsWindow?.orderFrontRegardless(); return }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ n: Notification) { state.recording = nil; state.keyNote = nil }
    func windowDidResignKey(_ n: Notification) { state.recording = nil; DispatchQueue.main.async { self.refreshKeys() } }

    // MARK: Saving

    func save(withScreen: Bool) {
        state.flyout = nil
        guard let o = active, let screen = NSScreen.screens.first(where: { Overlay.id($0) == o.id }) else { return }
        // With the small board open it is whichever of the two you used last.
        if state.boardFull || o.pane != nil {
            write(compose(o, under: Texture.board(state.s.boardTone, state.s.boardPattern, size: o.canvas.bounds.size, scale: o.canvas.inkScale, space: o.canvas.inkSpace, sight: o.canvas.sight, home: o.pageSize.height)))
        } else if !withScreen {
            guard state.hasInk else { say("Nothing to save yet"); return }
            write(compose(o, under: nil))
        } else {
            guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
                say("Allow Mashi under Screen Recording in System Settings, then reopen it", for: 5); return
            }
            Task { @MainActor in
                do {
                    write(compose(o, under: try await Conductor.capture(o.id, screen, nil)))
                } catch { say("Couldn't capture the screen: \(error.localizedDescription)", for: 5) }
            }
        }
    }
    func compose(_ o: Overlay, under: CGImage?) -> CGImage? {
        let s = o.canvas.bounds.size, k = o.canvas.inkScale
        let c = Texture.context(Int(s.width * k), Int(s.height * k), o.canvas.inkSpace)
        let r = CGRect(x: 0, y: 0, width: c.width, height: c.height)
        if let under { c.draw(under, in: r) }
        if let i = o.canvas.image { c.draw(i, in: r) }
        return c.makeImage()
    }
    private func write(_ img: CGImage?) {
        let url = Conductor.file("Drawing", "png")
        guard let img, let d = NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:]) else { say("Couldn't make the image"); return }
        do { try d.write(to: url); say("Saved to Desktop") } catch { say("Couldn't save: \(error.localizedDescription)", for: 5) }
    }

    /// A short note beside the strip.
    func say(_ text: String, for seconds: Double = 1.8) {
        toast?.orderOut(nil)
        let host = FirstClickHost(rootView: NoteView(text: text).environmentObject(state)), size = host.fittingSize, s = stripFrame()
        let f = NSRect(x: s.maxX + 8, y: s.minY, width: size.width, height: size.height)
        let p = QuietPanel(frame: f.offsetBy(dx: -10, dy: 0), level: .flyout)
        p.contentView = host; p.ignoresMouseEvents = true; p.alphaValue = 0; p.hasShadow = true
        toast = p
        p.orderFrontRegardless()
        p.glide(to: f, alpha: 1, 0.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { p.glide(to: f, alpha: 0, 0.3) { p.orderOut(nil) } }
    }
}
