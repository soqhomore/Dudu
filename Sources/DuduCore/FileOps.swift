import Foundation

public enum FileOps {
    public static var home: URL { URL(fileURLWithPath: NSHomeDirectory()) }

    /// Allocated size of a file, or of everything under a directory.
    public static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if values.isRegularFile == true {
            return Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let fileValues = try? file.resourceValues(forKeys: keys)
            total += Int64(fileValues?.totalFileAllocatedSize ?? fileValues?.fileSize ?? 0)
        }
        return total
    }

    /// Moves each URL to the Trash, remembering where each one went so it can be put back.
    public static func trash(_ urls: [URL]) -> TrashOutcome {
        var outcome = TrashOutcome()
        for url in urls {
            var resulting: NSURL?
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
                outcome.records.append(TrashRecord(original: url, trashed: (resulting as URL?) ?? url))
            } catch {
                outcome.failed.append(url)
            }
        }
        return outcome
    }

    /// Puts trashed items back where they were. Never overwrites something that now exists there.
    /// Returns the names that could not be restored.
    public static func restore(_ records: [TrashRecord]) -> [String] {
        records.compactMap { record in
            guard !FileManager.default.fileExists(atPath: record.original.path) else { return record.original.lastPathComponent }
            do {
                try FileManager.default.createDirectory(at: record.original.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: record.trashed, to: record.original)
                return nil
            } catch {
                return record.original.lastPathComponent
            }
        }
    }

    /// Walks the given roots (skipping hidden files and bundle contents) and yields regular files.
    public static func regularFiles(under roots: [URL], keys: [URLResourceKey], _ visit: (URL, URLResourceValues) -> Void) {
        var seen = Set<String>()
        let allKeys = Set(keys + [.isRegularFileKey])
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: Array(allKeys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            else { continue }
            for case let url as URL in enumerator {
                guard let values = try? url.resourceValues(forKeys: allKeys), values.isRegularFile == true,
                      seen.insert(url.standardizedFileURL.path).inserted
                else { continue }
                visit(url, values)
            }
        }
    }
}

public struct TrashRecord: Hashable, Sendable {
    public let original: URL
    public let trashed: URL

    public init(original: URL, trashed: URL) {
        self.original = original
        self.trashed = trashed
    }
}

public struct TrashOutcome: Sendable {
    public var records: [TrashRecord] = []
    public var failed: [URL] = []

    public init(records: [TrashRecord] = [], failed: [URL] = []) {
        self.records = records
        self.failed = failed
    }
}
