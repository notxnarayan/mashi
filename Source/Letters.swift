import OSLog
import SwiftUI

// The app's own lettering. Malayalam is round because it was written on palm leaves with an iron pen, which straight
// lines would split. Baloo Chettan 2 draws both scripts with that same round hand. It is carried inside the app,
// so it looks the same on every Mac, whatever is installed there.

enum Letters {
    private static let cuts: [String: CTFontDescriptor] = {
        #if SELFTEST
        let u: URL? = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fonts/BalooChettan2.ttc")
        #else
        let u = Bundle.main.url(forResource: "BalooChettan2", withExtension: "ttc")
        #endif
        guard let u, let all = CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor] else { return [:] }
        return Dictionary(all.compactMap { d in (CTFontDescriptorCopyAttribute(d, kCTFontNameAttribute) as? String).map { ($0, d) } }) { a, _ in a }
    }()
    static var isHere: Bool { cuts.count == 5 }
    /// Said once at launch, or a missing font would only show as slightly different letters.
    static func check() { Logger(subsystem: "io.github.notxnarayan.mashi", category: "letters").notice("own font: \(isHere ? "here" : "MISSING", privacy: .public)") }
    private static var made: [String: Font] = [:]
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        // A step heavier than asked for: thin light letters on black are harder to read.
        let cut = switch weight { case .bold: "Bold"; case .medium, .semibold: "SemiBold"; default: "Medium" }
        let key = cut + "\(size)"
        if let f = made[key] { return f }
        let f = cuts["BalooChettan2-" + cut].map { Font(CTFontCreateWithFontDescriptor($0, size, nil)) } ?? .system(size: size, weight: weight, design: .rounded)
        made[key] = f
        return f
    }
}
extension Font { static func mashi(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { Letters.font(size, weight) } }

/// The name in both scripts, as a signature.
struct Signature: View {
    var body: some View {
        VStack(alignment: .leading, spacing: -5) {
            Text("മഷി").font(.mashi(27, .bold)).foregroundStyle(Tone.text)
            Text("Mashi").font(.mashi(12.5, .medium)).foregroundStyle(Tone.soft)
        }.accessibilityElement(children: .ignore).accessibilityLabel("Mashi")
    }
}
