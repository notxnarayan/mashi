import AppKit

// Drawings are written to disk shortly after every change and read back at launch.

private struct StoredItem: Codable {
    var id: Int
    var born: Double                    // wall clock, since uptime restarts with the Mac
    var ink: Ink?, shape: Shape?, cut: Path?, photo: Picture?, text: Words?
    var cuts: [StoredItem]

    struct Ink: Codable {
        var color: RGB, opacity: Double, texture: Double, nib: String, nibValue: Double
        var erases: Bool, grain: CGAffineTransform, samples: Data
    }
    struct Shape: Codable { var kind: ShapeKind, style: ShapeSettings, a: CGPoint, b: CGPoint, t: CGAffineTransform }
    struct Path: Codable { var ops: [Int], points: [CGPoint] }
    struct Words: Codable { var text: String, style: TextSettings, width: Double, t: CGAffineTransform }
    struct Picture: Codable { var place: Int, rect: CGRect, t: CGAffineTransform }       // the picture itself is kept once per page

    init(_ i: Item, _ zero: Double, _ album: (Photo) -> Int) {
        id = i.id; born = i.born + zero
        cuts = i.cuts.map { StoredItem($0, zero, album) }
        switch i.kind {
        case .ink(let st, let s):
            let nib: (String, Double) = switch st.nib { case .round: ("round", 0); case .chisel(let a): ("chisel", a); case .spray(let f): ("spray", f) }
            var f: [Double] = []; f.reserveCapacity(s.count * 4)
            for q in s { f += [Double(q.p.x), Double(q.p.y), Double(q.r), Double(q.a)] }
            ink = Ink(color: st.color, opacity: st.opacity, texture: st.texture, nib: nib.0, nibValue: nib.1, erases: st.erases, grain: st.grain,
                      samples: f.withUnsafeBufferPointer { Data(buffer: $0) })
        case .shape(let k, let st, let a, let b, let t): shape = Shape(kind: k, style: st, a: a, b: b, t: t)
        case .cut(let p):
            var o = Path(ops: [], points: [])
            p.applyWithBlock { e in
                let n = [CGPathElementType.moveToPoint: 1, .addLineToPoint: 1, .addQuadCurveToPoint: 2, .addCurveToPoint: 3][e.pointee.type] ?? 0
                o.ops.append(Int(e.pointee.type.rawValue))
                for i in 0..<n { o.points.append(e.pointee.points[i]) }
            }
            cut = o
        case .photo(let p, let r, let t): photo = Picture(place: album(p), rect: r, t: t)
        case .text(let n, let t): text = Words(text: n.text, style: n.style, width: n.width, t: t)
        }
    }

    func item(_ zero: Double, _ album: [Photo]) throws -> Item {
        let kind: ItemKind
        if let i = ink {
            var st = InkStyle(color: i.color)
            st.opacity = i.opacity; st.texture = i.texture; st.erases = i.erases; st.grain = i.grain
            st.nib = i.nib == "chisel" ? .chisel(i.nibValue) : i.nib == "spray" ? .spray(i.nibValue) : .round
            var f = [Double](repeating: 0, count: i.samples.count / 8)
            _ = f.withUnsafeMutableBytes { i.samples.copyBytes(to: $0) }
            var samples: [Sample] = []; samples.reserveCapacity(f.count / 4)
            for k in stride(from: 0, to: f.count - 3, by: 4) {
                let p = CGPoint(x: f[k], y: f[k + 1])
                samples.append(Sample(p: p, r: CGFloat(f[k + 2]), a: CGFloat(f[k + 3])))
            }
            kind = .ink(st, samples)
        } else if let s = shape { kind = .shape(s.kind, s.style, s.a, s.b, s.t) }
        else if let c = cut {
            let m = CGMutablePath(); var n = 0
            func next() throws -> CGPoint { guard n < c.points.count else { throw CocoaError(.coderReadCorrupt) }; n += 1; return c.points[n - 1] }
            for o in c.ops {
                switch CGPathElementType(rawValue: Int32(o)) {
                case .moveToPoint: m.move(to: try next())
                case .addLineToPoint: m.addLine(to: try next())
                case .addQuadCurveToPoint: let a = try next(); m.addQuadCurve(to: try next(), control: a)
                case .addCurveToPoint: let a = try next(), b = try next(); m.addCurve(to: try next(), control1: a, control2: b)
                default: m.closeSubpath()
                }
            }
            kind = .cut(m)
        } else if let p = photo {
            guard album.indices.contains(p.place) else { throw CocoaError(.coderReadCorrupt) }
            kind = .photo(album[p.place], p.rect, p.t)
        } else if let w = text {
            kind = .text(Note(w.text, w.style, width: w.width), w.t)
        } else { throw CocoaError(.coderReadCorrupt) }
        return Item(kind, cuts: try cuts.map { try $0.item(zero, album) }, id: id, born: born - zero)
    }
}

/// A page and its undo history. Strokes shared between steps are written once.
private struct StoredPage: Codable {
    var table: [StoredItem] = [], now: [Int] = [], past: [[Int]] = [], future: [[Int]] = []
    var album: [Data]?, key: String?, sight: Sight?

    /// Without its history a page is as small as what is on it.
    init(_ s: Page.Snapshot, _ zero: Double, history: Bool = true) {
        var seats: [ObjectIdentifier: Int] = [:], pictures: [Data] = []
        func seat(_ p: Photo) -> Int {
            if let n = seats[ObjectIdentifier(p)] { return n }
            pictures.append(p.data); seats[ObjectIdentifier(p)] = pictures.count - 1
            return pictures.count - 1
        }
        var place: [ObjectIdentifier: Int] = [:]
        var rows: [StoredItem] = []
        func put(_ l: [Item]) -> [Int] {
            l.map { i in
                if let n = place[ObjectIdentifier(i)] { return n }
                rows.append(StoredItem(i, zero, seat)); place[ObjectIdentifier(i)] = rows.count - 1
                return rows.count - 1
            }
        }
        now = put(s.items)
        if history { past = s.past.suffix(60).map(put); future = s.future.suffix(60).map(put) }
        table = rows
        album = pictures.isEmpty ? nil : pictures
        key = s.key.isEmpty ? nil : s.key; sight = s.sight.isHome ? nil : s.sight
    }
    func snapshot(_ zero: Double) throws -> Page.Snapshot {
        let photos = try (album ?? []).map { d -> Photo in guard let p = Photo(data: d) else { throw CocoaError(.coderReadCorrupt) }; return p }
        let t = try table.map { try $0.item(zero, photos) }
        func get(_ l: [Int]) throws -> [Item] { try l.map { guard t.indices.contains($0) else { throw CocoaError(.coderReadCorrupt) }; return t[$0] } }
        return try Page.Snapshot(items: get(now), past: past.map(get), future: future.map(get), key: key ?? "", sight: sight ?? Sight())
    }
}

/// What one display holds: the drawing over your apps, and the board's pages.
struct Sheets {
    var glass = Page()
    var apps: [String: Page] = [:]         // over each app, when they have drawings of their own
    var boards: [Page] = [Sheets.blank()]
    var at = 0
    var board: Page { boards[min(at, boards.count - 1)] }
    static func blank() -> Page { let p = Page(); p.moves = true; return p }
}

/// Everything is in one file, written whole. With the lighter autosave only the page that changed is
/// written while you work, beside that file, and the whole of it again when you quit.
enum Session {
    private struct File: Codable {
        var version = 2, boardOn = false, displays: [String: [StoredPage]] = [:]      // the first is the glass, the rest are the board
        var at: [String: Int]?, stamp: String?, apps: [String: [String: StoredPage]]?
    }
    /// The order of the pages since the whole file was last written. `base` says which writing that was.
    private struct Outline: Codable {
        struct Display: Codable { var pages: [String], at: Int, apps: [String: String]? }
        var base = "", boardOn = false, displays: [String: Display] = [:]
    }
    private static let queue = DispatchQueue(label: "margin.session", qos: .utility)

    static var url: URL = {
        #if SELFTEST
        // Tests never touch the real drawings.
        return URL(fileURLWithPath: ProcessInfo.processInfo.environment["MASHI_SESSION"] ?? NSTemporaryDirectory() + "mashi-test-\(getpid()).plist")
        #else
        let f = Before.folder(in: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f.appendingPathComponent("session.plist")
        #endif
    }()
    static var recent: URL { url.deletingPathExtension().appendingPathExtension("recent") }
    fileprivate static var zero: Double { Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime }

    // Only touched on the queue
    private static var stamp: String?                 // of the whole file on disk, once known
    private static var written: [String: Int] = [:]   // the change each page was last written at
    private(set) static var lastBytes = 0, lastFiles = 0

    private static func put<T: Encodable>(_ v: T, _ to: URL) throws {
        let e = PropertyListEncoder(); e.outputFormat = .binary
        let d = try e.encode(v)
        try d.write(to: to, options: .atomic)
        lastBytes += d.count; lastFiles += 1
    }

    /// `wait` is for quitting: returns once the file is safely written, whole.
    static func save(_ pages: [String: Sheets], boardOn: Bool, light: Bool = false, wait: Bool = false) {
        struct Copy { var snap: Page.Snapshot, rev: Int }
        func copy(_ p: Page) -> Copy { Copy(snap: p.snapshot, rev: p.rev) }
        // An app nothing was ever drawn over is not worth a place.
        let copies = pages.mapValues { s in (at: s.at, pages: ([s.glass] + s.boards).map(copy), apps: s.apps.filter { !$0.value.items.isEmpty || $0.value.canUndo }.mapValues(copy)) }, zero = zero, url = url, recent = recent
        let work = {
            lastBytes = 0; lastFiles = 0
            do {
                if light, !wait, let base = stamp {
                    try FileManager.default.createDirectory(at: recent, withIntermediateDirectories: true)
                    for d in copies.values { for c in d.pages + Array(d.apps.values) where written[c.snap.key] != c.rev {
                        try put(StoredPage(c.snap, zero, history: false), recent.appendingPathComponent(c.snap.key + ".plist"))
                        written[c.snap.key] = c.rev
                    } }
                    // Last, so it never names a page that is not there yet.
                    try put(Outline(base: base, boardOn: boardOn, displays: copies.mapValues { .init(pages: $0.pages.map(\.snap.key), at: $0.at, apps: $0.apps.mapValues(\.snap.key)) }), recent.appendingPathComponent("outline.plist"))
                    return
                }
                let new = UUID().uuidString
                try put(File(boardOn: boardOn, displays: copies.mapValues { $0.pages.map { StoredPage($0.snap, zero) } }, at: copies.mapValues(\.at), stamp: new,
                             apps: copies.mapValues { $0.apps.mapValues { StoredPage($0.snap, zero) } }), url)
                // From here on whatever is beside it belongs to an older writing and is ignored.
                stamp = new
                for d in copies.values { for c in d.pages + Array(d.apps.values) { written[c.snap.key] = c.rev } }
                if FileManager.default.fileExists(atPath: recent.path) { try? FileManager.default.removeItem(at: recent) }
            } catch { NSLog("Mashi could not save the session: \(error)") }
        }
        if wait { queue.sync(execute: work) } else { queue.async(execute: work) }
    }
    static func finish() { queue.sync {} }

    static func load() -> (pages: [String: Sheets], boardOn: Bool) {
        guard let d = try? Data(contentsOf: url) else { return ([:], false) }
        do {
            let f = try PropertyListDecoder().decode(File.self, from: d), zero = zero
            var all = try f.displays.mapValues { l -> Sheets in
                var s = Sheets()
                if l.count > 0 { s.glass = Page(try l[0].snapshot(zero)) }
                if l.count > 1 { s.boards = try l[1...].map { let p = Page(try $0.snapshot(zero)); p.moves = true; return p } }
                return s
            }
            for (k, n) in f.at ?? [:] { if let c = all[k]?.boards.count { all[k]!.at = min(max(0, n), c - 1) } }
            for (k, l) in f.apps ?? [:] where all[k] != nil { all[k]!.apps = try l.mapValues { Page(try $0.snapshot(zero)) } }
            queue.sync { stamp = f.stamp }
            let on = f.stamp.flatMap { newer($0, &all, zero) } ?? f.boardOn
            // Pages just read are what is on disk.
            let revs = all.values.flatMap { [$0.glass] + $0.boards + Array($0.apps.values) }.map { ($0.key, $0.rev) }
            queue.sync { written = Dictionary(revs) { a, _ in a } }
            return (all, on)
        } catch {
            // Never write over something that might still be rescued.
            let aside = url.deletingLastPathComponent().appendingPathComponent("session-unreadable-\(Int(Date().timeIntervalSince1970)).plist")
            try? FileManager.default.moveItem(at: url, to: aside)
            NSLog("Mashi could not read the last session, kept at \(aside.path): \(error)")
            return ([:], false)
        }
    }
    /// If Mashi did not get to quit properly, the pages written since take the place of the older ones.
    private static func newer(_ stamp: String, _ all: inout [String: Sheets], _ zero: Double) -> Bool? {
        let read = PropertyListDecoder()
        guard let d = try? Data(contentsOf: recent.appendingPathComponent("outline.plist")), let o = try? read.decode(Outline.self, from: d), o.base == stamp else { return nil }
        for (name, l) in o.displays {
            let old = all[name], known = Dictionary((old.map { [$0.glass] + $0.boards + Array($0.apps.values) } ?? []).map { ($0.key, $0) }) { a, _ in a }
            func page(_ k: String) -> Page? {
                guard let d = try? Data(contentsOf: recent.appendingPathComponent(k + ".plist")), let s = try? read.decode(StoredPage.self, from: d).snapshot(zero) else { return known[k] }
                // Its history is the last one kept, and that version itself is one step back.
                let was = known[k]?.snapshot
                return Page(Page.Snapshot(items: s.items, past: was.map { $0.past + [$0.items] } ?? [], future: [], key: k, sight: s.sight))
            }
            let pages = l.pages.compactMap(page)
            guard pages.count > 1 else { continue }
            var s = Sheets(); s.glass = pages[0]; s.boards = Array(pages[1...]); s.boards.forEach { $0.moves = true }; s.at = min(max(0, l.at), s.boards.count - 1)
            s.apps = (l.apps ?? [:]).compactMapValues(page)
            all[name] = s
        }
        return o.boardOn
    }
}

extension Session {
    /// Ink for the clipboard, so it can be pasted back as ink.
    static func pack(_ items: [Item]) -> Data? {
        let e = PropertyListEncoder(); e.outputFormat = .binary
        return try? e.encode(StoredPage(Page.Snapshot(items: items, past: [], future: []), zero))
    }
    static func unpack(_ d: Data) -> [Item]? { try? PropertyListDecoder().decode(StoredPage.self, from: d).snapshot(zero).items }
}
