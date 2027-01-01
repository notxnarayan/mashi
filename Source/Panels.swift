import AppKit
import SwiftUI

/// Where the screen is. Tests run on a stage far outside every display, so nothing they open is ever
/// seen, and they never touch the pointer, the focus, the menu bar or the clipboard.
enum Stage {
    #if SELFTEST
    static let away: CGFloat = ProcessInfo.processInfo.environment["MASHI_HERE"] == nil ? 14000 : 0, real = false
    static let clipboard = NSPasteboard(name: NSPasteboard.Name("margin.test.\(getpid())"))
    #else
    static let away: CGFloat = 0, real = true
    static let clipboard = NSPasteboard.general
    #endif
    static var pointer: CGPoint { let p = NSEvent.mouseLocation; return CGPoint(x: p.x + away, y: p.y) }
}
extension NSScreen {
    var area: NSRect { frame.offsetBy(dx: Stage.away, dy: 0) }
    var free: NSRect { visibleFrame.offsetBy(dx: Stage.away, dy: 0) }
}
extension NSCursor { func show() { if Stage.real { set() } } }

/// The Settings window: a sheet of glass like the strip, which takes the keyboard so names can be typed.
final class GlassWindow: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        hidesOnDeactivate = false; isReleasedWhenClosed = false; isFloatingPanel = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        acceptsMouseMovedEvents = true
        appearance = NSAppearance(named: .darkAqua)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { Stage.real ? super.constrainFrameRect(r, to: s) : r }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, e.charactersIgnoringModifiers == "w", AppState.shared.recording == nil { close(); return true }
        return super.performKeyEquivalent(with: e)
    }
    /// Siri would otherwise take Mashi for the app you are looking at. See Guests.swift.
    @objc(_ignoreForIntelligence) func lookPast() -> Bool { true }
}

/// A borderless window that never takes focus from the app you are working in.
final class QuietPanel: NSPanel {
    init(frame: NSRect, level: NSWindow.Level) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.level = level
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        allowsToolTipsWhenApplicationIsInactive = true
    }
    /// Only for typing.
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }
    /// Siri and Apple Intelligence read the front windows. This is not the app you are in, so they look past it.
    /// If a macOS update drops the question, nobody asks and nothing breaks.
    @objc(_ignoreForIntelligence) func lookPast() -> Bool { true }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }

    private var turn = 0
    func glide(to f: NSRect, alpha: CGFloat, _ seconds: Double, then done: (() -> Void)? = nil) {
        turn += 1
        let mine = turn
        let quick = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = quick ? 0.01 : seconds
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.9, 0.3, 1)
            animator().setFrame(f, display: true)
            animator().alphaValue = alpha
        }, completionHandler: { [weak self] in if self?.turn == mine { done?() } })
    }
}

/// SwiftUI host that reacts to the very first click, even while another app is in front.
final class FirstClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

extension NSWindow.Level {
    static let ink = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
    static let board = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
    static let strip = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 3)
    static let flyout = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 4)
}

/// The transparent sheet over one display.
final class Overlay {
    let panel: QuietPanel, canvas: CanvasView, id: CGDirectDisplayID
    private let paper = CALayer(), marks = CAShapeLayer()
    let name: String
    private(set) var glass: Page, board: Page
    private var wash = ""                 // what the paper shows now
    let pane: PaneBox?                    // set when this is the small board
    /// How big a page is, which for the small board is more than it shows.
    let pageSize: CGSize
    /// The lower left corner of what is drawn on, on the screen.
    var origin: CGPoint { CGPoint(x: panel.frame.minX + (pane?.sheet.frame.minX ?? 0), y: panel.frame.minY + (pane?.sheet.frame.minY ?? 0)) }

    init(screen: NSScreen, glass: Page, board: Page) {
        id = Overlay.id(screen); name = Overlay.name(screen); self.glass = glass; self.board = board
        pane = nil; pageSize = screen.area.size
        panel = QuietPanel(frame: screen.area, level: .ink)
        let box = NSView(frame: NSRect(origin: .zero, size: screen.area.size))
        box.wantsLayer = true
        paper.frame = box.bounds; paper.opacity = 0
        box.layer?.addSublayer(paper)
        marks.frame = paper.bounds; marks.fillColor = nil; paper.addSublayer(marks)
        canvas = CanvasView(frame: box.bounds)
        canvas.page = glass
        box.addSubview(canvas)
        panel.contentView = box
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.setFrame(screen.area, display: false)
    }
    /// The board on its own, in a small window. It shows the same pages as the whole screen would.
    init(small host: Overlay, board: Page, frame: NSRect, glass face: NSView) {
        id = host.id; name = host.name; glass = Page(); self.board = board; pageSize = host.pageSize
        panel = QuietPanel(frame: frame, level: .board)
        let box = NSView(frame: NSRect(origin: .zero, size: PaneBox.page(frame.size).size))
        box.wantsLayer = true
        box.layer?.addSublayer(paper)
        marks.fillColor = nil; paper.addSublayer(marks)
        canvas = CanvasView(frame: box.bounds)
        canvas.pageHeight = host.pageSize.height
        box.addSubview(canvas)
        let p = PaneBox(glass: face, sheet: box, size: frame.size)
        pane = p
        panel.contentView = p; panel.hasShadow = true
        panel.setFrame(frame, display: false)
        p.laid = { [weak self] in self?.fill() }
        fill()
    }
    /// The page grows and shrinks with its window.
    private func fill() {
        guard let b = pane?.sheet.bounds, b.width > 0 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        paper.frame = b; marks.frame = b
        CATransaction.commit()
        if canvas.frame != b { canvas.frame = b }
        lay(AppState.shared.s, canvas.sight)
    }
    static func id(_ s: NSScreen) -> CGDirectDisplayID {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0
    }

    /// Stays the same when the Mac restarts, unlike the display number.
    static func name(_ s: NSScreen) -> String {
        guard let u = CGDisplayCreateUUIDFromDisplayID(id(s))?.takeRetainedValue() else { return "display \(id(s))" }
        return CFUUIDCreateString(nil, u) as String
    }

    func showBoard(_ on: Bool, _ s: Settings, animated: Bool = true) {
        CATransaction.begin()
        if on {
            CATransaction.setDisableActions(true)
            canvas.greet(board)
            lay(s, canvas.sight(of: board))
            CATransaction.commit(); CATransaction.begin()
        }
        CATransaction.setAnimationDuration(animated ? 0.22 : 0)
        paper.opacity = on ? 1 : 0
        CATransaction.commit()
        let want = on ? board : glass
        if canvas.page !== want { canvas.page = want }
    }
    /// The paper under the board. Moved or zoomed, its pattern goes along with the ink.
    func lay(_ s: Settings, _ at: Sight) {
        let shown = at.isHome ? s.boardPattern : .plain, w = "\(s.boardTone) \(shown) \(canvas.inkScale) \(canvas.bounds.size)"
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if w != wash {
            wash = w
            paper.contentsScale = canvas.inkScale
            paper.contents = Texture.board(s.boardTone, shown, size: canvas.bounds.size, scale: canvas.inkScale, space: canvas.inkSpace)
        }
        marks.isHidden = at.isHome || s.boardPattern == .plain
        if !marks.isHidden {
            let (p, gap) = Texture.marks(canvas.bounds.size, s.boardPattern, at, home: canvas.pageHeight ?? canvas.bounds.height), dots = s.boardPattern == .dots
            marks.contentsScale = canvas.inkScale
            marks.path = p; marks.strokeColor = Texture.markColour(s.boardTone, s.boardPattern)
            marks.lineWidth = dots ? 2 : 1; marks.lineCap = dots ? .round : .butt
            marks.lineDashPattern = dots ? [0.001, NSNumber(value: Double(gap))] : nil
        }
        CATransaction.commit()
    }
    /// Another app came forward, with its own drawing.
    func wear(_ p: Page, shown: Bool) {
        glass = p
        guard shown else { return }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let t = CATransition(); t.type = .fade; t.duration = 0.14
            canvas.layer?.add(t, forKey: "turn")
        }
        canvas.page = p
    }
    /// Another page slides in from the side it lies on.
    func turn(to p: Page, forward: Bool, shown: Bool) {
        board = p
        if shown { canvas.greet(p) }
        guard shown else { return }
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let t = CATransition(); t.type = .push; t.subtype = forward ? .fromRight : .fromLeft; t.duration = 0.24
            t.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.9, 0.3, 1)
            canvas.layer?.add(t, forKey: "turn")
        }
        canvas.page = p
    }
}

/// Where everything sits on the strip. Flyouts line up with the button that opened them.
struct StripMetrics {
    let large: Bool
    var cell: CGFloat { large ? 42 : 34 }
    var icon: CGFloat { large ? 17 : 14 }
    let gap: CGFloat = 11, pad: CGFloat = 5
    var width: CGFloat { cell + pad * 2 }
    static let full: [[StripItem]] = [
        [.flyout(.pens), .flyout(.shapes), .flyout(.erasers), .act(.tool(.lasso)), .act(.point)], [.flyout(.colour)],
        [.act(.undo), .act(.redo), .act(.clear)], [.flyout(.board), .flyout(.save)], [.act(.settings), .act(.quit)]]
    /// A few tools to begin with. More brings the others, and takes them away again.
    static var rows: [[StripItem]] {
        let a = AppState.shared
        if a.compact { return [[.flyout(.pens), .act(.tool(a.s.setup.extra)), .flyout(.erasers), .act(.point)], [.flyout(.colour)], [.act(.undo)], [.act(.more), .act(.quit)]] }
        return a.s.simple ? full.dropLast() + [[.act(.more)] + full.last!] : full
    }
    var height: CGFloat { CGFloat(Self.rows.joined().count) * cell + CGFloat(Self.rows.count - 1) * gap + pad * 2 }
    /// The middle of every icon, from the top.
    func middle(_ group: Int, _ row: Int) -> CGFloat {
        pad + CGFloat(Self.rows[..<group].reduce(0) { $0 + $1.count } + row) * cell + CGFloat(group) * gap + cell / 2
    }
    func top(of f: Flyout) -> CGFloat {
        var y = pad
        for g in Self.rows { for i in g { if i == .flyout(f) { return y }; y += cell }; y += gap }
        return y
    }
}
enum StripItem: Hashable { case flyout(Flyout), act(Action) }
