import Foundation

/// Up to 1.5 the app was called Margin. Whoever used it then finds their drawings and settings here too.
/// Everything is copied, never moved, so the old version would still find its own.
enum Before {
    static func folder(in support: URL, files: FileManager = .default) -> URL {
        let now = support.appendingPathComponent("Mashi", isDirectory: true), old = support.appendingPathComponent("Margin", isDirectory: true)
        guard !files.fileExists(atPath: now.path), files.fileExists(atPath: old.path) else { return now }
        // Copied beside it first, so that a copy cut short is never taken for the whole
        let half = support.appendingPathComponent("Mashi.copying-\(getpid())", isDirectory: true)
        do { try files.copyItem(at: old, to: half); try files.moveItem(at: half, to: now); return now }
        catch { try? files.removeItem(at: half); return files.fileExists(atPath: now.path) ? now : old }
    }
    static func settings(_ key: String, from name: String = "local.margin.draw") -> Data? { UserDefaults(suiteName: name)?.data(forKey: key) }
}
