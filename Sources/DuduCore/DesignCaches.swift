import Foundation

/// One design app's regenerable cache locations. Only paths known to be safe to empty belong here;
/// guessing a path risks deleting someone's work.
public struct CacheRule: Identifiable, Hashable, Sendable {
    public let id: String
    public let appName: String
    public let symbol: String
    public let note: String
    /// Glob patterns relative to the home folder. Matching folders are emptied, not removed.
    public let patterns: [String]
    /// The rule is locked while any running app's bundle ID starts with one of these.
    public let bundleIDPrefixes: [String]
}

public struct CacheTarget: Identifiable, Sendable {
    public var id: String { rule.id }
    public let rule: CacheRule
    public let folders: [URL]
    public let bytes: Int64
}

public enum DesignCaches {
    private static let electronCaches = ["Cache", "Code Cache", "GPUCache", "DawnWebGPUCache", "DawnGraphiteCache"]

    public static let rules: [CacheRule] = [
        CacheRule(
            id: "adobe-media", appName: "Adobe 미디어 캐시", symbol: "film",
            note: "프리미어·애프터이펙트·오디션이 영상과 오디오를 빠르게 읽으려고 만드는 파일",
            patterns: [
                "Library/Application Support/Adobe/Common/Media Cache Files",
                "Library/Application Support/Adobe/Common/Media Cache",
                "Library/Application Support/Adobe/Common/Peak Files",
            ],
            bundleIDPrefixes: ["com.adobe."]),
        CacheRule(
            id: "adobe-apps", appName: "Adobe 앱 캐시", symbol: "paintbrush",
            note: "애프터이펙트 디스크 캐시, 포토샵·일러스트레이터 캐시, Camera Raw 캐시",
            patterns: ["Library/Caches/Adobe", "Library/Caches/com.adobe.*", "Library/Caches/Adobe Camera Raw*"],
            bundleIDPrefixes: ["com.adobe."]),
        CacheRule(
            id: "figma", appName: "Figma", symbol: "square.on.circle",
            note: "데스크톱 앱의 웹 캐시. 디자인 파일은 클라우드에 있어서 영향 없어요",
            patterns: ["Library/Caches/com.figma.Desktop"]
                + electronCaches.map { "Library/Application Support/Figma/DesktopProfile/*/\($0)" },
            bundleIDPrefixes: ["com.figma."]),
        CacheRule(
            id: "sketch", appName: "Sketch", symbol: "pencil.and.outline",
            note: "미리 보기와 렌더링 캐시",
            patterns: ["Library/Caches/com.bohemiancoding.sketch3"],
            bundleIDPrefixes: ["com.bohemiancoding.sketch3"]),
        CacheRule(
            id: "xmind", appName: "Xmind", symbol: "point.3.connected.trianglepath.dotted",
            note: "앱 화면 캐시만 정리해요. 마인드맵 문서는 건드리지 않아요",
            patterns: electronCaches.map { "Library/Application Support/Xmind/Electron v3/\($0)" },
            bundleIDPrefixes: ["net.xmind."]),
    ]

    /// Expands a home-relative glob into existing directories.
    public static func expand(_ pattern: String, home: URL = FileOps.home) -> [URL] {
        let absolute = home.appendingPathComponent(pattern).path
        var result = glob_t()
        defer { globfree(&result) }
        guard glob(absolute, 0, nil, &result) == 0 else { return [] }
        return (0..<Int(result.gl_pathc)).compactMap { index in
            guard let cPath = result.gl_pathv[index] else { return nil }
            var isDirectory: ObjCBool = false
            let path = String(cString: cPath)
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
            return URL(fileURLWithPath: path)
        }
    }

    public static func measure(_ rule: CacheRule, home: URL = FileOps.home) -> CacheTarget {
        let folders = rule.patterns.flatMap { expand($0, home: home) }
        return CacheTarget(rule: rule, folders: folders, bytes: folders.reduce(0) { $0 + FileOps.size(of: $1) })
    }

    public static func isLocked(_ rule: CacheRule, runningBundleIDs: [String]) -> Bool {
        runningBundleIDs.contains { id in rule.bundleIDPrefixes.contains { id.hasPrefix($0) } }
    }

    /// Permanently deletes the contents of each cache folder, keeping the folders themselves.
    /// Returns the names of items that could not be removed.
    public static func empty(_ target: CacheTarget) -> [String] {
        var failed: [String] = []
        for folder in target.folders {
            let children = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for child in children {
                do {
                    try FileManager.default.removeItem(at: child)
                } catch {
                    failed.append(child.lastPathComponent)
                }
            }
        }
        return failed
    }
}
