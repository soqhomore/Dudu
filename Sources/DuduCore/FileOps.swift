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

    /// Moves each URL to the Trash and returns the names that could not be moved.
    public static func trash(_ urls: [URL]) -> [String] {
        urls.compactMap { url in
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                return nil
            } catch {
                return url.lastPathComponent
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
