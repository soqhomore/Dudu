import Foundation

public struct ScreenshotFile: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let size: Int64
    public let created: Date

    public var name: String { url.lastPathComponent }
    public var isVideo: Bool { ScreenshotScanner.videoExtensions.contains(url.pathExtension.lowercased()) }
}

public enum ScreenshotScanner {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "gif", "pdf"]
    static let videoExtensions: Set<String> = ["mov", "mp4"]
    static let namePrefixes = ["스크린샷", "Screenshot", "Screen Shot", "화면 기록", "Screen Recording"]
    private static let captureAttribute = "com.apple.metadata:kMDItemIsScreenCapture"

    /// Where macOS currently saves screenshots (System Settings or `defaults` override), else the Desktop.
    public static func saveLocation() -> URL {
        screencaptureFolder(forKey: "location") ?? FileOps.home.appendingPathComponent("Desktop")
    }

    /// The save location used before the last change, which macOS remembers as `location-last`.
    public static func previousSaveLocation() -> URL? {
        screencaptureFolder(forKey: "location-last")
    }

    private static func screencaptureFolder(forKey key: String) -> URL? {
        guard let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: key), !raw.isEmpty else { return nil }
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
    }

    /// Current and previous save locations, the usual user folders, then any folders the user added.
    public static func defaultRoots(extra: [URL] = []) -> [URL] {
        [saveLocation()] + [previousSaveLocation()].compactMap { $0 }
            + ["Desktop", "Downloads", "Documents", "Pictures"].map { FileOps.home.appendingPathComponent($0) }
            + extra
    }

    /// True for files macOS tagged as screen captures, or that still carry a screenshot-style name.
    public static func isScreenCapture(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard imageExtensions.contains(ext) || videoExtensions.contains(ext) else { return false }
        if getxattr(url.path, captureAttribute, nil, 0, 0, 0) >= 0 { return true }
        // Korean names on disk are often decomposed (NFD); compare in composed form.
        let name = url.lastPathComponent.precomposedStringWithCanonicalMapping
        return namePrefixes.contains { name.hasPrefix($0) }
    }

    /// Saves arbitrary folder lists in a single defaults string, one path per line.
    public static func encodeFolders(_ urls: [URL]) -> String {
        urls.map(\.path).joined(separator: "\n")
    }

    public static func decodeFolders(_ stored: String) -> [URL] {
        stored.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
    }

    public static func scan(roots: [URL] = defaultRoots()) -> [ScreenshotFile] {
        var files: [ScreenshotFile] = []
        FileOps.regularFiles(under: roots, keys: [.fileSizeKey, .creationDateKey]) { url, values in
            guard isScreenCapture(url) else { return }
            files.append(ScreenshotFile(url: url, size: Int64(values.fileSize ?? 0), created: values.creationDate ?? .distantPast))
        }
        return files.sorted { $0.created > $1.created }
    }
}
