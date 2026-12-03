import AppKit
import CoreServices
import UserNotifications

// 두두 도우미: runs at login without a Dock icon. Watches the Applications folders for removed
// apps and offers to clean their leftovers, and now and then points out space that piled up.

enum HelperLog {
    private static let url: URL = {
        let folder = FileOps.home.appendingPathComponent("Library/Logs/Dudu")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("helper.log")
    }()

    static func write(_ message: String) {
        let line = "\(Date().formatted(.iso8601)) \(message)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}

/// Watches folders with FSEvents and calls back (on the main queue) after changes settle.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private var settleWork: DispatchWorkItem?
    private let settleDelay: TimeInterval
    private let onChange: () -> Void

    init(paths: [String], settleDelay: TimeInterval = 3, onChange: @escaping () -> Void) {
        self.settleDelay = settleDelay
        self.onChange = onChange
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue().changed()
        }
        stream = FSEventStreamCreate(
            nil, callback, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    /// Apps are replaced in several steps (updates, drag to Trash); wait for quiet before rescanning.
    private func changed() {
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay, execute: work)
    }
}

@MainActor
final class Helper: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private enum Action {
        static let clean = "CLEAN"
        static let open = "OPEN"
        static let undo = "UNDO"
        static let leftoversCategory = "LEFTOVERS"
        static let cleanedCategory = "CLEANED"
    }

    private var watcher: FolderWatcher?
    private var known: [String: InstalledApp] = [:]
    /// Leftovers offered per notification, and trashed batches per "cleaned" notification.
    private var offered: [String: [Leftover]] = [:]
    private var cleaned: [String: [TrashRecord]] = [:]
    private var nudgeTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Action.leftoversCategory, actions: [
                UNNotificationAction(identifier: Action.clean, title: "정리하기"),
                UNNotificationAction(identifier: Action.open, title: "두두에서 보기", options: .foreground),
            ], intentIdentifiers: []),
            UNNotificationCategory(identifier: Action.cleanedCategory, actions: [
                UNNotificationAction(identifier: Action.undo, title: "되돌리기"),
            ], intentIdentifiers: []),
        ])
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            HelperLog.write("notifications allowed: \(granted)")
        }

        known = UninstallDetector.snapshot()
        let roots = AppInventory.defaultRoots().map(\.path)
        watcher = FolderWatcher(paths: roots) { [weak self] in
            MainActor.assumeIsolated { self?.appsChanged() }
        }
        HelperLog.write("started; watching \(roots.joined(separator: ", ")) with \(known.count) apps")

        // Check for piled-up space shortly after login, then every 6 hours.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.checkNudges() }
        nudgeTimer = Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkNudges() }
        }
    }

    // MARK: Uninstalls

    private func appsChanged() {
        let current = UninstallDetector.snapshot()
        let removed = UninstallDetector.removedApps(before: known, after: current) { bundleID in
            NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID).contains(where: UninstallDetector.isLiveInstall)
        }
        known = current
        guard HelperSettings.isOn(HelperSettings.watchUninstallsKey) else { return }
        for app in removed {
            let leftovers = UninstallDetector.autoCleanable(LeftoverFinder.leftovers(for: app))
            let bytes = leftovers.reduce(0) { $0 + $1.size }
            HelperLog.write("removed \(app.bundleID); \(leftovers.count) cleanable leftovers, \(bytes) bytes")
            guard !leftovers.isEmpty else { continue }
            offerCleanup(of: app, leftovers: leftovers, bytes: bytes)
        }
    }

    private func offerCleanup(of app: InstalledApp, leftovers: [Leftover], bytes: Int64) {
        let content = UNMutableNotificationContent()
        // "잘 가요, <name>" avoids a 이/가 particle that depends on how the app name is read.
        content.title = "두두! 잘 가요, \(app.name)"
        content.body = "남은 짐 \(bytes.formattedBytes), 치울까요?"
        content.categoryIdentifier = Action.leftoversCategory
        content.userInfo = ["link": "dudu://leftovers"]
        let id = "leftovers-\(app.bundleID)-\(UUID().uuidString)"
        offered[id] = leftovers
        post(id: id, content: content)
    }

    private func clean(notificationID: String) {
        guard let leftovers = offered.removeValue(forKey: notificationID) else { return }
        let outcome = FileOps.trash(leftovers.map(\.url))
        let bytes = leftovers.filter { item in outcome.records.contains { $0.original == item.url } }.reduce(0) { $0 + $1.size }
        HelperLog.write("cleaned \(outcome.records.count) items, \(outcome.failed.count) failed")
        guard !outcome.records.isEmpty else { return }

        let content = UNMutableNotificationContent()
        content.title = "두두두두! \(bytes.formattedBytes) 치웠어요"
        content.body = outcome.failed.isEmpty
            ? "휴지통에 있어요"
            : "\(outcome.failed.count)개는 옮기지 못했어요"
        content.categoryIdentifier = Action.cleanedCategory
        let id = "cleaned-\(UUID().uuidString)"
        cleaned[id] = outcome.records
        post(id: id, content: content)
    }

    private func undo(notificationID: String) {
        guard let records = cleaned.removeValue(forKey: notificationID) else { return }
        let failed = FileOps.restore(records)
        HelperLog.write("undo restored \(records.count - failed.count) of \(records.count)")
        let content = UNMutableNotificationContent()
        // Problems stay plain; playful copy would make a failure feel less trustworthy.
        content.title = failed.isEmpty ? "두..두.. 다시 돌려놨어요" : "일부는 되돌리지 못했어요"
        content.body = failed.isEmpty ? "" : "휴지통에서 직접 꺼내 주세요: \(failed.joined(separator: ", "))"
        post(id: "undone-\(UUID().uuidString)", content: content)
    }

    // MARK: Nudges

    private func checkNudges() {
        guard HelperSettings.isOn(HelperSettings.nudgesKey) else { return }
        Task.detached(priority: .background) {
            let input = NudgePolicy.measure()
            let due = NudgePolicy.due(input, lastSent: HelperSettings.lastSent())
            await MainActor.run {
                for nudge in due {
                    let content = UNMutableNotificationContent()
                    content.title = nudge.title
                    content.body = nudge.body
                    content.userInfo = ["link": "dudu://pane/\(nudge.kind.pane)"]
                    self.post(id: "nudge-\(nudge.kind.rawValue)", content: content)
                    HelperSettings.markSent(nudge.kind, at: .now)
                }
                HelperLog.write("nudge check: \(due.map(\.kind.rawValue))")
            }
        }
    }

    // MARK: Notifications

    private func post(id: String, content: UNMutableNotificationContent) {
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { error in
            if let error { HelperLog.write("notification failed: \(error.localizedDescription)") }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let id = response.notification.request.identifier
        let link = response.notification.request.content.userInfo["link"] as? String
        await MainActor.run {
            switch response.actionIdentifier {
            case Action.clean: clean(notificationID: id)
            case Action.undo: undo(notificationID: id)
            case Action.open, UNNotificationDefaultActionIdentifier:
                if let link, let url = URL(string: link) { NSWorkspace.shared.open(url) }
            default: break
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

let helper = MainActor.assumeIsolated { Helper() }
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
application.delegate = helper
application.run()
