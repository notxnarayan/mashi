import AppKit
import Carbon.HIToolbox

// MARK: Colour

struct RGB: Codable, Hashable {
    var r, g, b: Double

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 255) / 255; g = Double((hex >> 8) & 255) / 255; b = Double(hex & 255) / 255
    }
    init(h: Double, s: Double, v: Double) {
        let c = NSColor(colorSpace: .sRGB, hue: h, saturation: s, brightness: v, alpha: 1)
        r = Double(c.redComponent); g = Double(c.greenComponent); b = Double(c.blueComponent)
    }
    init?(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        r = Double(c.redComponent); g = Double(c.greenComponent); b = Double(c.blueComponent)
    }
    var ns: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    func cg(_ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
    var hsv: (h: Double, s: Double, v: Double) {
        (Double(ns.hueComponent), Double(ns.saturationComponent), Double(ns.brightnessComponent))
    }
    var luminance: Double { 0.21 * r + 0.72 * g + 0.07 * b }
    /// An everyday name for the colour.
    var word: String {
        let c = hsv
        if c.v < 0.17 { return "black" }
        if c.s < 0.13 { return c.v > 0.88 ? "white" : "grey" }
        let d = c.h * 360
        if d >= 12, d < 46, c.v < 0.62 { return "brown" }
        if c.s < 0.45, c.v > 0.8, d > 300 || d < 12 { return "pink" }
        for (top, n) in [(12.0, "red"), (40, "orange"), (66, "yellow"), (165, "green"), (195, "teal"), (255, "blue"), (290, "purple"), (338, "pink")] where d < top { return n }
        return "red"
    }
}

// MARK: Tools

enum PenKind: String, Codable, CaseIterable {
    case pen, pencil, brush, airbrush, highlighter, fading
    var title: String {
        switch self {
        case .pen: "Pen"; case .pencil: "Pencil"; case .brush: "Brush"
        case .airbrush: "Airbrush"; case .highlighter: "Highlighter"; case .fading: "Fading ink"
        }
    }
    var symbol: String {
        switch self {
        case .pen: "pencil.tip"; case .pencil: "pencil"; case .brush: "paintbrush.pointed"
        case .airbrush: "aqi.medium"; case .highlighter: "highlighter"; case .fading: "timer"
        }
    }
}

enum ShapeKind: String, Codable, CaseIterable {
    case line, arrow, doubleArrow, rectangle, ellipse, triangle, diamond, star
    var title: String {
        switch self {
        case .line: "Line"; case .arrow: "Arrow"; case .doubleArrow: "Double arrow"; case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"; case .triangle: "Triangle"; case .diamond: "Diamond"; case .star: "Star"
        }
    }
    var symbol: String {
        switch self {
        case .line: "line.diagonal"; case .arrow: "arrow.up.right"; case .doubleArrow: "arrow.left.and.right"
        case .rectangle: "rectangle"; case .ellipse: "oval"; case .triangle: "triangle"
        case .diamond: "diamond"; case .star: "star"
        }
    }
    var isOpen: Bool { self == .line || self == .arrow || self == .doubleArrow }
}

enum EraserKind: String, Codable, CaseIterable {
    case precise, soft, stroke, area
    var title: String {
        switch self {
        case .precise: "Precise"; case .soft: "Soft"; case .stroke: "Whole stroke"; case .area: "Area"
        }
    }
    var symbol: String {
        switch self {
        case .precise: "eraser"; case .soft: "circle.dotted"; case .stroke: "scribble"; case .area: "eraser.line.dashed"
        }
    }
    var note: String {
        switch self {
        case .precise: "Rubs out exactly what it touches."
        case .soft: "Feathered edge. Fades ink gradually."
        case .stroke: "Removes a whole stroke or shape at once."
        case .area: "Circle a region to clear it."
        }
    }
}

enum Tool: Codable, Hashable {
    case pen(PenKind), shape(ShapeKind), eraser(EraserKind), lasso, text, laser
    var title: String {
        switch self { case .pen(let k): k.title; case .shape(let k): k.title; case .eraser(let k): k.title; case .lasso: "Lasso"; case .text: "Text"; case .laser: "Laser pointer" }
    }
    var symbol: String {
        switch self { case .pen(let k): k.symbol; case .shape(let k): k.symbol; case .eraser(let k): k.symbol; case .lasso: "lasso"; case .text: "textformat"; case .laser: "rays" }
    }
}

struct PenSettings: Codable, Equatable {
    var color: RGB
    var size: Double
    var opacity = 1.0
    var pressureSize = 0.7
    var pressureOpacity = 0.0
    var smoothing = 0.35
    var texture = 0.0      // paper grain, 0...1
    var angle = 45.0       // highlighter nib
    var flow = 0.3         // airbrush build-up
    var fadeAfter = 1.5    // fading ink, seconds
    var fadeTime = 0.6

    static func standard(_ k: PenKind) -> PenSettings {
        switch k {
        case .pen: PenSettings(color: RGB(0xE5303A), size: 5)
        case .pencil: PenSettings(color: RGB(0xE5303A), size: 4, opacity: 0.95, pressureSize: 0.35, pressureOpacity: 0.7, smoothing: 0.2, texture: 0.7)
        case .brush: PenSettings(color: RGB(0x2F62C9), size: 18, pressureSize: 0.95, smoothing: 0.45, texture: 0.1)
        case .airbrush: PenSettings(color: RGB(0x2F62C9), size: 46, opacity: 0.9, pressureSize: 0.3, pressureOpacity: 0.8, smoothing: 0.2)
        case .highlighter: PenSettings(color: RGB(0xF2DC3D), size: 20, opacity: 0.4, pressureSize: 0, smoothing: 0.4)
        case .fading: PenSettings(color: RGB(0xE5303A), size: 6, pressureSize: 0.5)
        }
    }
}

enum LineStyle: String, Codable, CaseIterable { case solid, dashed, dotted
    var title: String { rawValue.capitalized } }
enum FillStyle: String, Codable, CaseIterable { case outline, tint, solid
    var title: String { rawValue.capitalized } }

struct ShapeSettings: Codable {
    var color = RGB(0xE5303A)
    var size = 4.0
    var opacity = 1.0
    var line = LineStyle.solid
    var fill = FillStyle.outline
    var regular = false
}

enum TextFace: String, Codable, CaseIterable { case plain, serif, mono
    var title: String { rawValue.capitalized } }
struct TextSettings: Codable, Equatable {
    var color = RGB(0xE5303A)
    var size = 24.0
    var face = TextFace.plain
    var bold = false
}
struct LaserSettings: Codable, Equatable {
    var color = RGB(0xFF2B2B)
    var size = 9.0
    var stays = 0.9                 // seconds before the trail goes
}

struct EraserSettings: Codable {
    var size = 28.0
    var pressureSize = 0.4
    var strength = 0.35
}

struct PressureCurve: Codable, Equatable {
    var firmness = 0.0     // -1 light touch ... 1 firm hand
    var low = 0.02
    var high = 0.95
    func map(_ p: Double) -> Double {
        let x = min(1, max(0, (p - low) / max(0.05, high - low)))
        return pow(x, pow(2.6, firmness))
    }
    /// The curve that fits one hand, from pressures measured while it drew lightly, normally and hard.
    static func fitted(light: [Double], normal: [Double], hard: [Double]) -> PressureCurve? {
        func at(_ l: [Double], _ t: Double) -> Double { let s = l.filter { $0 > 0.004 }.sorted(); return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * t))] }
        let lo = at(light, 0.15), mid = at(normal, 0.5), hi = at(hard, 0.75)
        guard light.count > 5, normal.count > 5, hard.count > 5, hi - lo > 0.1 else { return nil }
        var c = PressureCurve()
        c.low = min(0.4, max(0, lo * 0.7)); c.high = min(1, max(0.45, hi))
        let x = min(0.98, max(0.02, (mid - c.low) / max(0.05, c.high - c.low)))
        c.firmness = min(1, max(-1, log(log(0.5) / log(x)) / log(2.6)))       // an everyday stroke lands in the middle
        return c
    }
}

enum BoardTone: String, Codable, CaseIterable { case dark, light
    var title: String { rawValue.capitalized } }
enum BoardPattern: String, Codable, CaseIterable { case plain, dots, lines, grid
    var title: String { rawValue.capitalized } }
enum LookStyle: String, Codable, CaseIterable { case plain, clear, thick
    var title: String { switch self { case .plain: "Plain"; case .clear: "Clear glass"; case .thick: "Thick glass" } } }
/// What a surface is made of. Plain and glass each remember how dark they were.
struct Look: Codable, Equatable {
    var style = LookStyle.plain, solid = 0.94, dark = 0.7
    var range: ClosedRange<Double> { style == .plain ? 0.75...1 : 0.2...1 }      // below this, text over a busy page cannot be read
    var opacity: Double {
        get { min(range.upperBound, max(range.lowerBound, style == .plain ? solid : dark)) }
        set { if style == .plain { solid = newValue } else { dark = newValue } }
    }
}
enum StripPosition: String, Codable, CaseIterable { case top, middle, bottom
    var title: String { rawValue.capitalized } }
enum PenButton: String, Codable, CaseIterable { case erase, menu, hand, undo, nothing
    var title: String {
        switch self { case .erase: "Erase"; case .menu: "Menu"; case .hand: "Move"; case .undo: "Undo"; case .nothing: "Off" }
    } }

/// A pen kept as a favourite: which tool, its colour, size and feel.
struct SavedPen: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var kind: PenKind
    var look: PenSettings
    static let most = 12
    init(_ k: PenKind, _ v: PenSettings) { kind = k; look = v; name = SavedPen.describe(k, v) }
    /// "Thin red pen", "Wide yellow highlighter".
    static func describe(_ k: PenKind, _ v: PenSettings) -> String {
        let usual = PenSettings.standard(k).size, w = v.size < usual * 0.7 ? "Thin" : v.size > usual * 1.5 ? "Wide" : ""
        let l = [w, v.color.word, k.title.lowercased()].filter { !$0.isEmpty }.joined(separator: " ")
        return l.prefix(1).uppercased() + l.dropFirst()
    }
}

/// What is remembered for each tablet, so every one keeps its own feel.
struct TabletFeel: Codable, Equatable {
    var name: String
    var curve = PressureCurve()
    var penButton = PenButton.erase
    var otherButton = PenButton.nothing
    var tilt = true
}

// MARK: Shortcuts

struct KeyCombo: Codable, Hashable {
    var code: UInt32
    var mods: UInt32       // Carbon modifier flags

    init(_ code: Int, _ mods: Int = 0) { self.code = UInt32(code); self.mods = UInt32(mods) }
    init(event: NSEvent) {
        code = UInt32(event.keyCode)
        let f = event.modifierFlags
        var m = 0
        if f.contains(.command) { m |= cmdKey }
        if f.contains(.shift) { m |= shiftKey }
        if f.contains(.option) { m |= optionKey }
        if f.contains(.control) { m |= controlKey }
        mods = UInt32(m)
    }
    /// Safe to hold system-wide: won't swallow ordinary typing.
    var safeEverywhere: Bool {
        Int(mods) & (cmdKey | controlKey | optionKey) != 0 || KeyCombo.functionKeys[Int(code)] != nil
    }
    var label: String {
        var s = ""
        let m = Int(mods)
        if m & controlKey != 0 { s += "⌃" }
        if m & optionKey != 0 { s += "⌥" }
        if m & shiftKey != 0 { s += "⇧" }
        if m & cmdKey != 0 { s += "⌘" }
        return s + KeyCombo.name(Int(code))
    }

    static let functionKeys: [Int: String] = [
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19"]
    static let named: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖",
        kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤", kVK_Escape: "esc"]

    static func name(_ code: Int) -> String {
        if let n = functionKeys[code] ?? named[code] { return n }
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "Key \(code)" }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, len = 0
        var chars = [UniChar](repeating: 0, count: 4)
        data.withUnsafeBytes { p in
            _ = UCKeyTranslate(p.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(code), UInt16(kUCKeyActionDisplay),
                               0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &len, &chars)
        }
        let s = String(utf16CodeUnits: chars, count: len).uppercased()
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Key \(code)" : s
    }
}

enum Action: Hashable {
    case toggle, tool(Tool), colour(Int), sizeUp, sizeDown, eraserUp, eraserDown, undo, redo, clear, board, save, settings, quit
    case dial, eraserDial               // change size by moving round the ring
    case saved(String)                  // a favourite pen, by id
    case pageBack, pageNext, pageNew, pageDrop, hand, zoomIn, zoomOut, zoomFit, pdf      // only on the paper board
    case shot, copy, paste
    case ruler, overview, boardSize, ink
    case point, more                    // the mouse clicks your apps; every tool on the strip
    case ring(String)                   // a circle menu, by id
    case discard, duplicate, letGo      // only live while something is selected

    var needsSelection: Bool { self == .discard || self == .duplicate || self == .letGo || self == .copy }
    /// Their keys are only taken while the board covers the screen. Paste is one, or it would stop you pasting elsewhere.
    var needsBoard: Bool { Action.boardOnly.contains(self) || self == .paste }
    static let boardOnly: [Action] = [.boardSize, .overview, .pageBack, .pageNext, .pageNew, .pageDrop, .hand, .zoomOut, .zoomIn, .zoomFit, .pdf]

    static let groups: [(String, [Action])] = [
        ("Pens", PenKind.allCases.map { .tool(.pen($0)) }),
        ("Shapes", ShapeKind.allCases.map { .tool(.shape($0)) }),
        ("Erasers", EraserKind.allCases.map { .tool(.eraser($0)) } + [.eraserDown, .eraserUp, .eraserDial]),
        ("Text and pointing", [.point, .tool(.text), .tool(.laser), .ruler]),
        ("Lasso", [.tool(.lasso), .duplicate, .discard, .letGo, .copy, .paste]),
        ("Page", [.undo, .redo, .clear, .ink, .board, .save, .settings, .quit, .sizeDown, .sizeUp, .dial]),
        ("Board", boardOnly + [.shot]),
        ("Colours", (0..<6).map { .colour($0) }),
    ]
    static let all: [Action] = [.toggle] + groups.flatMap { $0.1 }

    var id: String {
        switch self {
        case .toggle: "toggle"
        case .tool(.pen(let k)): "pen." + k.rawValue
        case .tool(.shape(let k)): "shape." + k.rawValue
        case .tool(.eraser(let k)): "eraser." + k.rawValue
        case .tool(.lasso): "lasso"; case .tool(.text): "text"; case .tool(.laser): "laser"; case .ruler: "ruler"; case .overview: "overview"; case .boardSize: "boardSize"; case .ink: "ink"
        case .point: "point"; case .more: "more"
        case .discard: "discard"; case .duplicate: "duplicate"; case .letGo: "letGo"
        case .colour(let i): "colour.\(i)"
        case .sizeUp: "sizeUp"; case .sizeDown: "sizeDown"; case .eraserUp: "eraserUp"; case .eraserDown: "eraserDown"; case .undo: "undo"; case .redo: "redo"
        case .clear: "clear"; case .board: "board"; case .save: "save"; case .settings: "settings"
        case .quit: "quit"; case .ring(let i): "ring." + i
        case .dial: "dial"; case .eraserDial: "eraserDial"; case .saved(let i): "saved." + i
        case .pageBack: "pageBack"; case .pageNext: "pageNext"; case .pageNew: "pageNew"; case .pageDrop: "pageDrop"
        case .hand: "hand"; case .zoomIn: "zoomIn"; case .zoomOut: "zoomOut"; case .zoomFit: "zoomFit"; case .pdf: "pdf"
        case .shot: "shot"; case .copy: "copy"; case .paste: "paste"
        }
    }
    var title: String {
        switch self {
        case .toggle: "Drawing on / off"
        case .tool(let t): t.title
        case .colour(let i): "Colour \(i + 1)"
        case .point: "Pointer"; case .more: "More tools"
        case .discard: "Delete"; case .duplicate: "Duplicate"; case .letGo: "Deselect"
        case .sizeUp: "Thicker"; case .sizeDown: "Thinner"; case .eraserUp: "Eraser bigger"; case .eraserDown: "Eraser smaller"; case .undo: "Undo"; case .redo: "Redo"
        case .clear: "Clear all"; case .board: "Board"; case .save: "Save image"; case .settings: "Settings"
        case .quit: "Quit Mashi"
        case .ring(let i): AppState.shared.s.rings.first { $0.id == i }?.name ?? "Circle menu"
        case .dial: "Size dial"; case .eraserDial: "Eraser dial"
        case .saved(let i): AppState.shared.s.saved.first { $0.id == i }?.name ?? "Saved pen"
        case .pageBack: "Page back"; case .pageNext: "Next page"; case .pageNew: "New page"; case .pageDrop: "Delete page"
        case .hand: "Move board"; case .zoomIn: "Zoom in"; case .zoomOut: "Zoom out"; case .zoomFit: "Actual size"; case .pdf: "Save PDF"
        case .ruler: "Ruler"; case .overview: "All pages"; case .boardSize: "Full screen"; case .ink: "Hide drawings"
        case .shot: "Screenshot"; case .copy: "Copy"; case .paste: "Paste"
        }
    }
    var symbol: String {
        switch self {
        case .toggle: "power"
        case .tool(let t): t.symbol
        case .colour: "circle.fill"
        case .point: "cursorarrow"; case .more: "ellipsis"
        case .discard: "trash"; case .duplicate: "plus.square.on.square"; case .letGo: "xmark.circle"
        case .sizeUp: "plus"; case .sizeDown: "minus"; case .eraserUp, .eraserDown: "eraser"
        case .undo: "arrow.uturn.backward"; case .redo: "arrow.uturn.forward"; case .clear: "trash"
        case .board: "doc"; case .save: "square.and.arrow.down"; case .settings: "slider.horizontal.3"
        case .quit: "xmark"; case .ring: "circle.grid.cross"
        case .dial: "dial.medium"; case .eraserDial: "eraser"
        case .saved(let i): AppState.shared.s.saved.first { $0.id == i }?.kind.symbol ?? "questionmark"
        case .pageBack: "chevron.left"; case .pageNext: "chevron.right"; case .pageNew: "doc.badge.plus"; case .pageDrop: "minus.square"
        case .hand: "hand.raised"; case .zoomIn: "plus.magnifyingglass"; case .zoomOut: "minus.magnifyingglass"; case .zoomFit: "1.magnifyingglass"; case .pdf: "doc.richtext"
        case .ruler: "ruler"; case .overview: "square.grid.2x2"; case .boardSize: "arrow.up.left.and.arrow.down.right"; case .ink: "eye"
        case .shot: "camera.viewfinder"; case .copy: "doc.on.doc"; case .paste: "doc.on.clipboard"
        }
    }

    static let defaults: [String: KeyCombo] = {
        var d: [Action: KeyCombo] = [
            .toggle: KeyCombo(kVK_ANSI_D, controlKey | optionKey), .point: KeyCombo(kVK_ANSI_M, controlKey | optionKey),
            .tool(.pen(.pen)): KeyCombo(kVK_ANSI_P), .tool(.pen(.pencil)): KeyCombo(kVK_ANSI_N),
            .tool(.pen(.brush)): KeyCombo(kVK_ANSI_B), .tool(.pen(.airbrush)): KeyCombo(kVK_ANSI_G),
            .tool(.pen(.highlighter)): KeyCombo(kVK_ANSI_H), .tool(.pen(.fading)): KeyCombo(kVK_ANSI_F),
            .tool(.shape(.line)): KeyCombo(kVK_ANSI_L), .tool(.shape(.arrow)): KeyCombo(kVK_ANSI_A),
            .tool(.shape(.doubleArrow)): KeyCombo(kVK_ANSI_A, shiftKey), .tool(.shape(.rectangle)): KeyCombo(kVK_ANSI_R),
            .tool(.shape(.ellipse)): KeyCombo(kVK_ANSI_O), .tool(.shape(.triangle)): KeyCombo(kVK_ANSI_T),
            .tool(.shape(.diamond)): KeyCombo(kVK_ANSI_D), .tool(.shape(.star)): KeyCombo(kVK_ANSI_S),
            .tool(.eraser(.precise)): KeyCombo(kVK_ANSI_E), .tool(.eraser(.soft)): KeyCombo(kVK_ANSI_E, shiftKey),
            .tool(.eraser(.stroke)): KeyCombo(kVK_ANSI_X), .tool(.eraser(.area)): KeyCombo(kVK_ANSI_X, shiftKey),
            .tool(.lasso): KeyCombo(kVK_ANSI_V), .duplicate: KeyCombo(kVK_ANSI_V, shiftKey),
            .discard: KeyCombo(kVK_Delete), .letGo: KeyCombo(kVK_Escape),
            .undo: KeyCombo(kVK_ANSI_Z), .redo: KeyCombo(kVK_ANSI_Z, shiftKey), .clear: KeyCombo(kVK_ANSI_C),
            .board: KeyCombo(kVK_ANSI_K), .save: KeyCombo(kVK_ANSI_S, shiftKey), .settings: KeyCombo(kVK_ANSI_Comma),
            .ring("tools"): KeyCombo(kVK_ANSI_Q), .ring("colours"): KeyCombo(kVK_ANSI_W),
            .sizeDown: KeyCombo(kVK_ANSI_LeftBracket), .sizeUp: KeyCombo(kVK_ANSI_RightBracket),
            .dial: KeyCombo(kVK_ANSI_Backslash), .eraserDial: KeyCombo(kVK_ANSI_Backslash, shiftKey),
            .pageBack: KeyCombo(kVK_LeftArrow), .pageNext: KeyCombo(kVK_RightArrow), .pageNew: KeyCombo(kVK_ANSI_N, shiftKey),
            .hand: KeyCombo(kVK_Space), .zoomOut: KeyCombo(kVK_ANSI_Minus), .zoomIn: KeyCombo(kVK_ANSI_Equal), .zoomFit: KeyCombo(kVK_ANSI_0),
            .tool(.text): KeyCombo(kVK_ANSI_T, shiftKey), .tool(.laser): KeyCombo(kVK_ANSI_L, shiftKey), .ruler: KeyCombo(kVK_ANSI_R, shiftKey), .overview: KeyCombo(kVK_ANSI_P, shiftKey), .boardSize: KeyCombo(kVK_ANSI_F, shiftKey), .ink: KeyCombo(kVK_ANSI_H, shiftKey),
            .shot: KeyCombo(kVK_ANSI_K, shiftKey), .copy: KeyCombo(kVK_ANSI_C, cmdKey), .paste: KeyCombo(kVK_ANSI_V, cmdKey),
        ]
        for (i, k) in [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6].enumerated() {
            d[.colour(i)] = KeyCombo(k)
        }
        return Dictionary(uniqueKeysWithValues: d.map { ($0.key.id, $0.value) })
    }()
}

// MARK: Everything that is remembered

/// What someone mostly uses Mashi for. It decides the few tools of the simple strip and how Mashi starts out.
enum Setup: String, Codable, CaseIterable {
    case study, teaching, drawing
    var title: String { rawValue.capitalized }
    var note: String { switch self { case .study: "Notes and working over lessons"; case .teaching: "Pointing things out to others"; case .drawing: "Sketching, with the brush to hand" } }
    var symbol: String { switch self { case .study: "book"; case .teaching: "person.wave.2"; case .drawing: "paintbrush.pointed" } }
    var extra: Tool { switch self { case .study: .pen(.highlighter); case .teaching: .laser; case .drawing: .pen(.brush) } }
    func apply(to s: inout Settings) {
        s.setup = self; s.simple = true; s.snapShapes = self != .drawing
        s.tool = .pen(.pen); s.lastPen = .pen
    }
}

struct Settings: Codable {
    var pens: [String: PenSettings] = Dictionary(uniqueKeysWithValues: PenKind.allCases.map { ($0.rawValue, .standard($0)) })
    var shape = ShapeSettings()
    var eraser = EraserSettings()
    var text = TextSettings()
    var laser = LaserSettings()
    var curve = PressureCurve()
    var palette: [RGB] = [0xE5303A, 0x2F62C9, 0x5C8A4A, 0xE0A526, 0x111111, 0xFFFFFF,
                          0x2F8F8B, 0x8A4B7D, 0xF2DC3D, 0xEE8FA6, 0x7FB4D9, 0x888888].map { RGB($0) }
    var keys = Action.defaults
    var rings = RingMenu.defaults
    var tool = Tool.pen(.pen)
    var lastPen = PenKind.pen
    var lastShape = ShapeKind.arrow
    var lastEraser = EraserKind.precise
    var boardTone = BoardTone.dark
    var boardPattern = BoardPattern.plain
    var position = StripPosition.middle
    var largeStrip = false
    var wave = true                 // the icons on the strip swell under the pointer
    var hubLook = Look(), settingsLook = Look()
    var boardSpot: CGRect?          // where the small board was left, from the screen's corner
    var mouseDraws = true           // until a tablet is found, when the pen takes over
    var mouseChosen = false         // that has happened, or you set it yourself
    var freeKeysOnClick = false
    var penButton = PenButton.erase
    var launchedBefore = false
    // Off until asked for
    var holdKeys = false            // a held tool key only borrows the tool
    var snapShapes = false          // a drawn shape straightens when the pen rests
    var lightSave = false           // autosave writes only the page that changed
    var perApp = false              // every app has a drawing of its own
    var saved: [SavedPen] = []
    // For whoever is new
    var simple = false              // the strip shows a few tools, and More brings the rest
    var setup = Setup.study         // what those few are for
    var welcomed = false            // has been asked about the tour
    var hints = true                // after a few clicks, the key for the same thing
    var hinted: [String] = []
    var onNote = true               // a few words by the strip while Mashi is on
    // The tablet in use. The values above and here are its own, the rest wait in `tablets`.
    var otherButton = PenButton.nothing
    var tilt = true
    var speedWidth = false          // for pointers that report no pressure
    var tablet = ""
    var tablets: [String: TabletFeel] = [:]
    var keysFor = 16                // the version whose shortcuts have been handed out

    /// Settings saved by an earlier version keep everything they have. Only what is new gets defaults.
    static func read(_ d: Data) -> Settings? {
        guard var old = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as? [String: Any] else { return nil }
        // Before the mouse drew from the start, it drew only for those who asked.
        if old["mouseChosen"] == nil { old["mouseChosen"] = true; if old["mouseDraws"] == nil { old["mouseDraws"] = false } }
        let hadRings = old["rings"] != nil, hadKeys = old["keysFor"] != nil
        for (k, v) in base where old[k] == nil { old[k] = v }
        guard let m = try? JSONSerialization.data(withJSONObject: old), var s = try? JSONDecoder().decode(Settings.self, from: m) else { return nil }
        if !hadRings {
            // Keys already chosen for something else stay there. The menu takes the next free letter.
            let near = [kVK_ANSI_Q, kVK_ANSI_W, kVK_ANSI_E, kVK_ANSI_R, kVK_ANSI_T, kVK_ANSI_A, kVK_ANSI_S, kVK_ANSI_D, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_Z, kVK_ANSI_X,
                        kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_B, kVK_ANSI_Y, kVK_ANSI_U, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_M].map { KeyCombo($0) }
            for r in s.rings where s.keys["ring." + r.id] == nil {
                s.keys["ring." + r.id] = ([Action.defaults["ring." + r.id]].compactMap { $0 } + near).first { !s.keys.values.contains($0) }
            }
        }
        if !hadKeys {
            // What is new gets its usual key only if nothing of yours is on it.
            for a in Action.boardOnly + [.shot, .copy, .paste, .dial, .eraserDial, .tool(.text), .tool(.laser), .ruler] where s.keys[a.id] == nil {
                if let k = Action.defaults[a.id], !s.keys.values.contains(k) { s.keys[a.id] = k }
            }
            if s.keys[Action.hand.id] == nil { s.keys[Action.hand.id] = [kVK_ANSI_M, kVK_ANSI_J].map { KeyCombo($0) }.first { !s.keys.values.contains($0) } }
        }
        if (old["keysFor"] as? Int ?? 0) < 14 {
            let k = Action.defaults[Action.boardSize.id]!
            if s.keys[Action.boardSize.id] == nil, !s.keys.values.contains(k) { s.keys[Action.boardSize.id] = k }
        }
        if (old["keysFor"] as? Int ?? 0) < 15, s.keys[Action.ink.id] == nil {
            // H for hide where it is free.
            s.keys[Action.ink.id] = [KeyCombo(kVK_ANSI_H), KeyCombo(kVK_ANSI_H, shiftKey)].first { !s.keys.values.contains($0) }
        }
        if (old["keysFor"] as? Int ?? 0) < 16, s.keys[Action.point.id] == nil, let k = Action.defaults[Action.point.id], !s.keys.values.contains(k) { s.keys[Action.point.id] = k }
        s.keysFor = 16
        return s
    }
}

enum Flyout: String, CaseIterable { case pens, shapes, erasers, colour, board, save }

final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var s: Settings { didSet { scheduleSave() } }
    @Published var drawing = false
    @Published var pointing = false        // the mouse clicks your apps although Mashi is on
    @Published var moreOpen = false        // the whole strip, for now
    @Published var advanced = false        // the rest of the General page
    var compact: Bool { s.simple && !moreOpen }
    /// The words by the strip, both that drawing is on and the tips.
    var suggestions: Bool {
        get { s.onNote || s.hints }
        set { var n = s; n.onNote = newValue; n.hints = newValue; s = n }
    }
    private var clicks: [String: Int] = [:]
    /// A tool clicked for the third time has a key worth knowing. Said once for each.
    func clicked(_ a: Action) -> String? {
        clicks[a.id, default: 0] += 1
        guard s.hints, live(a), clicks[a.id] == 3, !s.hinted.contains(a.id), let k = s.keys[a.id] else { return nil }
        s.hinted.append(a.id); return "Tip: press \(k.label) for \(a.title)"
    }
    /// With the simple strip, only the keys of what it shows. A stray letter never brings a tool you have not met.
    func live(_ a: Action) -> Bool {
        guard compact else { return true }
        switch a {
        case .toggle, .point, .more, .undo, .redo, .colour, .sizeUp, .sizeDown, .settings, .letGo, .ink, .tool(.pen(.pen)), .tool(.eraser(.precise)): return true
        default: return a == .tool(s.setup.extra) || boardOn && (a.needsBoard || a == .board)
        }
    }
    @Published var boardOn = false
    @Published var inkHidden = false
    @Published var boardFull = false       // the board covers the screen, instead of being a small window
    @Published var flyout: Flyout?
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var hasInk = false
    @Published var selected = 0            // how many strokes the lasso holds
    @Published var selectedColour: RGB?
    @Published var refining = false        // taps add or remove strokes
    @Published var barPalette = false
    var recolour: (RGB) -> Void = { _ in }
    @Published var recording: Action?
    @Published var keyNote: String?
    @Published var keysPaused = false
    @Published var page = 0                // which board page, and of how many
    @Published var pageCount = 1
    @Published var zoom = 1.0
    @Published var order: [String] = []    // the pages, by name
    @Published var tray = false            // all of them on show
    @Published var rulerOn = false
    @Published var typing = false
    @Published var tablet: String?         // the name of the one last used
    @Published var tabletCan = Set<String>()

    private static let key = "settings.v1"
    private var pending: DispatchWorkItem?

    private init() {
        if let d = UserDefaults.standard.data(forKey: Self.key) ?? Before.settings(Self.key), let v = Settings.read(d) { s = v }
        else {
            s = Settings()
            #if !SELFTEST
            Setup.study.apply(to: &s)
            #endif
        }
    }
    private func scheduleSave() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    func saveNow() {
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    var tool: Tool { s.tool }
    func pen(_ k: PenKind) -> PenSettings { s.pens[k.rawValue] ?? .standard(k) }
    func select(_ t: Tool) {
        if pointing { pointing = false }
        var n = s
        n.tool = t
        switch t {
        case .pen(let k): n.lastPen = k
        case .shape(let k): n.lastShape = k
        case .eraser(let k): n.lastEraser = k
        case .lasso, .text, .laser: break
        }
        s = n
    }
    /// A note opened again brings its look with it.
    func edit(text t: TextSettings) { var n = s; n.text = t; n.tool = .text; s = n }

    /// The ink colour of the tool in hand. While erasing it is the last pen's.
    var colour: RGB {
        if selected > 0 { return selectedColour ?? pen(s.lastPen).color }
        switch s.tool { case .shape: return s.shape.color; case .text: return s.text.color; case .laser: return s.laser.color; default: break }
        return pen(s.lastPen).color
    }
    func setColour(_ c: RGB) {
        if selected > 0 { recolour(c); return }
        if pointing { pointing = false }
        var n = s
        switch n.tool {
        case .shape: n.shape.color = c
        case .text: n.text.color = c
        case .laser: n.laser.color = c
        default:
            n.pens[n.lastPen.rawValue, default: .standard(n.lastPen)].color = c
            n.tool = .pen(n.lastPen)
        }
        s = n
    }
    var size: Double {
        switch s.tool {
        case .pen(let k): pen(k).size
        case .shape: s.shape.size
        case .eraser: s.eraser.size
        case .text: s.text.size
        case .laser: s.laser.size
        case .lasso: 1
        }
    }
    func setSize(_ v: Double) {
        let v = min(150, max(1, v))
        switch s.tool {
        case .pen(let k): s.pens[k.rawValue, default: .standard(k)].size = v
        case .shape: s.shape.size = min(40, v)
        case .eraser: s.eraser.size = max(4, v)
        case .text: s.text.size = max(8, v)
        case .laser: s.laser.size = min(60, max(3, v))
        case .lasso: break
        }
    }
    /// Changes only the eraser, whatever tool is in hand.
    func nudgeEraser(_ up: Bool) { s.eraser.size = min(150, max(4, (s.eraser.size * (up ? 1.25 : 1 / 1.25)).rounded())) }
    func nudgeSize(_ up: Bool) {
        let v = size
        setSize((up ? max(v + 1, v * 1.18) : min(v - 1, v / 1.18)).rounded())
    }

    /// Everything the tool in hand consists of, so it can be put back after borrowing another.
    struct Hand { var tool: Tool, pen: PenKind, shape: ShapeKind, eraser: EraserKind, pens: [String: PenSettings] }
    var hand: Hand {
        get { Hand(tool: s.tool, pen: s.lastPen, shape: s.lastShape, eraser: s.lastEraser, pens: s.pens) }
        set { var n = s; n.tool = newValue.tool; n.lastPen = newValue.pen; n.lastShape = newValue.shape; n.lastEraser = newValue.eraser; n.pens = newValue.pens; s = n }
    }

    // Favourite pens
    func keepPen() -> SavedPen? {
        guard s.saved.count < SavedPen.most else { return nil }
        let p = SavedPen(s.lastPen, pen(s.lastPen))
        s.saved.append(p)
        return p
    }
    func usePen(_ id: String) {
        guard let p = s.saved.first(where: { $0.id == id }) else { return }
        var n = s
        n.pens[p.kind.rawValue] = p.look; n.lastPen = p.kind; n.tool = .pen(p.kind)
        s = n
    }
    func dropPen(_ id: String) {
        var n = s
        n.saved.removeAll { $0.id == id }; n.keys["saved." + id] = nil
        for i in n.rings.indices { n.rings[i].items.removeAll { $0 == "saved." + id } }
        s = n
    }

    /// Another tablet was picked up: its own settings come back, and the last one's are put away.
    func use(tablet key: String, name: String) {
        tablet = name
        guard key != s.tablet else { return }
        var n = s
        let feel = TabletFeel(name: name, curve: n.curve, penButton: n.penButton, otherButton: n.otherButton, tilt: n.tilt)
        if n.tablet.isEmpty { n.tablets[key] = feel }           // what was set so far was set with this one
        else {
            var last = feel; last.name = n.tablets[n.tablet]?.name ?? name
            n.tablets[n.tablet] = last
            let f = n.tablets[key] ?? TabletFeel(name: name)
            n.tablets[key] = f
            n.curve = f.curve; n.penButton = f.penButton; n.otherButton = f.otherButton; n.tilt = f.tilt
        }
        n.tablet = key
        s = n
    }

    var allActions: [Action] { Action.all + s.rings.map { .ring($0.id) } + s.saved.map { .saved($0.id) } }
    func restoreKeys() {
        var k = Action.defaults.filter { id, _ in !id.hasPrefix("ring.") }
        for p in s.saved { if let c = s.keys["saved." + p.id], !k.values.contains(c) { k["saved." + p.id] = c } }
        for r in s.rings {        // menus keep theirs unless a tool wants it back
            let id = "ring." + r.id
            if let c = Action.defaults[id] ?? s.keys[id], !k.values.contains(c) { k[id] = c }
        }
        s.keys = k
    }

    func bind(_ a: Action, to k: KeyCombo?) {
        var n = s
        keyNote = nil
        if let k {
            if let other = allActions.first(where: { $0 != a && n.keys[$0.id] == k }) {
                if other == .toggle { keyNote = "\(k.label) already turns drawing on and off. Pick another key."; return }
                n.keys[other.id] = nil
                keyNote = "\(k.label) now belongs to \(a.title). \(other.title) has no shortcut."
            }
        }
        n.keys[a.id] = k
        s = n
    }
}

/// A circle menu: what is in it and how big it is.
struct RingMenu: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var items: [String]             // action ids, clockwise from the top
    var ownRadius: Double?          // nil lets the ring fit what is in it
    static let most = 12
    static let radii = 85.0...210.0
    /// Each slot adds the same length of ring, so icons stay about as far apart however many there are.
    static func fitting(_ n: Int) -> Double { min(radii.upperBound, max(radii.lowerBound, 55 + 8 * Double(n))) }
    var radius: Double { ownRadius ?? RingMenu.fitting(actions.count) }
    var size: Double { radius * 2 }

    static let defaults = [
        RingMenu(id: "tools", name: "Tools", items: ["pen.pen", "pen.highlighter", "shape.arrow", "shape.rectangle", "lasso", "eraser.precise", "undo", "pen.brush"]),
        RingMenu(id: "colours", name: "Colours", items: (0..<8).map { "colour.\($0)" }),
    ]
    static func fresh(_ n: Int) -> RingMenu { RingMenu(id: UUID().uuidString, name: "Menu \(n)", items: ["pen.pen", "eraser.precise", "undo", "redo"]) }

    var actions: [Action] { items.compactMap(Action.init(id:)) }
    /// Where slot `i` of `n` sits, as an offset from the centre with y pointing down.
    static func offset(_ i: Int, of n: Int, _ r: CGFloat) -> CGSize {
        let t = CGFloat(i) / CGFloat(max(1, n)) * 2 * .pi - .pi / 2
        return CGSize(width: cos(t) * r, height: sin(t) * r)
    }
    /// The slot in the direction of a point, or nothing near the centre.
    static func slot(_ dx: CGFloat, _ dy: CGFloat, of n: Int, dead: CGFloat) -> Int? {
        guard n > 0, hypot(dx, dy) > dead else { return nil }
        let step = 2 * CGFloat.pi / CGFloat(n), t = atan2(dy, dx) + .pi / 2
        return ((Int((t / step).rounded()) % n) + n) % n
    }
}

extension Action {
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    init?(id: String) {
        if let a = Action.byID[id] { self = a }
        else if id.hasPrefix("colour."), let n = Int(id.dropFirst(7)) { self = .colour(n) }
        else if id.hasPrefix("ring.") { self = .ring(String(id.dropFirst(5))) }
        else if id.hasPrefix("saved.") { self = .saved(String(id.dropFirst(6))) }
        else { return nil }
    }
}

// MARK: Where you are looking

/// Where on an endless page you are looking, and how closely.
struct Sight: Codable, Equatable {
    var zoom: CGFloat = 1, x: CGFloat = 0, y: CGFloat = 0
    static let range: ClosedRange<CGFloat> = 0.1...6
    var t: CGAffineTransform { CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: x, ty: y) }
    var isHome: Bool { zoom == 1 && x == 0 && y == 0 }
    /// Closer or further, with one spot on the screen staying where it is.
    func zoomed(to z: CGFloat, at p: CGPoint) -> Sight {
        let z = min(Sight.range.upperBound, max(Sight.range.lowerBound, z)), k = z / zoom
        return Sight(zoom: z, x: p.x - (p.x - x) * k, y: p.y - (p.y - y) * k)
    }
    /// Whole pixels, so ink stays sharp.
    func snapped(_ k: CGFloat) -> Sight { Sight(zoom: zoom, x: (x * k).rounded() / k, y: (y * k).rounded() / k) }
}
