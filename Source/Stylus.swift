import AppKit
import IOKit

// Any pen on any tablet. macOS describes them all the same way, but drivers leave different parts
// out, so this goes by what a pen has actually reported and never by its brand.

/// One reading of a pen or mouse, tidied up.
struct Touch {
    var isPen = false
    var pressure: Double?           // nil when the pointer has none to give
    var lean = 0.0                  // 0 upright ... 1 lying flat
    var turn: Double?               // barrel rotation in radians
    var eraser = false              // the other end of the pen
}

final class Stylus {
    static let shared = Stylus()

    struct Kind: Equatable { var vendor = 0, model = 0, name = "" }
    private(set) var kind = Kind()
    private(set) var inRange = false
    private(set) var eraser = false
    /// Learned as the pen is used.
    private(set) var marksEvents = false       // its mouse events say they come from a pen
    private(set) var hasTilt = false, hasTurn = false, hasEraser = false
    private var claimsPressure: Bool?
    private var low = Double.infinity, high = -Double.infinity, readings = 0
    private var point: (pressure: Double, tilt: CGPoint, turn: Double, at: TimeInterval)?      // from drivers that send these separately
    var changed: (Kind) -> Void = { _ in }

    /// A pen that has given the same reading all along has no pressure, whatever it claims.
    var isFlat: Bool { claimsPressure == false && high <= 0 || readings > 25 && high - low < 0.004 }
    var can: Set<String> {
        var s = Set<String>()
        if !isFlat, readings > 0 { s.insert("pressure") }
        if hasTilt { s.insert("tilt") }; if hasTurn { s.insert("rotation") }; if hasEraser { s.insert("eraser") }
        return s
    }

    /// Every event goes through here once, wherever it lands.
    func note(_ e: NSEvent) {
        switch e.type {
        case .tabletProximity: proximity(e)
        case .tabletPoint:
            inRange = true
            point = (Double(e.pressure), e.tilt, Double(e.rotation), e.timestamp)
            learn(Double(e.pressure), e.tilt, Double(e.rotation), pressed: e.pressure > 0)
        case .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            if e.subtype == .tabletProximity { proximity(e) }
            else if e.subtype == .tabletPoint {
                marksEvents = true
                let down = e.type == .leftMouseDragged || e.type == .rightMouseDragged || e.type == .otherMouseDragged
                learn(Double(e.pressure), e.tilt, Double(e.rotation), pressed: down)
            }
        default: break
        }
    }
    private func proximity(_ e: NSEvent) {
        inRange = e.isEnteringProximity
        guard inRange else { eraser = false; point = nil; return }
        eraser = e.pointingDeviceType == .eraser
        if eraser { hasEraser = true }
        enter(vendor: e.vendorID, model: e.tabletID, capabilities: e.capabilityMask)
    }
    func enter(vendor: Int, model: Int, capabilities: Int) {
        claimsPressure = capabilities == 0 ? nil : capabilities & 0x0400 != 0
        if kind.vendor == vendor, kind.model == model, !kind.name.isEmpty { return }
        // Someone else's pen: nothing learned about the last one applies.
        marksEvents = false; hasTilt = false; hasTurn = false; hasEraser = eraser
        low = .infinity; high = -.infinity; readings = 0; point = nil
        kind = Kind(vendor: vendor, model: model, name: Stylus.name(vendor))
        changed(kind)
    }
    private func learn(_ p: Double, _ tilt: CGPoint, _ turn: Double, pressed: Bool) {
        if hypot(tilt.x, tilt.y) > 0.05 { hasTilt = true }
        if abs(turn) > 0.5 { hasTurn = true }
        guard pressed else { return }
        low = min(low, p); high = max(high, p); readings += 1
    }

    /// Is this event from a pen? Most drivers mark them. For one that never does, being in range is the sign.
    func isPen(_ e: NSEvent) -> Bool {
        switch e.type {
        case .tabletPoint, .tabletProximity: return true
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged, .mouseMoved:
            if e.subtype == .tabletPoint || e.subtype == .tabletProximity { return true }
            return inRange && !marksEvents && point != nil
        default: return false
        }
    }
    func read(_ e: NSEvent) -> Touch {
        guard isPen(e) else { return Touch() }
        var t = Touch(isPen: true, eraser: eraser)
        var tilt = CGPoint.zero, turn = 0.0
        if e.type == .tabletPoint || e.subtype == .tabletPoint { t.pressure = Double(e.pressure); tilt = e.tilt; turn = Double(e.rotation) }
        else if let p = point { t.pressure = p.pressure; tilt = p.tilt; turn = p.turn }
        if isFlat { t.pressure = nil }
        // Resting in a hand a pen leans a little. Only a real lean counts.
        t.lean = hasTilt ? min(1, max(0, (hypot(tilt.x, tilt.y) - 0.5) / 0.42)) : 0
        t.turn = hasTurn ? turn * .pi / 180 : nil
        return t
    }

    // MARK: Names

    private static let makers = [0x056A: "Wacom tablet", 0x256C: "Huion or Gaomon tablet", 0x28BD: "XP-Pen tablet", 0x2FEB: "Veikk tablet", 0x05AC: "Apple Pencil"]
    /// The product name the tablet gives over USB or Bluetooth.
    private static func name(_ vendor: Int) -> String {
        #if !SELFTEST
        var list: io_iterator_t = 0
        if vendor != 0, vendor != 0x05AC, IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &list) == KERN_SUCCESS {
            defer { IOObjectRelease(list) }
            while case let d = IOIteratorNext(list), d != 0 {
                defer { IOObjectRelease(d) }
                func get(_ k: String) -> Any? { IORegistryEntryCreateCFProperty(d, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
                if get("VendorID") as? Int == vendor, let n = get("Product") as? String, !n.isEmpty { return n }
            }
        }
        #endif
        return makers[vendor] ?? "Tablet"
    }
    #if SELFTEST
    func forget() { kind = Kind(); inRange = false; eraser = false; marksEvents = false; hasTilt = false; hasTurn = false; hasEraser = false; claimsPressure = nil; low = .infinity; high = -.infinity; readings = 0; point = nil }
    #endif
}

/// Stands in for pressure when a pointer has none: quick strokes are thin, slow ones full.
struct SpeedPress {
    private var last: (p: CGPoint, t: TimeInterval)?, value = 0.62
    mutating func next(_ p: CGPoint, _ t: TimeInterval) -> Double {
        defer { last = (p, t) }
        guard let l = last, t > l.t else { return value }
        let v = Double(p.distance(l.p)) / (t - l.t)
        value += (min(0.9, max(0.22, 0.9 - v / 2600)) - value) * 0.18
        return value
    }
}
