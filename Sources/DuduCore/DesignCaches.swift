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
    /// Chromium's own caches inside an Electron app's profile. Only these folder names are touched,
    /// never the profile's IndexedDB, Local Storage or anything else an app may keep data in.
    public static let electronCaches = ["Cache", "Code Cache", "GPUCache", "DawnWebGPUCache", "DawnGraphiteCache"]

    private static func electron(_ profile: String) -> [String] {
        electronCaches.map { "Library/Application Support/\(profile)/\($0)" }
    }

    /// CapCut's regenerable media caches. Its Cache folder also holds `cloudDraft` and downloaded
    /// effects, so only thumbnails, waveforms, previews and render caches are listed.
    private static let capCutCaches = [
        "SmartCrop", "image", "VENetworkPlayer", "fontImage", "frameThumbnail", "audioWave",
        "prerender", "segmentPrerenderCache", "RemuxCache", "InterpolationCache", "MotionBlurCache",
    ]

    /// Paths come from each app's documentation and from Homebrew's uninstall ("zap") lists, which
    /// record where apps keep their caches. Apps that aren't installed simply match nothing.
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
            patterns: ["Library/Caches/com.figma.Desktop"] + electron("Figma/DesktopProfile/*"),
            bundleIDPrefixes: ["com.figma."]),
        CacheRule(
            id: "sketch", appName: "Sketch", symbol: "pencil.and.outline",
            note: "미리 보기와 렌더링 캐시",
            patterns: ["Library/Caches/com.bohemiancoding.sketch3"],
            bundleIDPrefixes: ["com.bohemiancoding.sketch3"]),
        CacheRule(
            id: "canva", appName: "Canva", symbol: "paintpalette",
            note: "데스크톱 앱의 웹 캐시. 디자인은 클라우드에 있어요",
            patterns: ["Library/Caches/com.canva.CanvaDesktop"] + electron("Canva"),
            bundleIDPrefixes: ["com.canva.CanvaDesktop"]),
        CacheRule(
            id: "affinity", appName: "Affinity", symbol: "triangle",
            note: "미리 보기 캐시만 정리해요. 자동 저장과 백업은 건드리지 않아요",
            patterns: [
                "Library/Caches/com.seriflabs.*", "Library/Caches/com.canva.affinity*",
                "Library/Containers/com.seriflabs.affinity*/Data/Library/Caches",
                "Library/Containers/com.canva.affinity*/Data/Library/Caches",
                "Library/Application Support/Affinity/NSDataCache",
            ],
            bundleIDPrefixes: ["com.seriflabs.", "com.canva.affinity"]),
        CacheRule(
            id: "pixelmator", appName: "Pixelmator Pro", symbol: "wand.and.stars",
            note: "미리 보기와 효과 캐시",
            patterns: ["Library/Containers/com.pixelmatorteam.pixelmator.x/Data/Library/Caches"],
            bundleIDPrefixes: ["com.pixelmatorteam."]),
        CacheRule(
            id: "blender", appName: "Blender", symbol: "cube",
            note: "앱 캐시만 정리해요. .blend 파일과 설정은 그대로예요",
            patterns: ["Library/Caches/Blender", "Library/Caches/org.blenderfoundation.blender"],
            bundleIDPrefixes: ["org.blenderfoundation."]),
        CacheRule(
            id: "cinema4d", appName: "Cinema 4D", symbol: "cube.transparent",
            note: "에셋 브라우저 캐시와 Redshift 셰이더 캐시. 필요하면 다시 받아요",
            patterns: ["Library/Preferences/Maxon/_assetcache", "Library/Caches/net.maxon.*", "Library/Caches/Redshift"],
            bundleIDPrefixes: ["net.maxon.cinema4d"]),
        CacheRule(
            id: "rhino", appName: "Rhino", symbol: "cone",
            note: "미리 보기와 텍스처 캐시",
            patterns: [
                "Library/Caches/com.mcneel.rhinoceros*",
                "Library/Application Support/McNeel/Rhinoceros/*/Preview$Cache$",
                "Library/Application Support/McNeel/Rhinoceros/*/Texture$Cache$",
            ],
            bundleIDPrefixes: ["com.mcneel.rhinoceros"]),
        CacheRule(
            id: "touchdesigner", appName: "TouchDesigner", symbol: "point.3.filled.connected.trianglepath.dotted",
            note: "글꼴 캐시",
            patterns: ["Library/Caches/ca.derivative.TouchDesigner", "Library/Application Support/Derivative/TouchDesigner*/FontCache"],
            bundleIDPrefixes: ["ca.derivative."]),
        CacheRule(
            id: "cura", appName: "UltiMaker Cura", symbol: "printer",
            note: "슬라이싱 캐시. 프린터 설정은 그대로예요",
            patterns: ["Library/Caches/Ultimaker B.V.", "Library/Application Support/cura/*/cache"],
            bundleIDPrefixes: ["nl.ultimaker.cura"]),
        CacheRule(
            id: "davinci", appName: "DaVinci Resolve", symbol: "slider.horizontal.3",
            note: "렌더 캐시(CacheClip). 다시 재생하면 새로 만들어져요",
            patterns: ["Library/Caches/com.blackmagic-design.DaVinciResolve*", "Movies/CacheClip"],
            bundleIDPrefixes: ["com.blackmagic-design."]),
        CacheRule(
            id: "finalcut", appName: "Final Cut Pro", symbol: "film.stack",
            note: "앱 캐시만 정리해요. 라이브러리 안의 렌더 파일은 건드리지 않아요",
            patterns: ["Library/Caches/com.apple.FinalCut"],
            bundleIDPrefixes: ["com.apple.FinalCut"]),
        CacheRule(
            id: "capcut", appName: "CapCut", symbol: "scissors",
            note: "썸네일·파형·미리 보기 캐시. 프로젝트와 받은 효과는 그대로예요",
            patterns: ["Library/Caches/com.lemon.lvoverseas"]
                + capCutCaches.map { "Movies/CapCut/User Data/Cache/\($0)" }
                + capCutCaches.map { "Library/Containers/com.lemon.lvoverseas/Data/Movies/CapCut/User Data/Cache/\($0)" },
            bundleIDPrefixes: ["com.lemon.lvoverseas"]),
        CacheRule(
            id: "spline", appName: "Spline", symbol: "scribble.variable",
            note: "데스크톱 앱의 웹 캐시. 장면은 클라우드에 있어요",
            patterns: ["Library/Caches/com.design.spline"] + electron("Spline"),
            bundleIDPrefixes: ["com.design.spline"]),
        CacheRule(
            id: "framer", appName: "Framer", symbol: "rectangle.on.rectangle",
            note: "데스크톱 앱의 웹 캐시. 프로젝트는 클라우드에 있어요",
            patterns: ["Library/Caches/com.framer.electron"] + electron("Framer"),
            bundleIDPrefixes: ["com.framer."]),
        CacheRule(
            id: "principle", appName: "Principle", symbol: "play.rectangle",
            note: "미리 보기 캐시",
            patterns: ["Library/Caches/com.danielhooper.principle"],
            bundleIDPrefixes: ["com.danielhooper.principle"]),
        CacheRule(
            id: "zeplin", appName: "Zeplin", symbol: "ruler",
            note: "데스크톱 앱의 웹 캐시",
            patterns: ["Library/Caches/io.zeplin.osx"] + electron("Zeplin"),
            bundleIDPrefixes: ["io.zeplin."]),
        CacheRule(
            id: "miro", appName: "Miro", symbol: "rectangle.3.group",
            note: "데스크톱 앱의 웹 캐시. 보드는 클라우드에 있어요",
            patterns: ["Library/Caches/com.electron.realtimeboard"] + electron("RealtimeBoard"),
            bundleIDPrefixes: ["com.electron.realtimeboard"]),
        CacheRule(
            id: "notion", appName: "Notion", symbol: "doc.text",
            note: "데스크톱 앱의 웹 캐시. 오프라인 페이지는 건드리지 않아요",
            patterns: ["Library/Caches/notion.id*"] + electron("Notion") + electron("Notion/Partitions/*"),
            bundleIDPrefixes: ["notion.id"]),
    ]

    /// Expands a home-relative glob into existing directories. Symbolic links are skipped: emptying
    /// one would delete the contents of wherever it points (an external drive, a project folder).
    public static func expand(_ pattern: String, home: URL = FileOps.home) -> [URL] {
        let absolute = home.appendingPathComponent(pattern).path
        var result = glob_t()
        defer { globfree(&result) }
        guard glob(absolute, 0, nil, &result) == 0 else { return [] }
        return (0..<Int(result.gl_pathc)).compactMap { index in
            guard let cPath = result.gl_pathv[index] else { return nil }
            let url = URL(fileURLWithPath: String(cString: cPath))
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true
            else { return nil }
            return url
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
