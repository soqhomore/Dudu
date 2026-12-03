import Foundation

/// Shared between Dudu and its background helper.
public enum HelperSettings {
    public static let suiteName = "io.github.soqhomore.dudu.shared"
    public static let helperBundleID = "io.github.soqhomore.dudu.helper"

    public static let watchUninstallsKey = "watchUninstalls"
    public static let nudgesKey = "nudges"
    private static let lastNudgePrefix = "lastNudge."

    public static var defaults: UserDefaults { UserDefaults(suiteName: suiteName) ?? .standard }

    public static func isOn(_ key: String, in defaults: UserDefaults = defaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    public static func lastSent(in defaults: UserDefaults = defaults) -> [NudgeKind: Date] {
        Dictionary(uniqueKeysWithValues: NudgeKind.allCases.compactMap { kind in
            (defaults.object(forKey: lastNudgePrefix + kind.rawValue) as? Date).map { (kind, $0) }
        })
    }

    public static func markSent(_ kind: NudgeKind, at date: Date, in defaults: UserDefaults = defaults) {
        defaults.set(date, forKey: lastNudgePrefix + kind.rawValue)
    }
}

// MARK: - Uninstall detection

public enum UninstallDetector {
    /// Installed apps keyed by path.
    public static func snapshot(roots: [URL] = AppInventory.defaultRoots()) -> [String: InstalledApp] {
        Dictionary(AppInventory.scan(roots: roots).map { ($0.url.path, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Apps that are really gone: their path disappeared and no app with the same bundle ID exists
    /// anywhere else. Updates (delete then re-create) and moves between folders are not removals,
    /// and neither is a move out of the watched folders (to the Desktop, an external drive), which
    /// `isInstalledElsewhere` catches by asking the system where the app now lives.
    public static func removedApps(
        before: [String: InstalledApp], after: [String: InstalledApp],
        isInstalledElsewhere: (String) -> Bool = { _ in false }
    ) -> [InstalledApp] {
        let remainingIDs = Set(after.values.map(\.bundleID))
        return before
            .filter { after[$0.key] == nil && !remainingIDs.contains($0.value.bundleID) }
            .filter { !isInstalledElsewhere($0.value.bundleID) }
            .map(\.value)
            .filter { AppInventory.isRemovable($0, ownBundleID: nil) }
            .sorted { $0.name < $1.name }
    }

    /// Whether an app at this path still counts as installed: it exists and isn't sitting in a Trash.
    public static func isLiveInstall(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return FileManager.default.fileExists(atPath: path)
            && !path.contains("/.Trash/") && !path.contains("/.Trashes/")
    }

    /// The leftovers the helper may clean without asking about each file: never app data.
    public static func autoCleanable(_ leftovers: [Leftover]) -> [Leftover] {
        leftovers.filter(\.kind.selectedByDefault)
    }
}

// MARK: - Nudges

public enum NudgeKind: String, CaseIterable, Sendable {
    case designCaches, screenshots, installers, lowDisk

    /// The Dudu screen a nudge opens, as the path of a `dudu://pane/...` link.
    public var pane: String {
        switch self {
        case .designCaches: "designCaches"
        case .screenshots: "screenshots"
        case .installers: "installers"
        case .lowDisk: "overview"
        }
    }
}

public struct Nudge: Hashable, Sendable {
    public let kind: NudgeKind
    public let title: String
    public let body: String
}

public struct NudgeInput: Sendable {
    public var designCacheBytes: Int64 = 0
    public var oldScreenshotCount = 0
    public var oldScreenshotBytes: Int64 = 0
    public var installerBytes: Int64 = 0
    public var freeFraction: Double = 1

    public init(designCacheBytes: Int64 = 0, oldScreenshotCount: Int = 0, oldScreenshotBytes: Int64 = 0,
                installerBytes: Int64 = 0, freeFraction: Double = 1) {
        self.designCacheBytes = designCacheBytes
        self.oldScreenshotCount = oldScreenshotCount
        self.oldScreenshotBytes = oldScreenshotBytes
        self.installerBytes = installerBytes
        self.freeFraction = freeFraction
    }
}

public enum NudgePolicy {
    public static let gigabyte: Int64 = 1024 * 1024 * 1024
    public static let designCacheLimit = 2 * gigabyte
    public static let screenshotCountLimit = 50
    public static let screenshotBytesLimit = gigabyte
    public static let installerLimit = gigabyte
    public static let lowDiskFraction = 0.10
    public static let screenshotAgeDays = 30
    public static let cooldown: TimeInterval = 7 * 24 * 60 * 60

    /// Copy is in the mole's voice: "두두!" found something, "두..두.." a gentle heads-up,
    /// "두두두!!" urgent. Numbers always stay so the user can decide at a glance.
    public static func due(_ input: NudgeInput, lastSent: [NudgeKind: Date], now: Date = .now) -> [Nudge] {
        var nudges: [Nudge] = []
        if input.freeFraction < lowDiskFraction {
            nudges.append(Nudge(kind: .lowDisk, title: "두두두!! 공간이 \(Int((input.freeFraction * 100).rounded()))%밖에 안 남았어요",
                                body: "정리할 거리를 같이 찾아봐요"))
        }
        if input.designCacheBytes >= designCacheLimit {
            nudges.append(Nudge(kind: .designCaches, title: "두..두.. 캐시가 \(input.designCacheBytes.formattedBytes) 쌓였어요",
                                body: "지워도 다시 생겨요"))
        }
        if input.oldScreenshotCount >= screenshotCountLimit || input.oldScreenshotBytes >= screenshotBytesLimit {
            nudges.append(Nudge(kind: .screenshots, title: "두..두.. 지난 스크린샷 \(input.oldScreenshotCount)장",
                                body: "\(screenshotAgeDays)일 넘은 것만 \(input.oldScreenshotBytes.formattedBytes)예요"))
        }
        if input.installerBytes >= installerLimit {
            nudges.append(Nudge(kind: .installers, title: "두두! 다 쓴 설치 파일 \(input.installerBytes.formattedBytes)",
                                body: "Downloads에 있어요"))
        }
        return nudges.filter { nudge in
            guard let last = lastSent[nudge.kind] else { return true }
            return now.timeIntervalSince(last) >= cooldown
        }
    }

    /// Measures everything the nudges look at. Slow-ish (walks Downloads and screenshot folders),
    /// so the helper runs it rarely and off the main thread.
    public static func measure(now: Date = .now) -> NudgeInput {
        let cutoff = now.addingTimeInterval(-Double(screenshotAgeDays) * 24 * 60 * 60)
        let oldShots = ScreenshotScanner.scan().filter { $0.created < cutoff }
        let downloads = FileOps.home.appendingPathComponent("Downloads")
        return NudgeInput(
            designCacheBytes: DesignCaches.rules.reduce(0) { $0 + DesignCaches.measure($1).bytes },
            oldScreenshotCount: oldShots.count,
            oldScreenshotBytes: oldShots.reduce(0) { $0 + $1.size },
            installerBytes: ((try? InstallerScanner.scan(root: downloads)) ?? []).reduce(0) { $0 + $1.size },
            freeFraction: VolumeUsage.current().map { 1 - $0.usedFraction } ?? 1)
    }
}
