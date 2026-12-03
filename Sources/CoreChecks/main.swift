import Foundation

// Lightweight assertions: CommandLineTools ships without XCTest.
var failures = 0
func check(_ condition: Bool, _ message: String) {
    if condition { print("✓ \(message)") } else { print("✗ \(message)"); failures += 1 }
}

check(SizeParser.bytes("21.7MB") == 22_754_099, "MB parses")
check(SizeParser.bytes("1.2GB") == 1_288_490_189, "GB parses")
check(SizeParser.bytes("61KB") == 62_464, "KB parses")
check(SizeParser.bytes("0B") == 0, "zero bytes parses")
check(SizeParser.bytes("would clean") == nil, "no size returns nil")
check(SizeParser.lastSize(in: "2188 items, 81.9MB dry") == 85_878_374, "last size in a detail line")

let sample = """
\u{1B}[1;32m➤ User essentials\u{1B}[0m
  ○ User app cache · 53 items, 6.87GB dry
  ◎ Trash · skipped, grant Full Disk Access to your terminal
some unknown banner line

➤ Browsers
  ○ Chrome Service Worker, would clean 5.44GB, 0 protected
  ○ npm cache · would clean
➤ Cloud & Office
  ✓ Nothing to clean

Potential space: 21.54GB · 2929 items
"""
let report = CleanParser.parse(sample)
check(report.items.count == 4, "four items parsed, banner and 'Nothing to clean' ignored (got \(report.items.count))")
check(report.cleanableItems.count == 3, "three cleanable items")
check(report.skippedItems.first?.name == "Trash", "Trash marked skipped")
check(report.items.first?.section == "User essentials", "ANSI stripped from section")
check(report.items.first?.bytes == SizeParser.bytes("6.87GB"), "item bytes from detail")
check(report.items.first(where: { $0.name == "Chrome Service Worker" })?.bytes == SizeParser.bytes("5.44GB"), "comma-separated item parses")
check(report.items.first(where: { $0.name == "npm cache" })?.bytes == nil, "sizeless item has nil bytes")
check(report.potentialBytes == SizeParser.bytes("21.54GB"), "summary total parsed")

let json = Data("""
notice line
{"path":"/x","entries":[{"name":"a","path":"/x/a","size":10,"is_dir":true},{"name":"b","path":"/x/b","size":99,"is_dir":false}]}
""".utf8)
let entries = try AnalyzeParser.parse(json)
check(entries.map(\.name) == ["b", "a"], "analyze entries sorted by size, leading notice skipped")

let temp = FileManager.default.temporaryDirectory.appendingPathComponent("dudu-check-\(UUID())")
try FileManager.default.createDirectory(at: temp.appendingPathComponent("sub"), withIntermediateDirectories: true)
try Data(count: 2048).write(to: temp.appendingPathComponent("sub/App.DMG"))
try Data(count: 10).write(to: temp.appendingPathComponent("notes.txt"))
let installers = try InstallerScanner.scan(root: temp)
check(installers.map(\.name) == ["App.DMG"] && installers.first?.size == 2048, "scanner finds nested installer, case-insensitive")
try FileManager.default.removeItem(at: temp)

do {
    _ = try InstallerScanner.scan(root: URL(fileURLWithPath: "/nonexistent-\(UUID())"))
    check(false, "missing folder throws")
} catch {
    check(true, "missing folder throws")
}

// MARK: v1.1 — design caches, screenshots, archives

func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dudu-\(UUID())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

func write(_ bytes: Int, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(repeating: 7, count: bytes).write(to: url)
}

@discardableResult
func runTool(_ path: String, _ args: [String], in dir: URL) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    process.currentDirectoryURL = dir
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

// Design caches: glob with spaces, emptying keeps the folder, locking by bundle ID prefix.
let fakeHome = try makeTempDir()
try write(100, to: fakeHome.appendingPathComponent("App/Profile/v1/Code Cache/a.bin"))
try write(100, to: fakeHome.appendingPathComponent("App/Profile/v2/Code Cache/sub/b.bin"))
try write(100, to: fakeHome.appendingPathComponent("App/Profile/v2/Documents/keep.fig"))
let rule = CacheRule(id: "t", appName: "T", symbol: "x", note: "", patterns: ["App/Profile/*/Code Cache", "App/Missing"], bundleIDPrefixes: ["com.test."])
let target = DesignCaches.measure(rule, home: fakeHome)
check(target.folders.count == 2, "glob expands '*' and paths with spaces, skips missing (got \(target.folders.count))")
check(target.bytes > 0, "cache size measured")
check(DesignCaches.empty(target).isEmpty, "emptying succeeds")
check(target.folders.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "cache folders themselves are kept")
check(DesignCaches.measure(rule, home: fakeHome).bytes == 0, "cache contents removed")
check(FileManager.default.fileExists(atPath: fakeHome.appendingPathComponent("App/Profile/v2/Documents/keep.fig").path), "non-cache sibling untouched")
// A cache path that is a symlink (say, to a project folder) is skipped, so its target is never emptied.
let outside = try makeTempDir()
try write(100, to: outside.appendingPathComponent("project.c4d"))
try FileManager.default.createDirectory(at: fakeHome.appendingPathComponent("Linked"), withIntermediateDirectories: true)
try FileManager.default.createSymbolicLink(at: fakeHome.appendingPathComponent("Linked/Cache"), withDestinationURL: outside)
let linkRule = CacheRule(id: "l", appName: "L", symbol: "x", note: "", patterns: ["Linked/Cache", "Linked/*"], bundleIDPrefixes: [])
check(DesignCaches.measure(linkRule, home: fakeHome).folders.isEmpty, "symlinked cache folders are skipped")
_ = DesignCaches.empty(DesignCaches.measure(linkRule, home: fakeHome))
check(FileManager.default.fileExists(atPath: outside.appendingPathComponent("project.c4d").path), "symlink target untouched")
try FileManager.default.removeItem(at: outside)
check(DesignCaches.isLocked(rule, runningBundleIDs: ["com.apple.finder", "com.test.App"]), "locked while app runs")
check(!DesignCaches.isLocked(rule, runningBundleIDs: ["com.apple.finder", "com.testing"]), "not locked by unrelated prefix")
check(DesignCaches.rules.allSatisfy { !$0.patterns.contains { $0.contains("vana") } }, "Xmind documents folder is never a cache target")
check(!DesignCaches.rules.contains { $0.appName.contains("Xmind") }, "Xmind is not listed")
check(Set(DesignCaches.rules.map(\.id)).count == DesignCaches.rules.count, "cache rule ids are unique")
// Every path must name a cache: a folder called *cache*, or one inside such a folder (Library/Caches,
// CapCut's Cache). Anything else needs a deliberate exception here.
let namedCaches = DesignCaches.rules.flatMap(\.patterns).filter { pattern in
    !pattern.split(separator: "/").contains { $0.lowercased().contains("cache") } && !pattern.hasSuffix("Adobe/Common/Peak Files")
}
check(namedCaches.isEmpty, "every cache path is a cache folder (got \(namedCaches))")
let userDataWords = ["autosave", "backup", "clouddraft", "projects", "indexeddb", "local storage", "effect", "documents"]
let touchesUserData = DesignCaches.rules.flatMap(\.patterns).filter { pattern in
    userDataWords.contains { pattern.lowercased().contains($0) }
}
check(touchesUserData.isEmpty, "no cache path reaches drafts, backups or app storage (got \(touchesUserData))")
try FileManager.default.removeItem(at: fakeHome)

// Screenshots: name prefixes (including decomposed Korean), extension filter, capture attribute.
let shots = try makeTempDir()
let nfdName = "스크린샷 2026-11-19 오후 3.16.47.png".decomposedStringWithCanonicalMapping
try write(10, to: shots.appendingPathComponent(nfdName))
try write(10, to: shots.appendingPathComponent("Screen Recording 2026-01-01.mov"))
try write(10, to: shots.appendingPathComponent("tagged.png"))
try write(10, to: shots.appendingPathComponent("스크린샷 메모.txt"))
try write(10, to: shots.appendingPathComponent("poster.png"))
_ = "1".withCString { setxattr(shots.appendingPathComponent("tagged.png").path, "com.apple.metadata:kMDItemIsScreenCapture", $0, 1, 0, 0) }
let foundShots = Set(ScreenshotScanner.scan(roots: [shots, shots]).map { $0.name.precomposedStringWithCanonicalMapping })
check(foundShots == ["스크린샷 2026-11-19 오후 3.16.47.png", "Screen Recording 2026-01-01.mov", "tagged.png"],
      "screenshots found by NFD name and attribute, txt/plain png skipped, duplicate roots deduped (got \(foundShots))")
check(ScreenshotScanner.scan(roots: [shots]).first { $0.name.hasSuffix(".mov") }?.isVideo == true, "recordings flagged as video")
try FileManager.default.removeItem(at: shots)

let extraFolders = [URL(fileURLWithPath: "/Volumes/외장/캡처"), URL(fileURLWithPath: "/Users/x/CleanShot Media")]
check(ScreenshotScanner.decodeFolders(ScreenshotScanner.encodeFolders(extraFolders)) == extraFolders, "added folders survive save and load")
check(ScreenshotScanner.decodeFolders("").isEmpty, "no saved folders decodes to empty")
check(ScreenshotScanner.defaultRoots(extra: extraFolders).suffix(2) == extraFolders, "added folders are scanned")
check(ScreenshotScanner.defaultRoots().first == ScreenshotScanner.saveLocation(), "current save location scanned first")
if let previous = ScreenshotScanner.previousSaveLocation() {
    check(ScreenshotScanner.defaultRoots().contains(previous), "previous save location scanned")
}

// Archives: real zips made by ditto (adds __MACOSX) and zip.
let work = try makeTempDir()
try write(1000, to: work.appendingPathComponent("과제/표지.png"))
try write(2000, to: work.appendingPathComponent("과제/본문/1장.pdf"))
runTool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", "과제", "과제.zip"], in: work)
let dittoEntries = ZipReader.entries(of: work.appendingPathComponent("과제.zip"))
check(dittoEntries?.count == 2, "ditto zip lists 2 files, __MACOSX and folders ignored (got \(dittoEntries?.count ?? -1))")
check(ArchiveMatcher.originalFolder(for: work.appendingPathComponent("과제.zip"), entries: dittoEntries ?? [])?.standardizedFileURL.path == work.standardizedFileURL.path,
      "zip with top folder matches its parent")

runTool("/usr/bin/zip", ["-qr", "../flat.zip", "."], in: work.appendingPathComponent("과제"))
try FileManager.default.moveItem(at: work.appendingPathComponent("flat.zip"), to: work.appendingPathComponent("과제2.zip"))
try FileManager.default.copyItem(at: work.appendingPathComponent("과제"), to: work.appendingPathComponent("과제2"))
let flatZip = work.appendingPathComponent("과제2.zip")
check(ArchiveMatcher.originalFolder(for: flatZip, entries: ZipReader.entries(of: flatZip) ?? [])?.lastPathComponent == "과제2",
      "flat zip matches sibling folder of the same name")

try write(2001, to: work.appendingPathComponent("과제/본문/1장.pdf"))
check(ArchiveMatcher.originalFolder(for: work.appendingPathComponent("과제.zip"), entries: dittoEntries ?? []) == nil,
      "changed original (size differs) is not a match")
try FileManager.default.removeItem(at: work.appendingPathComponent("과제2/표지.png"))
check(ArchiveMatcher.originalFolder(for: flatZip, entries: ZipReader.entries(of: flatZip) ?? []) == nil,
      "missing original file is not a match")

check(ArchiveMatcher.scan(roots: [work]).isEmpty, "scan reports nothing when no zip fully matches")
try write(2000, to: work.appendingPathComponent("과제/본문/1장.pdf"))
check(ArchiveMatcher.scan(roots: [work]).map(\.name) == ["과제.zip"], "scan reports the matching zip")

try Data("not a zip at all".utf8).write(to: work.appendingPathComponent("broken.zip"))
check(ZipReader.entries(of: work.appendingPathComponent("broken.zip")) == nil, "corrupt zip returns nil")
check(ZipReader.parseCentralDirectory(Data(), expectedCount: 1) == nil, "truncated directory returns nil")
// An end record claiming a 100MB directory in a file that really is that big must not be trusted.
let hugeZip = work.appendingPathComponent("huge.zip")
FileManager.default.createFile(atPath: hugeZip.path, contents: nil)
let hugeHandle = try FileHandle(forWritingTo: hugeZip)
try hugeHandle.truncate(atOffset: 100 * 1024 * 1024 + 22)
try hugeHandle.seek(toOffset: 100 * 1024 * 1024)
var endRecord = Data([0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0, 1, 0, 1, 0])
endRecord += withUnsafeBytes(of: UInt32(100 * 1024 * 1024).littleEndian) { Data($0) }
endRecord += Data([0, 0, 0, 0, 0, 0])
hugeHandle.write(endRecord)
try hugeHandle.close()
check(ZipReader.entries(of: hugeZip) == nil, "oversized central directory is refused, not read")
try FileManager.default.removeItem(at: work)

// MARK: 1.3 — app uninstall, orphans, undo

let lib = try makeTempDir()
func touch(_ path: String, bytes: Int = 10) throws { try write(bytes, to: lib.appendingPathComponent(path)) }
let figma = InstalledApp(url: URL(fileURLWithPath: "/Applications/Figma.app"), name: "Figma", bundleID: "com.figma.Desktop")
try touch("Caches/com.figma.Desktop/x")
try touch("Caches/com.figma.DesktopBeta/x")              // different app sharing a prefix
try touch("Logs/Figma/log.txt")
try touch("Preferences/com.figma.Desktop.plist")
try touch("Preferences/com.figma.Desktop.helper.plist")
try touch("Preferences/ByHost/com.figma.Desktop.1A2B3C4D-0000-1111-2222-333344445555.plist")
try touch("Saved Application State/com.figma.Desktop.savedState/data")
try touch("LaunchAgents/com.figma.Desktop.agent.plist")
try touch("Application Support/Figma/DesktopProfile/x", bytes: 500)
try touch("Containers/com.figma.Desktop/Data/x")
try touch("Group Containers/ABCDE12345.com.figma.Desktop/x")
try touch("Application Support/Figma Tools/x")            // similar name, not the app
let figmaLeftovers = LeftoverFinder.leftovers(for: figma, library: lib)
let figmaNames = Set(figmaLeftovers.map { $0.url.lastPathComponent })
check(figmaNames == ["com.figma.Desktop", "Figma", "com.figma.Desktop.plist", "com.figma.Desktop.helper.plist",
                     "com.figma.Desktop.1A2B3C4D-0000-1111-2222-333344445555.plist", "com.figma.Desktop.savedState",
                     "com.figma.Desktop.agent.plist", "ABCDE12345.com.figma.Desktop"],
      "app leftovers matched by bundle ID and exact name only (got \(figmaNames.sorted()))")
check(figmaLeftovers.filter { $0.url.lastPathComponent == "com.figma.Desktop" }.count == 2, "cache and container both found")
check(figmaLeftovers.first(where: { $0.url.lastPathComponent == "Figma" && $0.kind == .userData })?.kind.selectedByDefault == false,
      "app data is not preselected")
check(figmaLeftovers.first(where: { $0.url.lastPathComponent == "com.figma.Desktop.plist" })?.kind.selectedByDefault == true,
      "settings are preselected")
check(figmaLeftovers.map(\.kind) == figmaLeftovers.map(\.kind).sorted(), "leftovers grouped by kind")

check(LeftoverFinder.inferredBundleID(from: "us.zoom.xos.plist") == "us.zoom.xos", "bundle ID from plist name")
check(LeftoverFinder.inferredBundleID(from: "group.com.foo.app", kind: "Group Containers") == "com.foo.app", "group. prefix stripped")
check(LeftoverFinder.inferredBundleID(from: "UBF8T346G9.com.microsoft.Word", kind: "Group Containers") == "com.microsoft.Word", "team ID prefix stripped")
check(LeftoverFinder.inferredBundleID(from: "Figma") == nil, "plain names are not bundle IDs")
check(LeftoverFinder.inferredBundleID(from: "Google.Chrome.Thing") == nil, "capitalized first part rejected")
check(LeftoverFinder.inferredBundleID(from: "com.foo") == nil, "two-part names rejected")

try touch("Caches/us.zoom.xos/x", bytes: 300)
try touch("Containers/us.zoom.xos.thumbnail/x")             // extension of the same app
try touch("Preferences/us.zoom.xos.plist")
try touch("Caches/com.apple.Safari/x")                       // Apple: never an orphan
try touch("Caches/com.figma.agent/x")                        // same vendor as installed Figma: kept
try touch("Caches/com.google.Keystone/x")                    // known to the system: kept
let orphanGroups = LeftoverFinder.orphans(installedBundleIDs: ["com.figma.Desktop"], library: lib,
                                          isKnownToSystem: { $0 == "com.google.Keystone" })
check(orphanGroups.map(\.bundleID) == ["us.zoom.xos"], "only the uninstalled vendor's files are orphans (got \(orphanGroups.map(\.bundleID)))")
check(orphanGroups.first?.items.count == 3, "orphan files grouped per app, extensions folded in (got \(orphanGroups.first?.items.count ?? 0))")
try touch("HTTPStorages/pl.techland.dyinglight/x")          // Steam app without a bundle ID
try touch("Application Support/com.berserk-games.tabletop-simulator/x")
try touch("Group Containers/group.is.workflow.my.app/x")   // Shortcuts, part of macOS
try touch("Preferences/org.cups.PrintingPrefs.plist")
let namedOrphans = LeftoverFinder.orphans(installedBundleIDs: ["com.figma.Desktop"],
                                          installedNames: ["Dying Light", "Tabletop Simulator", "A"], library: lib,
                                          isKnownToSystem: { $0 == "com.google.Keystone" })
check(namedOrphans.map(\.bundleID) == ["us.zoom.xos"],
      "apps known only by name and macOS components are not orphans (got \(namedOrphans.map(\.bundleID)))")
try FileManager.default.removeItem(at: lib)

let namesRoot = try makeTempDir()
try FileManager.default.createDirectory(at: namesRoot.appendingPathComponent("Steam/games/Dying Light.app/Contents"), withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: namesRoot.appendingPathComponent("Tabletop Simulator/Tabletop Simulator.app"), withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: namesRoot.appendingPathComponent("Affinity"), withIntermediateDirectories: true)  // only a .dmg inside
let steamLib = try makeTempDir()
try FileManager.default.createDirectory(at: steamLib.appendingPathComponent("Application Support/Steam/steamapps/common/Muse Dash"), withIntermediateDirectories: true)
let names = AppInventory.installedNames(roots: [namesRoot], library: steamLib)
check(names == ["Dying Light", "Tabletop Simulator", "Muse Dash"], "installed names are apps (even bundle-less) and Steam games, not plain folders (got \(names.sorted()))")
try FileManager.default.removeItem(at: namesRoot)
try FileManager.default.removeItem(at: steamLib)

check(AppInventory.isRemovable(InstalledApp(url: URL(fileURLWithPath: "/Applications/Safari.app"), name: "Safari", bundleID: "com.apple.Safari"), ownBundleID: "x") == false, "Apple apps protected")
check(AppInventory.isRemovable(InstalledApp(url: URL(fileURLWithPath: "/Applications/Dudu.app"), name: "두두", bundleID: "io.github.soqhomore.dudu"), ownBundleID: "io.github.soqhomore.dudu") == false, "Dudu can't remove itself")
check(AppInventory.isRemovable(InstalledApp(url: URL(fileURLWithPath: "/Users/x/Applications/Steam/games/A.app"), name: "A", bundleID: "a.b.c"), ownBundleID: "x") == false, "Steam games left to Steam")
check(AppInventory.isRemovable(figma, ownBundleID: "x"), "regular app removable")

let appsDir = try makeTempDir()
let fakeApp = appsDir.appendingPathComponent("Fake.app")
try FileManager.default.createDirectory(at: fakeApp.appendingPathComponent("Contents/Frameworks/Inner.app/Contents"), withIntermediateDirectories: true)
try (["CFBundleIdentifier": "com.test.fake", "CFBundleName": "Fake"] as NSDictionary).write(to: fakeApp.appendingPathComponent("Contents/Info.plist"))
try (["CFBundleIdentifier": "com.test.inner"] as NSDictionary).write(to: fakeApp.appendingPathComponent("Contents/Frameworks/Inner.app/Contents/Info.plist"))
let scannedApps = AppInventory.scan(roots: [appsDir])
check(scannedApps.map(\.bundleID) == ["com.test.fake"], "app scan reads Info.plist and skips apps nested inside apps")
try FileManager.default.removeItem(at: appsDir)

// Undo: restore moves items back and refuses to overwrite.
let undoDir = try makeTempDir()
let original = undoDir.appendingPathComponent("a/shot.png")
let fakeTrash = undoDir.appendingPathComponent("trash/shot.png")
try write(5, to: fakeTrash)
check(FileOps.restore([TrashRecord(original: original, trashed: fakeTrash)]).isEmpty, "restore succeeds")
check(FileManager.default.fileExists(atPath: original.path), "restored to original path, recreating its folder")
try write(5, to: fakeTrash)
check(FileOps.restore([TrashRecord(original: original, trashed: fakeTrash)]) == ["shot.png"], "restore never overwrites an existing file")
let realTrashed = undoDir.appendingPathComponent("real-\(UUID()).txt")
try write(3, to: realTrashed)
let trashOutcome = FileOps.trash([realTrashed])
check(trashOutcome.records.count == 1 && !FileManager.default.fileExists(atPath: realTrashed.path), "trash records where items went")
check(FileOps.restore(trashOutcome.records).isEmpty && FileManager.default.fileExists(atPath: realTrashed.path), "real Trash round trip restores the file")
try FileManager.default.removeItem(at: undoDir)

// MARK: 1.4 — background helper

func app(_ path: String, _ id: String) -> InstalledApp {
    InstalledApp(url: URL(fileURLWithPath: path), name: (path as NSString).lastPathComponent, bundleID: id)
}
let before = [
    "/Applications/Figma.app": app("/Applications/Figma.app", "com.figma.Desktop"),
    "/Applications/Zoom.app": app("/Applications/Zoom.app", "us.zoom.xos"),
    "/Applications/Old/Notion.app": app("/Applications/Old/Notion.app", "notion.id"),
    "/Applications/Safari.app": app("/Applications/Safari.app", "com.apple.Safari"),
]
let after = [
    "/Applications/Figma.app": app("/Applications/Figma.app", "com.figma.Desktop"),   // updated in place
    "/Applications/Notion.app": app("/Applications/Notion.app", "notion.id"),         // moved to another folder
]
check(UninstallDetector.removedApps(before: before, after: after).map(\.bundleID) == ["us.zoom.xos"],
      "only apps gone everywhere count as removed; moves, updates and Apple apps don't")
check(UninstallDetector.removedApps(before: before, after: before).isEmpty, "no change, no removals")
check(UninstallDetector.removedApps(before: before, after: after, isInstalledElsewhere: { $0 == "us.zoom.xos" }).isEmpty,
      "an app moved out of the watched folders is not a removal")
check(!UninstallDetector.isLiveInstall(URL(fileURLWithPath: "/Volumes/X/.Trashes/501/Zoom.app")), "an app in a Trash is not installed")
check(!UninstallDetector.isLiveInstall(URL(fileURLWithPath: "/Applications/DoesNotExist.app")), "a missing app is not installed")
check(UninstallDetector.isLiveInstall(URL(fileURLWithPath: "/System/Applications/Calculator.app")), "an existing app is installed")

let mixed = [
    Leftover(url: URL(fileURLWithPath: "/a"), kind: .cache, size: 1),
    Leftover(url: URL(fileURLWithPath: "/b"), kind: .settings, size: 1),
    Leftover(url: URL(fileURLWithPath: "/c"), kind: .userData, size: 1),
    Leftover(url: URL(fileURLWithPath: "/d"), kind: .background, size: 1),
]
check(UninstallDetector.autoCleanable(mixed).map(\.url.path) == ["/a", "/b", "/d"], "helper never auto-cleans app data")

let gb = NudgePolicy.gigabyte
let quiet = NudgeInput(designCacheBytes: gb, oldScreenshotCount: 10, oldScreenshotBytes: gb / 10, installerBytes: gb / 2, freeFraction: 0.3)
check(NudgePolicy.due(quiet, lastSent: [:]).isEmpty, "below every threshold, no nudges")
let busy = NudgeInput(designCacheBytes: 3 * gb, oldScreenshotCount: 80, oldScreenshotBytes: gb / 2, installerBytes: 2 * gb, freeFraction: 0.05)
check(Set(NudgePolicy.due(busy, lastSent: [:]).map(\.kind)) == Set(NudgeKind.allCases), "every threshold crossed, every nudge")
let shotsByBytes = NudgeInput(oldScreenshotCount: 3, oldScreenshotBytes: 2 * gb)
check(NudgePolicy.due(shotsByBytes, lastSent: [:]).map(\.kind) == [.screenshots], "screenshots nudge on size alone")
let now = Date()
check(NudgePolicy.due(busy, lastSent: [.designCaches: now.addingTimeInterval(-3 * 86400)], now: now).allSatisfy { $0.kind != .designCaches },
      "a kind sent 3 days ago waits")
check(NudgePolicy.due(busy, lastSent: [.designCaches: now.addingTimeInterval(-8 * 86400)], now: now).contains { $0.kind == .designCaches },
      "a kind sent 8 days ago fires again")
check(NudgePolicy.due(busy, lastSent: [:]).first { $0.kind == .lowDisk }?.title.contains("5%") == true, "low disk message shows the percentage")
check(NudgePolicy.due(busy, lastSent: [:]).allSatisfy { $0.title.hasPrefix("두") }, "nudges speak in the mole's voice")
check(NudgePolicy.due(busy, lastSent: [:]).first { $0.kind == .screenshots }?.title.contains("80장") == true, "screenshot nudge keeps the count")

let testDefaults = UserDefaults(suiteName: "dudu-checks-\(UUID())")!
check(HelperSettings.isOn(HelperSettings.nudgesKey, in: testDefaults), "helper features default to on")
testDefaults.set(false, forKey: HelperSettings.nudgesKey)
check(!HelperSettings.isOn(HelperSettings.nudgesKey, in: testDefaults), "helper feature can be turned off")
HelperSettings.markSent(.screenshots, at: now, in: testDefaults)
check(HelperSettings.lastSent(in: testDefaults)[.screenshots] == now, "last nudge dates persist")

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
