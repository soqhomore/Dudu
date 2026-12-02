import Foundation

public enum SizeParser {
    private static let units: [String: Double] = [
        "B": 1, "KB": 1024, "MB": 1024 * 1024, "GB": 1024 * 1024 * 1024, "TB": 1024 * 1024 * 1024 * 1024,
    ]
    private static let pattern = try! NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s?(TB|GB|MB|KB|B)\b"#)

    /// Parses one size token such as "21.7MB" or "0B".
    public static func bytes(_ text: String) -> Int64? {
        lastSize(in: text)
    }

    /// Returns the last size mentioned in a line, which is where Mole puts the item total.
    public static func lastSize(in text: String) -> Int64? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = pattern.matches(in: text, range: range).last,
              let numberRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let number = Double(text[numberRange]),
              let multiplier = units[String(text[unitRange])]
        else { return nil }
        return Int64((number * multiplier).rounded())
    }
}

public struct CleanItem: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public let section: String
    public let name: String
    public let detail: String
    public let bytes: Int64?
    public let skipped: Bool
}

public struct CleanReport: Sendable {
    public var items: [CleanItem] = []
    public var summary: String = ""
    public var potentialBytes: Int64?

    public var cleanableItems: [CleanItem] { items.filter { !$0.skipped } }
    public var skippedItems: [CleanItem] { items.filter(\.skipped) }
}

public enum CleanParser {
    private static let itemMarkers: [Character: Bool] = ["○": false, "✓": false, "◎": true]

    public static func parse(_ output: String) -> CleanReport {
        var report = CleanReport()
        var section = ""
        for rawLine in stripANSI(output).split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("➤") {
                section = line.dropFirst().trimmingCharacters(in: .whitespaces)
                continue
            }
            if line.hasPrefix("Potential space:") || line.hasPrefix("Removed:") {
                report.summary = line
                report.potentialBytes = SizeParser.lastSize(in: line.components(separatedBy: "·").first ?? line)
                continue
            }
            guard let marker = line.first, let skipped = itemMarkers[marker] else { continue }
            let body = line.dropFirst().trimmingCharacters(in: .whitespaces)
            if body.hasPrefix("Nothing to clean") { continue }
            let (name, detail) = splitNameAndDetail(body)
            report.items.append(CleanItem(
                section: section, name: name, detail: detail,
                bytes: skipped ? nil : SizeParser.lastSize(in: detail),
                skipped: skipped || detail.contains("skipped")))
        }
        return report
    }

    private static func splitNameAndDetail(_ body: String) -> (String, String) {
        for separator in [" · ", ", "] {
            if let range = body.range(of: separator) {
                return (String(body[..<range.lowerBound]), String(body[range.upperBound...]))
            }
        }
        return (body, "")
    }

    static func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(of: #"\x1B\[[0-9;?]*[A-Za-z]"#, with: "", options: .regularExpression)
    }
}

public struct DiskEntry: Identifiable, Hashable, Decodable, Sendable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let size: Int64
    public let isDir: Bool

    enum CodingKeys: String, CodingKey {
        case name, path, size
        case isDir = "is_dir"
    }
}

public enum AnalyzeParser {
    private struct Response: Decodable { let entries: [DiskEntry]? }

    public static func parse(_ data: Data) throws -> [DiskEntry] {
        // Mole may print notices before the JSON body; start decoding at the first brace.
        let start = data.firstIndex(of: UInt8(ascii: "{")) ?? data.startIndex
        let entries = try JSONDecoder().decode(Response.self, from: data[start...]).entries ?? []
        return entries.sorted { $0.size > $1.size }
    }
}

public struct InstallerFile: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let size: Int64
    public let modified: Date

    public var name: String { url.lastPathComponent }
    public var kind: String { url.pathExtension.lowercased() }
}

public enum InstallerScanner {
    public static let extensions: Set<String> = ["dmg", "pkg", "mpkg", "exe", "msi", "iso"]

    public static func scan(root: URL) throws -> [InstallerFile] {
        // Touch the folder first so a permission problem surfaces as an error instead of an empty list.
        _ = try FileManager.default.contentsOfDirectory(atPath: root.path)
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }

        var files: [InstallerFile] = []
        for case let url as URL in enumerator where extensions.contains(url.pathExtension.lowercased()) {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            // .pkg can be a bundle directory; size those by walking their contents.
            let size = values.isRegularFile == true ? Int64(values.fileSize ?? 0) : directorySize(url)
            files.append(InstallerFile(url: url, size: size, modified: values.contentModificationDate ?? .distantPast))
        }
        return files.sorted { $0.size > $1.size }
    }

    private static func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}

public struct VolumeUsage: Sendable {
    public let total: Int64
    public let available: Int64
    public var used: Int64 { total - available }
    public var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    /// Reads the data volume, counting purgeable space as available the way Finder does.
    public static func current() -> VolumeUsage? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ]), let total = values.volumeTotalCapacity,
            let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return VolumeUsage(total: Int64(total), available: available)
    }
}

public extension Int64 {
    var formattedBytes: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .binary)
    }
}
