import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts through the Carbon hot key API, which needs no permissions.
final class HotKeys {
    static let shared = HotKeys()
    var fire: (Action) -> Void = { _ in }
    /// Off while testing, so a test never takes letters from whoever is typing.
    #if SELFTEST
    static var live = false
    private(set) var wanted: Set<Action> = []
    #else
    static let live = true
    #endif
    var release: (Action) -> Void = { _ in }
    private var extra: (ref: EventHotKeyRef, id: UInt32)?
    private(set) var failed: Set<String> = []
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: Action] = [:]
    private var next: UInt32 = 1

    private init() {
        var spec = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                    EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
            var id = EventHotKeyID()
            let ok = GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                       MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard ok == noErr, let a = HotKeys.shared.actions[id.id] else { return OSStatus(eventNotHandledErr) }
            if GetEventKind(ev) == UInt32(kEventHotKeyReleased) { HotKeys.shared.release(a) } else { HotKeys.shared.fire(a) }
            return noErr
        }, 2, &spec, nil, nil)
    }

    /// One more key on top of the rest, without disturbing keys that are being held.
    func add(_ a: Action, _ k: KeyCombo) {
        dropExtra()
        guard Self.live else { return }
        var ref: EventHotKeyRef?
        if RegisterEventHotKey(k.code, k.mods, EventHotKeyID(signature: 0x4D52474E, id: next), GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
            extra = (ref, next); actions[next] = a; next += 1
        }
    }
    func dropExtra() {
        if let e = extra { UnregisterEventHotKey(e.ref); actions[e.id] = nil }
        extra = nil
    }

    func register(_ list: [Action], keys: [String: KeyCombo]) {
        dropExtra()
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []; actions = [:]; failed = []
        #if SELFTEST
        wanted = Set(list.filter { keys[$0.id] != nil })
        #endif
        guard Self.live else { return }
        for a in list {
            guard let k = keys[a.id] else { continue }
            var ref: EventHotKeyRef?
            let st = RegisterEventHotKey(k.code, k.mods, EventHotKeyID(signature: 0x4D52474E, id: next), GetApplicationEventTarget(), 0, &ref)
            if st == noErr, let ref { refs.append(ref); actions[next] = a } else { failed.insert(a.id) }
            next += 1
        }
    }
}
