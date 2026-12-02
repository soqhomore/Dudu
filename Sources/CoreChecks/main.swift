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

let temp = FileManager.default.temporaryDirectory.appendingPathComponent("disktidy-check-\(UUID())")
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
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("disktidy-\(UUID())")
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
check(DesignCaches.isLocked(rule, runningBundleIDs: ["com.apple.finder", "com.test.App"]), "locked while app runs")
check(!DesignCaches.isLocked(rule, runningBundleIDs: ["com.apple.finder", "com.testing"]), "not locked by unrelated prefix")
check(DesignCaches.rules.allSatisfy { !$0.patterns.contains { $0.contains("vana") } }, "Xmind documents folder is never a cache target")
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
try FileManager.default.removeItem(at: work)

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
