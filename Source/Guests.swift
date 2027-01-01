import AppKit
import Darwin
import os

// Getting along with Spotlight, Siri and Apple Intelligence.

/// Something that opens over the app you are in and takes what you type, without coming to the front as an app does.
struct Guest: Equatable {
    let window: Int, layer: Int
    /// Search boxes and helpers of this kind. Each is an app of its own, known by its identifier.
    static let known: Set<String> = [
        "com.apple.Spotlight", "com.apple.campo", "com.apple.Campo", "com.apple.CampoRemoteService", "com.apple.Siri", "com.apple.siri", "com.apple.SiriNCService", "com.apple.SiriApp",
        "com.apple.WritingToolsUIService", "com.apple.WritingTools.xpc.WritingToolsViewService", Guest.shots, "com.apple.CharacterPaletteIM", "com.apple.PasswordsMenuBarExtra",
        "com.raycast.macos", "com.runningwithcrayons.Alfred", "com.runningwithcrayons.Alfred-Preferences", "at.obdev.LaunchBar"]
    /// The Screenshot tool leaves an unseen window over the whole screen after use, which lets every click through.
    /// So it only counts while it takes clicks, and its little preview in the corner never does.
    static let shots = "com.apple.screencaptureui"
    private static var ids: [pid_t: Bool] = [:], shooters: Set<pid_t> = []
    private static let lock = NSLock()

    /// The front one that is open now, if any. Needs no permission: only whose windows are where.
    static func open(_ list: [[String: Any]], knows: (pid_t) -> Bool = Guest.isKnown,
                     shoots: (pid_t) -> Bool = Guest.isShots, takes: (Int, CGRect) -> Bool = Guest.takesClicks) -> Guest? {
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, knows(pid), (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let b = w[kCGWindowBounds as String] as? [String: Any], let wide = b["Width"] as? Double, let high = b["Height"] as? Double, wide >= 120, high >= 30,
                  let n = w[kCGWindowNumber as String] as? Int else { continue }
            if shoots(pid), wide < 400 || !takes(n, CGRect(x: b["X"] as? Double ?? 0, y: b["Y"] as? Double ?? 0, width: wide, height: high)) { continue }
            return Guest(window: n, layer: w[kCGWindowLayer as String] as? Int ?? 0)
        }
        return nil
    }
    static func look() -> Guest? { open(CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []) }
    /// Whether a click anywhere on it would land on it. `r` is measured from the top of the main display, as the window list does.
    static func takesClicks(_ n: Int, _ r: CGRect) -> Bool {
        let top = CGDisplayBounds(CGMainDisplayID()).height
        return [(0.5, 0.5), (0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)].contains { x, y in
            NSWindow.windowNumber(at: NSPoint(x: r.minX + r.width * x, y: top - r.minY - r.height * y), belowWindowWithWindowNumber: 0) == n
        }
    }
    static func isShots(_ pid: pid_t) -> Bool { isKnown(pid) && { lock.lock(); defer { lock.unlock() }; return shooters.contains(pid) }() }
    static func isKnown(_ pid: pid_t) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let k = ids[pid] { return k }
        let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, k = id.map(known.contains) ?? false
        if ids.count > 600 { ids = [:]; shooters = [] }
        if id == shots { shooters.insert(pid) } else { shooters.remove(pid) }
        ids[pid] = k
        return k
    }
}

/// Watches for one while drawing is on. It looks from the side, so drawing never waits for it.
final class GuestWatch {
    var changed: (Guest?) -> Void = { _ in }
    private let queue = DispatchQueue(label: "margin.guests", qos: .userInitiated)
    private var timer: DispatchSourceTimer?, now: Guest?
    func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 0.12, leeway: .milliseconds(30))
        t.setEventHandler { [weak self] in
            guard let s = self else { return }
            let g = Guest.look()
            guard g != s.now else { return }
            s.now = g; DispatchQueue.main.async { s.changed(g) }
        }
        timer = t; t.resume()
    }
    func stop() { timer?.cancel(); timer = nil; queue.async { [weak self] in self?.now = nil } }
}

/// Who may close Mashi. Since it has no Dock icon, macOS takes it for something left over in the background and asks it
/// to quit about a minute after Siri or Spotlight has looked at the screen. You, and logging out, can always close it.
enum Quitting {
    static let log = Logger(subsystem: "io.github.notxnarayan.mashi", category: "quit")
    #if SELFTEST
    nonisolated(unsafe) static var helpers = ["/usr/libexec/"]
    #else
    static let helpers = ["/usr/libexec/"]
    #endif
    static func allowed(from path: String?, ending session: Bool) -> Bool {
        guard let path, !session else { return true }
        return !helpers.contains { path.hasPrefix($0) }
    }
    static func path(_ pid: pid_t) -> String? {
        var b = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &b, UInt32(b.count)) > 0 ? String(cString: b) : nil
    }
    /// Reads the request macOS is delivering at this moment. There is none when you use X or the menu.
    static func allowedNow() -> Bool {
        guard let e = NSAppleEventManager.shared().currentAppleEvent, e.eventClass == AEEventClass(kCoreEventClass), e.eventID == AEEventID(kAEQuitApplication) else { return true }
        let who = e.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr)).flatMap { path($0.int32Value) }
        let ok = allowed(from: who, ending: e.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil)
        log.notice("\(ok ? "Quitting for" : "Staying open, asked by", privacy: .public) \(who ?? "?", privacy: .public)")
        return ok
    }
}

