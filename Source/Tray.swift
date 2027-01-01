import AppKit
import SwiftUI

// Every page of the board at a glance, and a drawing for each app.

/// Small pictures of the pages, made in the background and only when a page has changed.
final class Thumbs: ObservableObject {
    @Published private(set) var images: [String: CGImage] = [:]
    private var made: [String: String] = [:]
    private let queue = DispatchQueue(label: "margin.thumbs", qos: .userInitiated)
    static let size = CGSize(width: 132, height: 86)
    private(set) var drawn = 0

    func refresh(_ pages: [Page], _ screen: CGSize, _ tone: BoardTone, _ pattern: BoardPattern) {
        let keys = Set(pages.map(\.key))
        for k in images.keys where !keys.contains(k) { images[k] = nil; made[k] = nil }
        for p in pages {
            let stamp = "\(p.rev) \(tone) \(pattern)", key = p.key, items = p.items
            guard made[key] != stamp else { continue }
            made[key] = stamp
            queue.async { [weak self] in
                let i = Thumbs.picture(items, screen, tone, pattern)
                DispatchQueue.main.async { guard let s = self, s.made[key] == stamp else { return }; s.images[key] = i; s.drawn += 1 }
            }
        }
    }
    /// The page as it opens, or all of it if there is ink further out.
    static func picture(_ items: [Item], _ screen: CGSize, _ tone: BoardTone, _ pattern: BoardPattern) -> CGImage? {
        let ink = items.reduce(CGRect.null) { $0.union($1.bounds) }, home = CGRect(origin: .zero, size: screen)
        let r = home.contains(ink) ? home : home.union(ink.insetBy(dx: -30, dy: -30))
        let c = Texture.context(Int(size.width * 2), Int(size.height * 2), Texture.sRGB)
        c.setFillColor(Texture.ground(tone).cg()); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        let k = min(CGFloat(c.width) / r.width, CGFloat(c.height) / r.height)
        c.translateBy(x: (CGFloat(c.width) - r.width * k) / 2, y: (CGFloat(c.height) - r.height * k) / 2)
        c.scaleBy(x: k, y: k); c.translateBy(x: -r.minX, y: -r.minY)
        for i in items {
            // Fine lines would all but vanish at this size.
            let thin = i.trace.reach * k
            if case .ink = i.kind, thin < 1 { i.thickened(1 / max(0.05, thin)).draw(c, in: r) }
            else if case .shape = i.kind, thin < 1 { i.thickened(1 / max(0.05, thin)).draw(c, in: r) } else { i.draw(c, in: r) }
        }
        return c.makeImage()
    }
}

struct PageTray: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var thumbs: Thumbs
    static let cell: CGFloat = 144, height: CGFloat = 126
    @Local private var held: String?
    @Local private var by: CGFloat = 0

    /// Where a page dragged this far would land.
    static func landing(_ i: Int, _ by: CGFloat, _ n: Int) -> Int { min(n - 1, max(0, i + Int((by / cell).rounded()))) }

    var body: some View {
        ScrollViewReader { roll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(state.order.enumerated()), id: \.element) { i, key in
                        page(i, key).id(key)
                    }
                    Button { Conductor.shared.perform(.pageNew) } label: {
                        Image(systemName: "plus").font(.system(size: 15)).foregroundStyle(Tone.soft).frame(width: 44, height: Thumbs.size.height)
                    }.buttonStyle(PressStyle(radius: 8)).named("New page").padding(.bottom, 20).padding(.horizontal, 4)
                }.padding(.horizontal, 6).frame(height: Self.height)
            }
            .onChange(of: state.page) { _, n in if state.order.indices.contains(n) { withAnimation(.easeOut(duration: 0.2)) { roll.scrollTo(state.order[n]) } } }
            .onAppear { if state.order.indices.contains(state.page) { roll.scrollTo(state.order[state.page]) } }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .sheet(18)
    }
    private func page(_ i: Int, _ key: String) -> some View {
        let here = i == state.page, shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button { if held == nil { Conductor.shared.openPage(i) } } label: {
            VStack(spacing: 5) {
                ZStack {
                    if let t = thumbs.images[key] { Image(decorative: t, scale: 2).transition(.opacity) } else { Color(Texture.ground(state.s.boardTone)) }
                }
                .frame(width: Thumbs.size.width, height: Thumbs.size.height).clipShape(shape)
                .overlay(shape.strokeBorder(Tone.text.opacity(here ? 0.95 : 0.2), lineWidth: here ? 2 : 1))
                Text("\(i + 1)").font(.mashi(10.5)).monospacedDigit().foregroundStyle(here ? Tone.text : Tone.soft)
            }.frame(width: Self.cell).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(held == key ? 1.04 : 1)
        .offset(x: held == key ? by : 0).zIndex(held == key ? 1 : 0)
        .highPriorityGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { v in
            held = key; by = v.translation.width
        }.onEnded { v in
            Conductor.shared.movePage(i, to: Self.landing(i, v.translation.width, state.order.count))
            held = nil; by = 0
        })
        .contextMenu { Button("Delete page") { Conductor.shared.openPage(i); Conductor.shared.perform(.pageDrop) } }
        .animation(.easeOut(duration: 0.16), value: held)
        .named("Page \(i + 1). Drag to move it.").accessibilityLabel("Page \(i + 1)")
    }
}

extension Conductor {
    func toggleTray() { state.tray.toggle(); placeTray() }
    func placeTray() {
        guard state.tray, state.drawing, state.boardOn, !picking, let o = boardSheet, let s = NSScreen.screens.first(where: { Overlay.id($0) == o.id }) else {
            if state.tray, !picking { state.tray = false }
            if let p = tray { tray = nil; p.ignoresMouseEvents = true; p.glide(to: p.frame.offsetBy(dx: 0, dy: -10), alpha: 0, 0.14) { p.orderOut(nil) } }
            return
        }
        refreshThumbs()
        let isNew = tray == nil, p = tray ?? QuietPanel(frame: .zero, level: .strip)
        let v = s.free, w = min(v.width - 180, CGFloat(state.pageCount) * PageTray.cell + 64)
        var f = NSRect(x: (v.midX - w / 2).rounded(), y: v.minY + 54, width: w.rounded(), height: PageTray.height)
        if o.pane != nil {      // under the small window, or over it where there is no room
            let b = o.panel.frame
            f.origin.x = min(v.maxX - f.width - 8, max(v.minX + 64, b.midX - f.width / 2)).rounded()
            f.origin.y = b.minY - f.height - 8 >= v.minY ? b.minY - f.height - 8 : min(b.maxY + 8, v.maxY - f.height)
        }
        if isNew {
            p.contentView = FirstClickHost(rootView: PageTray(thumbs: thumbs).environmentObject(state))
            p.hasShadow = true; p.alphaValue = 0; tray = p
            p.setFrame(f.offsetBy(dx: 0, dy: -12), display: true); p.orderFrontRegardless(); p.glide(to: f, alpha: 1, 0.2)
        } else if p.frame != f { p.glide(to: f, alpha: 1, 0.18) }
    }
    func refreshThumbs() {
        guard state.tray, let o = boardSheet, let s = pages[o.name] else { return }
        thumbs.refresh(s.boards, o.pageSize, state.s.boardTone, state.s.boardPattern)
    }
    /// A moment after the last change, so drawing never waits for it.
    func thumbsSoon() {
        guard state.tray else { return }
        thumbing?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.refreshThumbs() }
        thumbing = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }

    // MARK: A drawing for each app

    func watchApps() {
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.processIdentifier != getpid() else { return }
            self?.came(forward: a.bundleIdentifier ?? a.localizedName)
        }
        if let a = NSWorkspace.shared.frontmostApplication, a.processIdentifier != getpid() { front = a.bundleIdentifier ?? a.localizedName }
    }
    func came(forward app: String?) {
        let other = front != app
        front = app; dress()
        // Going to another app with the keyboard frees the keys just as clicking in it does.
        if other { freeKeys() }
    }
    /// Puts the right drawing over your apps: this app's own, or the one they all share.
    func dress() {
        // A stroke in progress is finished on the page it was started on.
        guard !sheets.contains(where: { $0.canvas.isDrawing }) else { undressed = true; return }
        undressed = false
        let app = state.s.perApp ? front : nil
        var changed = false
        for o in overlays {
            guard var s = pages[o.name] else { continue }
            let want: Page
            if let app { want = s.apps[app] ?? Page(); s.apps[app] = want; pages[o.name] = s } else { want = s.glass }
            guard o.glass !== want else { continue }
            o.wear(want, shown: !state.boardFull); changed = true
        }
        if changed { syncHistory(); saveSoon() }
    }
}
