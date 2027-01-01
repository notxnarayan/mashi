import AppKit
import Combine

// Typed notes: tap where the words should go, type, tap elsewhere.

/// Where you type. A small window that takes the keyboard while your app stays in front.
final class NoteEditor: NSObject, NSTextViewDelegate, NSWindowDelegate {
    let panel: QuietPanel, view: NoteText
    private(set) var style: TextSettings
    let top: CGPoint, width: CGFloat            // the upper left corner of the words, on the canvas
    private let canvas: CGPoint, frame = NoteFrame()
    var done: () -> Void = {}
    static let pad: CGFloat = 7
    private var watch: AnyCancellable?

    init(_ text: String, _ s: TextSettings, at p: CGPoint, width w: CGFloat, on screen: CGPoint, state: AppState) {
        style = s; top = p; width = w; canvas = screen
        let store = NSTextStorage(), lay = NSLayoutManager(), box = NSTextContainer(size: CGSize(width: w, height: .greatestFiniteMagnitude))
        box.lineFragmentPadding = 0; lay.usesFontLeading = true
        store.addLayoutManager(lay); lay.addTextContainer(box)
        view = NoteText(frame: CGRect(x: 0, y: 0, width: w, height: 10), textContainer: box)
        panel = QuietPanel(frame: .zero, level: .flyout)
        super.init()
        view.textContainerInset = .zero; view.drawsBackground = false; view.isRichText = false; view.allowsUndo = true
        view.isHorizontallyResizable = false; view.isVerticallyResizable = false
        view.isAutomaticQuoteSubstitutionEnabled = false; view.isAutomaticDashSubstitutionEnabled = false; view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false; view.isContinuousSpellCheckingEnabled = false
        view.string = text
        view.delegate = self
        view.finish = { [weak self] in self?.done() }
        frame.addSubview(view); frame.wantsLayer = true
        panel.contentView = frame; panel.takesKeys = true; panel.delegate = self; panel.ignoresMouseEvents = false
        restyle(s)
        view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        // Colour and size can be changed while typing.
        watch = state.$s.map(\.text).removeDuplicates().dropFirst().sink { [weak self] in self?.restyle($0) }
        panel.initialFirstResponder = view
        if Stage.real { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }     // tests never take the keyboard
        panel.makeFirstResponder(view)
    }
    private func restyle(_ s: TextSettings) {
        style = s
        view.typingAttributes = Note.look(s); view.insertionPointColor = s.color.ns
        view.textStorage?.setAttributes(Note.look(s), range: NSRange(location: 0, length: view.textStorage?.length ?? 0))
        fit()
    }
    /// The window is just as big as the words.
    private func fit() {
        guard let l = view.layoutManager, let c = view.textContainer else { return }
        l.ensureLayout(for: c)
        let u = l.usedRect(for: c), p = NoteEditor.pad
        let w = min(width, max(style.size * 0.9, ceil(u.width) + style.size * 0.35)), h = ceil(max(Note.line(style), u.height, l.extraLineFragmentRect.maxY))
        panel.setFrame(NSRect(x: canvas.x + top.x - p, y: canvas.y + top.y - h - p, width: w + p * 2, height: h + p * 2), display: true)
        view.frame = CGRect(x: p, y: p, width: width, height: h)
        frame.needsDisplay = true
    }
    func textDidChange(_ n: Notification) { fit() }
    func windowDidResignKey(_ n: Notification) { DispatchQueue.main.async { [weak self] in self?.done() } }
    var text: String {
        view.unmarkText()
        var t = view.string
        while let l = t.last, l.isWhitespace { t.removeLast() }
        return t
    }
    func close() { watch = nil; done = {}; panel.delegate = nil; view.delegate = nil; panel.orderOut(nil) }
}

/// A hairline that shows on light and dark alike.
final class NoteFrame: NSView {
    override func draw(_ d: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 6, yRadius: 6)
        NSColor(white: 0.5, alpha: 0.14).setFill(); p.fill()         // and enough to catch a click anywhere inside
        p.lineWidth = 2; NSColor(white: 0, alpha: 0.35).setStroke(); p.stroke()
        p.lineWidth = 1; NSColor(white: 1, alpha: 0.7).setStroke(); p.stroke()
    }
}

final class NoteText: NSTextView {
    var finish: () -> Void = {}
    override func cancelOperation(_ s: Any?) { finish() }
    /// There is no Edit menu to provide these.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        let f = e.modifierFlags.intersection([.command, .shift, .option, .control])
        guard f == .command || f == [.command, .shift] else { return super.performKeyEquivalent(with: e) }
        if e.keyCode == 36 || e.keyCode == 76 { finish(); return true }
        switch (e.charactersIgnoringModifiers?.lowercased(), f == .command) {
        case ("c", true): copy(nil)
        case ("x", true): cut(nil)
        case ("v", true): pasteAsPlainText(nil)
        case ("a", true): selectAll(nil)
        case ("z", true): undoManager?.undo()
        case ("z", false): undoManager?.redo()
        default: return super.performKeyEquivalent(with: e)
        }
        return true
    }
}

extension CanvasView {
    /// `p` is where the pen touched: the first line is centred on it.
    func write(at p: CGPoint) {
        let s = state.s.text
        openNote("", s, at: CGPoint(x: p.x.rounded(), y: (p.y + Note.line(s) / 2).rounded()), width: max(120, bounds.maxX - p.x - 24))
    }
    /// Words already on the page open again where they are, at the size you see them.
    func rewrite(_ i: Item) {
        guard case .text(let n, let t) = i.kind else { return }
        finishNote(); deselect()
        let all = t.concatenating(sight.t), z = all.scale
        var s = n.style; s.size *= z
        state.edit(text: s)
        editing = i
        rebuild(i.bounds)
        openNote(n.text, s, at: CGPoint(x: all.tx, y: all.ty), width: n.width * z)
    }
    private func openNote(_ t: String, _ s: TextSettings, at p: CGPoint, width: CGFloat) {
        let e = NoteEditor(t, s, at: p, width: width, on: window?.convertPoint(toScreen: convert(CGPoint.zero, to: nil)) ?? .zero, state: state)
        note = e
        e.done = { [weak self] in self?.finishNote() }
        onTyping(true)
    }
    func finishNote() {
        guard let e = note else { return }
        note = nil
        let t = e.text, s = e.style, old = editing
        editing = nil
        e.close()
        if let old, case .text(let n, let m) = old.kind {
            let z = m.concatenating(sight.t).scale
            var kept = s; kept.size = s.size / z
            let same = t == n.text && abs(kept.size - n.style.size) < 0.01 && kept.color == n.style.color && kept.face == n.style.face && kept.bold == n.style.bold
            if !same, let at = page.items.firstIndex(where: { $0 === old }) {
                page.endStep(); page.remember()
                if t.isEmpty { page.items.remove(at: at); rebuild(old.bounds) }
                else {
                    let new = Item(.text(Note(t, kept, width: n.width), m), id: old.id, born: old.born)
                    page.items[at] = new; rebuild(old.bounds.union(new.bounds))
                }
                onChange()
            } else { rebuild(old.bounds) }
        } else if !t.isEmpty { place(Item(.text(Note(t, s, width: e.width), CGAffineTransform(translationX: e.top.x, y: e.top.y)))) }
        onTyping(false)
    }
    func words(at p: CGPoint) -> Item? {
        page.items.last { if case .text = $0.kind { return $0.hit(onPage(p), 4 / sight.zoom) }; return false }
    }
}
