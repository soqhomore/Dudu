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

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
