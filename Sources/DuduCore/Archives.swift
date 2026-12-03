import Foundation

public struct ZipEntry: Hashable, Sendable {
    public let path: String
    public let size: UInt64
}

public enum ZipReader {
    private static let endSignature: UInt32 = 0x0605_4B50
    private static let centralSignature: UInt32 = 0x0201_4B50
    private static let maxEndRecordSearch = 22 + 65_535
    /// Real central directories are a few hundred bytes per file; anything larger is corrupt or hostile,
    /// and trusting it would read gigabytes into memory.
    static let maxDirectorySize: UInt64 = 64 * 1024 * 1024

    /// Lists the files in a zip by reading its central directory.
    /// Returns nil for anything this reader can't vouch for (ZIP64, corrupt, unsafe or undecodable names),
    /// so callers treat the archive as "no match" rather than guessing.
    public static func entries(of url: URL) -> [ZipEntry]? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let fileSize = try? handle.seekToEnd(), fileSize >= 22 else { return nil }

        let tailLength = min(UInt64(maxEndRecordSearch), fileSize)
        guard (try? handle.seek(toOffset: fileSize - tailLength)) != nil,
              let tail = try? handle.read(upToCount: Int(tailLength)),
              let endIndex = lastIndex(of: endSignature, in: tail)
        else { return nil }

        let totalEntries = tail.uint16(at: endIndex + 10)
        let directorySize = UInt64(tail.uint32(at: endIndex + 12))
        let directoryOffset = UInt64(tail.uint32(at: endIndex + 16))
        guard totalEntries != 0xFFFF, directoryOffset != 0xFFFF_FFFF,
              directorySize <= maxDirectorySize, directoryOffset + directorySize <= fileSize,
              (try? handle.seek(toOffset: directoryOffset)) != nil,
              let directory = try? handle.read(upToCount: Int(directorySize)),
              directory.count == Int(directorySize)
        else { return nil }

        return parseCentralDirectory(directory, expectedCount: Int(totalEntries))
    }

    static func parseCentralDirectory(_ data: Data, expectedCount: Int) -> [ZipEntry]? {
        var entries: [ZipEntry] = []
        var offset = 0
        for _ in 0..<expectedCount {
            guard offset + 46 <= data.count, data.uint32(at: offset) == centralSignature else { return nil }
            let flags = data.uint16(at: offset + 8)
            let size = data.uint32(at: offset + 24)
            let nameLength = Int(data.uint16(at: offset + 28))
            let extraLength = Int(data.uint16(at: offset + 30))
            let commentLength = Int(data.uint16(at: offset + 32))
            let nameStart = offset + 46
            guard size != 0xFFFF_FFFF, nameStart + nameLength <= data.count,
                  let name = decodeName(data.subdata(in: nameStart..<nameStart + nameLength), utf8Flag: flags & 0x0800 != 0),
                  isSafe(name)
            else { return nil }
            if !isNoise(name) {
                entries.append(ZipEntry(path: name, size: UInt64(size)))
            }
            offset = nameStart + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func decodeName(_ bytes: Data, utf8Flag: Bool) -> String? {
        if let utf8 = String(data: bytes, encoding: .utf8) { return utf8 }
        if utf8Flag { return nil }
        // Zips made on Korean Windows store names in CP949.
        let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        return String(data: bytes, encoding: cp949)
    }

    private static func isSafe(_ name: String) -> Bool {
        !name.hasPrefix("/") && !name.split(separator: "/").contains("..")
    }

    /// Directories and macOS metadata that never correspond to a user's original file.
    private static func isNoise(_ name: String) -> Bool {
        let last = (name as NSString).lastPathComponent
        return name.hasSuffix("/") || name.hasPrefix("__MACOSX/") || last == ".DS_Store" || last.hasPrefix("._")
    }

    private static func lastIndex(of signature: UInt32, in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        for index in stride(from: data.count - 22, through: 0, by: -1) where data.uint32(at: index) == signature {
            return index
        }
        return nil
    }
}

private extension Data {
    func uint16(at offset: Int) -> UInt16 {
        let base = startIndex + offset
        return UInt16(self[base]) | UInt16(self[base + 1]) << 8
    }

    func uint32(at offset: Int) -> UInt32 {
        let base = startIndex + offset
        return (0..<4).reduce(UInt32(0)) { $0 | UInt32(self[base + $1]) << (8 * UInt32($1)) }
    }
}

public struct ArchiveMatch: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let size: Int64
    public let modified: Date
    public let originalFolder: URL
    public let fileCount: Int

    public var name: String { url.lastPathComponent }
}

public enum ArchiveMatcher {
    public static func defaultRoots() -> [URL] {
        ["Desktop", "Downloads", "Documents"].map { FileOps.home.appendingPathComponent($0) }
    }

    /// The folder holding every file of the zip at the same relative path and size, if any.
    public static func originalFolder(for zip: URL, entries: [ZipEntry]) -> URL? {
        guard !entries.isEmpty else { return nil }
        let parent = zip.deletingLastPathComponent()
        let candidates = [parent.appendingPathComponent(zip.deletingPathExtension().lastPathComponent), parent]
        return candidates.first { root in
            entries.allSatisfy { entry in
                let file = root.appendingPathComponent(entry.path)
                guard file.standardizedFileURL != zip.standardizedFileURL,
                      let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      values.isRegularFile == true
                else { return false }
                return UInt64(values.fileSize ?? -1) == entry.size
            }
        }
    }

    public static func scan(roots: [URL] = defaultRoots()) -> [ArchiveMatch] {
        var matches: [ArchiveMatch] = []
        FileOps.regularFiles(under: roots, keys: [.fileSizeKey, .contentModificationDateKey]) { url, values in
            guard url.pathExtension.lowercased() == "zip",
                  let entries = ZipReader.entries(of: url),
                  let original = originalFolder(for: url, entries: entries)
            else { return }
            matches.append(ArchiveMatch(
                url: url, size: Int64(values.fileSize ?? 0), modified: values.contentModificationDate ?? .distantPast,
                originalFolder: original, fileCount: entries.count))
        }
        return matches.sorted { $0.size > $1.size }
    }
}
