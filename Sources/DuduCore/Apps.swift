import Foundation

public struct InstalledApp: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let bundleID: String

    public init(url: URL, name: String, bundleID: String) {
        self.url = url
        self.name = name
        self.bundleID = bundleID
    }

    /// Reads a bundle's identity, or nil when it has no bundle ID to match leftovers by.
    public init?(url: URL) {
        guard let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any],
              let bundleID = info["CFBundleIdentifier"] as? String, !bundleID.isEmpty
        else { return nil }
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        self.init(url: url, name: name, bundleID: bundleID)
    }
}

public enum AppInventory {
    public static func defaultRoots() -> [URL] {
        [URL(fileURLWithPath: "/Applications"), FileOps.home.appendingPathComponent("Applications")]
    }

    /// Apps the user may remove: never Apple's own, never this app, never Steam-managed games.
    public static func isRemovable(_ app: InstalledApp, ownBundleID: String? = Bundle.main.bundleIdentifier) -> Bool {
        !app.bundleID.hasPrefix("com.apple.") && app.bundleID != ownBundleID
            && !app.url.path.contains("/Steam/") && !app.url.path.hasPrefix("/System/")
    }

    public static func scan(roots: [URL] = defaultRoots()) -> [InstalledApp] {
        var apps: [InstalledApp] = []
        var seen = Set<String>()
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            else { continue }
            for case let url as URL in enumerator where url.pathExtension == "app" {
                enumerator.skipDescendants()
                guard seen.insert(url.resolvingSymlinksInPath().path).inserted, let app = InstalledApp(url: url) else { continue }
                apps.append(app)
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Names of every installed app, including ones without a bundle ID (Steam shortcuts),
    /// plus Steam game folders, so their data is never mistaken for an uninstalled app's.
    public static func installedNames(roots: [URL] = defaultRoots(), library: URL = LeftoverFinder.library) -> Set<String> {
        var names = Set<String>()
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            else { continue }
            for case let url as URL in enumerator where url.pathExtension == "app" {
                enumerator.skipDescendants()
                names.insert(url.deletingPathExtension().lastPathComponent)
            }
        }
        let steamGames = library.appendingPathComponent("Application Support/Steam/steamapps/common")
        names.formUnion((try? FileManager.default.contentsOfDirectory(atPath: steamGames.path)) ?? [])
        return names
    }
}

public enum LeftoverKind: Int, CaseIterable, Comparable, Sendable {
    case cache, settings, background, userData

    public var title: String {
        switch self {
        case .cache: "캐시·로그"
        case .settings: "설정"
        case .background: "백그라운드 실행 항목"
        case .userData: "앱 데이터"
        }
    }

    public var note: String {
        switch self {
        case .cache: "다시 만들어지는 파일이에요"
        case .settings: "앱을 다시 설치하면 처음 상태로 시작해요"
        case .background: "앱이 없으면 쓸모없는 자동 실행 설정이에요"
        case .userData: "이 앱으로 만든 파일이 들어 있을 수 있어요. 확인하고 고르세요"
        }
    }

    /// User data is opt-in; everything else is safe to remove with the app.
    public var selectedByDefault: Bool { self != .userData }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct Leftover: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let kind: LeftoverKind
    public let size: Int64
}

public enum LeftoverFinder {
    private enum Match { case bundleID, bundleIDOrName, preference, prefixedFile, groupContainer }

    private struct Location {
        let path: String
        let kind: LeftoverKind
        let match: Match
    }

    private static let locations: [Location] = [
        Location(path: "Caches", kind: .cache, match: .bundleIDOrName),
        Location(path: "Logs", kind: .cache, match: .bundleIDOrName),
        Location(path: "HTTPStorages", kind: .cache, match: .bundleID),
        Location(path: "WebKit", kind: .cache, match: .bundleID),
        Location(path: "Preferences", kind: .settings, match: .preference),
        Location(path: "Preferences/ByHost", kind: .settings, match: .preference),
        Location(path: "Saved Application State", kind: .settings, match: .bundleID),
        Location(path: "Cookies", kind: .settings, match: .bundleID),
        Location(path: "LaunchAgents", kind: .background, match: .prefixedFile),
        Location(path: "Application Support", kind: .userData, match: .bundleIDOrName),
        Location(path: "Containers", kind: .userData, match: .bundleID),
        Location(path: "Application Scripts", kind: .userData, match: .bundleID),
        Location(path: "Group Containers", kind: .userData, match: .groupContainer),
    ]

    private static let strippedExtensions = ["plist", "savedState", "binarycookies"]

    public static var library: URL { FileOps.home.appendingPathComponent("Library") }

    /// Files an app leaves in ~/Library, matched by bundle ID (and by exact name where apps commonly use it).
    public static func leftovers(for app: InstalledApp, library: URL = library) -> [Leftover] {
        var found: [Leftover] = []
        for location in locations {
            for entry in entries(in: library.appendingPathComponent(location.path))
            where matches(entry.lastPathComponent, app: app, style: location.match) {
                found.append(Leftover(url: entry, kind: location.kind, size: FileOps.size(of: entry)))
            }
        }
        return found.sorted { ($0.kind, $1.size) < ($1.kind, $0.size) }
    }

    private static func matches(_ rawName: String, app: InstalledApp, style: Match) -> Bool {
        let id = app.bundleID.lowercased()
        let name = baseName(rawName).lowercased()
        switch style {
        case .bundleID:
            return name == id || name.hasPrefix(id + ".")
        case .bundleIDOrName:
            return name == id || name.hasPrefix(id + ".") || rawName.precomposedStringWithCanonicalMapping.lowercased()
                == app.name.precomposedStringWithCanonicalMapping.lowercased()
        case .preference:
            // com.foo.App.plist, com.foo.App.helper.plist, ByHost/com.foo.App.<host-uuid>.plist
            return name == id || name.hasPrefix(id + ".")
        case .prefixedFile:
            return name == id || name.hasPrefix(id + ".")
        case .groupContainer:
            return name.hasSuffix("." + id) || name == "group." + id
        }
    }

    private static func baseName(_ name: String) -> String {
        let ext = (name as NSString).pathExtension
        return strippedExtensions.contains(ext) ? (name as NSString).deletingPathExtension : name
    }

    private static func entries(in folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    }

    // MARK: Leftovers of apps that are already gone

    public struct OrphanGroup: Identifiable, Hashable, Sendable {
        public var id: String { bundleID }
        public let bundleID: String
        public let items: [Leftover]
        public var size: Int64 { items.reduce(0) { $0 + $1.size } }
        public var lastModified: Date {
            items.compactMap { try? $0.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max() ?? .distantPast
        }
    }

    /// Extracts a reverse-DNS bundle ID from a ~/Library entry name, or nil when the name isn't one.
    /// Handles `.plist`/`.savedState` suffixes, ByHost host IDs, and group-container prefixes.
    public static func inferredBundleID(from entryName: String, kind location: String = "") -> String? {
        var parts = baseName(entryName).split(separator: ".").map(String.init)
        if location == "Group Containers" {
            if parts.first == "group" { parts.removeFirst() }
            // Team-ID prefixes look like "UBF8T346G9".
            else if let first = parts.first, first.count == 10, first.allSatisfy({ $0.isUppercase || $0.isNumber }) { parts.removeFirst() }
        }
        if location == "Preferences/ByHost", let last = parts.last, last.count >= 12, last.contains("-") || last.allSatisfy(\.isHexDigit) {
            parts.removeLast()
        }
        guard parts.count >= 3, let tld = parts.first, (2...4).contains(tld.count),
              tld.allSatisfy({ $0.isLowercase && $0.isLetter }),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } })
        else { return nil }
        return parts.joined(separator: ".")
    }

    /// Groups ~/Library entries whose bundle ID belongs to no installed app.
    /// Conservative: anything whose vendor (first two parts) still has an installed app is kept,
    /// because vendors share helpers and updaters across their apps.
    public static func orphans(
        installedBundleIDs: Set<String>, installedNames: Set<String> = [], library: URL = library,
        isKnownToSystem: (String) -> Bool = { _ in false }
    ) -> [OrphanGroup] {
        let installed = Set(installedBundleIDs.map { $0.lowercased() })
        let installedVendors = Set(installed.map(vendor))
        let names = Set(installedNames.map(squashed).filter { $0.count >= 4 })
        var grouped: [String: [Leftover]] = [:]
        var canonical: [String: String] = [:]

        for location in locations {
            for entry in entries(in: library.appendingPathComponent(location.path)) {
                guard let id = inferredBundleID(from: entry.lastPathComponent, kind: location.path) else { continue }
                let key = id.lowercased()
                guard !systemPrefixes.contains(where: key.hasPrefix), !installedVendors.contains(vendor(key)),
                      !installed.contains(where: { key == $0 || key.hasPrefix($0 + ".") || $0.hasPrefix(key + ".") }),
                      !matchesInstalledName(key, names)
                else { continue }
                canonical[key] = canonical[key] ?? id
                grouped[key, default: []].append(Leftover(url: entry, kind: location.kind, size: FileOps.size(of: entry)))
            }
        }
        // Fold extension IDs (com.foo.app.thumbnail) into their app's group (com.foo.app).
        for key in grouped.keys.sorted(by: { $0.count > $1.count }) {
            if let parent = grouped.keys.filter({ key.hasPrefix($0 + ".") }).min(by: { $0.count < $1.count }) {
                grouped[parent, default: []] += grouped.removeValue(forKey: key) ?? []
            }
        }
        return grouped
            .filter { !isKnownToSystem(canonical[$0.key] ?? $0.key) }
            .map { OrphanGroup(bundleID: canonical[$0.key] ?? $0.key, items: $0.value.sorted { $0.kind < $1.kind }) }
            .sorted { $0.size > $1.size }
    }

    /// Bundle ID prefixes owned by macOS itself (Shortcuts was once "Workflow", printing is CUPS).
    private static let systemPrefixes = ["com.apple.", "is.workflow.", "org.cups.", "org.swift."]

    /// "pl.techland.dyinglight" matches an installed "Dying Light"; checks every part after the vendor.
    private static func matchesInstalledName(_ id: String, _ names: Set<String>) -> Bool {
        id.split(separator: ".").dropFirst(2).contains { names.contains(squashed(String($0))) }
    }

    private static func squashed(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func vendor(_ id: String) -> String {
        id.split(separator: ".").prefix(2).joined(separator: ".")
    }
}
