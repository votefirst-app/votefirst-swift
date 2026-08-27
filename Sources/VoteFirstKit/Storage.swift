import Foundation

/// Where this package keeps the files it owns: application support rather than user defaults, which is a required reason API.
public enum VoteFirstStorage {
    public static func directory(project: String) -> URL? {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ) else { return nil }

        let directory = base
            .appendingPathComponent("VoteFirst", isDirectory: true)
            .appendingPathComponent(safe(project), isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return directory
    }

    /// The SDK's own HTTP cache in its own directory, or it and the host app's default cache evict each other.
    public static func cacheDirectory() -> URL? {
        guard let base = try? FileManager.default.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return nil }

        let directory = base.appendingPathComponent("VoteFirst", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func safe(_ project: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = String(project.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        return cleaned.isEmpty ? "project" : cleaned
    }
}
