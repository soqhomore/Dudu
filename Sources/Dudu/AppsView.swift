import AppKit
import SwiftUI

/// Routes `.app` bundles dropped on the window or the Dock icon to the removal sheet.
@MainActor
final class AppRouter: ObservableObject {
    @Published var pendingApp: InstalledApp?
    @Published var openAppsPane = false
    @Published var dropError: String?
    /// Set by a notification link to open the "지운 앱의 찌꺼기" view.
    @Published var showLeftovers = false

    func handleDropped(_ urls: [URL]) {
        guard let url = urls.first(where: { $0.pathExtension == "app" }) else { return }
        guard let app = InstalledApp(url: url) else {
            dropError = "\(url.deletingPathExtension().lastPathComponent)의 정보를 읽을 수 없어요."
            return
        }
        guard AppInventory.isRemovable(app) else {
            dropError = "\(app.name)은(는) macOS 기본 앱이거나 두두가 지울 수 없는 앱이에요."
            return
        }
        openAppsPane = true
        pendingApp = app
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var router: AppRouter?

    // Dropping an app on the Dock icon opens it "with" Dudu.
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in router?.handleDropped(urls) }
    }
}

struct AppsView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case installed = "설치된 앱"
        case leftovers = "지운 앱의 찌꺼기"
        var id: Self { self }
    }

    var onFinish: () -> Void

    @EnvironmentObject private var router: AppRouter
    @State private var mode: Mode = .installed

    var body: some View {
        Group {
            switch mode {
            case .installed: InstalledAppsList(onFinish: onFinish)
            case .leftovers: OrphansList(onFinish: onFinish)
            }
        }
        .navigationTitle("앱 삭제")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("보기", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
        .sheet(item: $router.pendingApp) { app in
            UninstallSheet(app: app, onFinish: onFinish)
        }
        .onChange(of: router.pendingApp) { _, app in
            if app != nil { mode = .installed }
        }
        .onChange(of: router.showLeftovers, initial: true) { _, show in
            if show { mode = .leftovers; router.showLeftovers = false }
        }
    }
}

// MARK: - Installed apps

private struct InstalledAppsList: View {
    var onFinish: () -> Void

    @EnvironmentObject private var router: AppRouter
    @State private var apps: [InstalledApp] = []
    @State private var sizes: [URL: Int64] = [:]
    @State private var selection: InstalledApp.ID?
    @State private var query = ""
    @State private var isLoading = false
    @State private var sortOrder = [KeyPathComparator(\AppRow.size, order: .reverse)]

    struct AppRow: Identifiable {
        let app: InstalledApp
        let size: Int64
        var id: URL { app.id }
        var name: String { app.name }
    }

    private var rows: [AppRow] {
        apps
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
            .map { AppRow(app: $0, size: sizes[$0.url] ?? -1) }
            .sorted(using: sortOrder)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(apps.count)개 앱").font(.headline)
                Spacer()
                Text("앱을 이 창이나 Dock의 두두 아이콘에 끌어다 놓아도 돼요")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()

            if isLoading && apps.isEmpty {
                ProgressView("앱을 찾는 중…").frame(maxHeight: .infinity)
            } else {
                table
            }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "앱 이름")
        .toolbar {
            Button("새로 고침", systemImage: "arrow.clockwise", action: load).disabled(isLoading)
            Button("삭제…", systemImage: "trash", action: openSelected)
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(selection == nil)
        }
        .task { load() }
        .onReceive(NotificationCenter.default.publisher(for: .duduFilesRestored)) { _ in load() }
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("이름", value: \.name) { row in
                HStack {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: row.app.url.path))
                        .resizable().frame(width: 20, height: 20)
                    Text(row.app.name).lineLimit(1)
                }
            }
            TableColumn("위치") { row in
                Text(row.app.url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            TableColumn("크기", value: \.size) { row in
                Group {
                    if row.size < 0 { ProgressView().controlSize(.mini) } else { Text(row.size.formattedBytes).monospacedDigit() }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(80)
        }
        .contextMenu(forSelectionType: InstalledApp.ID.self) { ids in
            Button("삭제…") { if let id = ids.first { open(id) } }
            Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting(Array(ids)) }
        } primaryAction: { ids in
            if let id = ids.first { open(id) }
        }
    }

    private func openSelected() {
        if let selection { open(selection) }
    }

    private func open(_ id: URL) {
        router.pendingApp = apps.first { $0.id == id }
    }

    private func load() {
        isLoading = true
        Task.detached {
            let found = AppInventory.scan().filter { AppInventory.isRemovable($0) }
            await MainActor.run {
                apps = found
                isLoading = false
            }
            // Sizes trickle in so the list is usable immediately.
            for app in found {
                let size = FileOps.size(of: app.url)
                await MainActor.run { sizes[app.url] = size }
            }
        }
    }
}

// MARK: - Removal sheet

struct UninstallSheet: View {
    let app: InstalledApp
    var onFinish: () -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var trash: TrashCoordinator

    @State private var appSize: Int64?
    @State private var leftovers: [Leftover]?
    @State private var chosen = Set<URL>()
    @State private var isRunning = false
    @State private var isWorking = false

    private var chosenBytes: Int64 {
        (appSize ?? 0) + (leftovers ?? []).filter { chosen.contains($0.url) }.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(20)
            Divider()
            if let leftovers {
                if leftovers.isEmpty {
                    Text("남은 파일이 없어요. 앱만 휴지통으로 옮겨요.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    leftoverList(leftovers)
                }
            } else {
                ProgressView("남은 파일을 찾는 중…").frame(maxWidth: .infinity, minHeight: 160)
            }
            Divider()
            footer.padding(16)
        }
        .frame(width: 560, height: 520)
        .task { await load() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            isRunning = runningInstance != nil
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable().frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(app.name) 삭제").font(.title2.bold())
                Text(app.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.caption).foregroundStyle(.secondary)
                if isRunning {
                    Label("실행 중이에요. 삭제하기 전에 종료해야 해요", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            Text(appSize?.formattedBytes ?? "…").monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func leftoverList(_ items: [Leftover]) -> some View {
        List {
            ForEach(LeftoverKind.allCases.filter { kind in items.contains { $0.kind == kind } }, id: \.self) { kind in
                Section {
                    ForEach(items.filter { $0.kind == kind }) { item in
                        Toggle(isOn: binding(for: item.url)) {
                            HStack {
                                Text(item.url.path.replacingOccurrences(of: NSHomeDirectory() + "/Library/", with: ""))
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(item.size.formattedBytes).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .contextMenu {
                            Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                        }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                        Text(kind.note).font(.caption).foregroundStyle(kind == .userData ? .orange : .secondary)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text("휴지통으로 옮길 용량: \(chosenBytes.formattedBytes)").foregroundStyle(.secondary)
            Spacer()
            Button("취소") { dismiss() }.keyboardShortcut(.cancelAction)
            if isRunning {
                Button("종료하고 삭제") { Task { await quitThenRemove() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking || leftovers == nil)
            } else {
                Button("휴지통으로 옮기기") { Task { await remove() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking || leftovers == nil)
            }
        }
    }

    private var runningInstance: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).first
    }

    private func binding(for url: URL) -> Binding<Bool> {
        Binding(get: { chosen.contains(url) }, set: { on in if on { chosen.insert(url) } else { chosen.remove(url) } })
    }

    private func load() async {
        isRunning = runningInstance != nil
        let app = app
        let (size, found) = await Task.detached {
            (FileOps.size(of: app.url), LeftoverFinder.leftovers(for: app))
        }.value
        appSize = size
        leftovers = found
        chosen = Set(found.filter(\.kind.selectedByDefault).map(\.url))
    }

    private func quitThenRemove() async {
        isWorking = true
        runningInstance?.terminate()
        for _ in 0..<20 where runningInstance != nil {
            try? await Task.sleep(for: .milliseconds(250))
        }
        isRunning = runningInstance != nil
        isWorking = false
        if !isRunning { await remove() }
    }

    private func remove() async {
        guard runningInstance == nil else {
            isRunning = true
            return
        }
        isWorking = true
        let urls = [app.url] + (leftovers ?? []).map(\.url).filter { chosen.contains($0) }
        let failed = await trash.trash(urls, bytes: chosenBytes)
        isWorking = false
        if !failed.contains(app.url) {
            onFinish()
            NotificationCenter.default.post(name: .duduFilesRestored, object: nil)
            dismiss()
        }
    }
}

// MARK: - Leftovers of deleted apps

private struct OrphansList: View {
    var onFinish: () -> Void

    @EnvironmentObject private var trash: TrashCoordinator
    @State private var groups: [LeftoverFinder.OrphanGroup] = []
    @State private var chosen = Set<String>()
    @State private var isLoading = false
    @State private var confirming = false

    private var chosenGroups: [LeftoverFinder.OrphanGroup] { groups.filter { chosen.contains($0.id) } }
    private var chosenBytes: Int64 { chosenGroups.reduce(0) { $0 + $1.size } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                if !groups.isEmpty {
                    HStack {
                        Text("\(groups.count)개 앱 · \(groups.reduce(0) { $0 + $1.size }.formattedBytes)").font(.headline)
                        Spacer()
                        if !chosen.isEmpty {
                            Text("\(chosen.count)개 선택 · \(chosenBytes.formattedBytes)").foregroundStyle(.secondary)
                        }
                    }
                }
                Text("앱은 지웠는데 설정이나 캐시가 남은 경우예요. 같은 회사의 다른 앱이 설치돼 있으면 공용 파일일 수 있어서 보여주지 않아요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()

            if isLoading && groups.isEmpty {
                ProgressView("찾는 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if groups.isEmpty {
                MoleEmptyState(title: "남은 찌꺼기가 없어요", message: "지운 앱들이 깔끔하게 정리돼 있어요.")
            } else {
                list
            }
        }
        .toolbar {
            Button("새로 고침", systemImage: "arrow.clockwise", action: load).disabled(isLoading)
            Button("휴지통으로", systemImage: "trash") { confirming = true }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(chosen.isEmpty)
        }
        .confirmationDialog("\(chosen.count)개 앱의 남은 파일을 휴지통으로 옮길까요?", isPresented: $confirming) {
            Button("휴지통으로 옮기기", role: .destructive) { Task { await trashChosen() } }
        } message: {
            Text("\(chosenBytes.formattedBytes)가 확보돼요. 바로 되돌릴 수 있어요.")
        }
        .task { load() }
        .onReceive(NotificationCenter.default.publisher(for: .duduFilesRestored)) { _ in load() }
    }

    private var list: some View {
        List {
            ForEach(groups) { group in
                DisclosureGroup {
                    ForEach(group.items) { item in
                        HStack {
                            Text(item.url.path.replacingOccurrences(of: NSHomeDirectory() + "/Library/", with: ""))
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(item.size.formattedBytes).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        .contextMenu {
                            Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                        }
                    }
                } label: {
                    Toggle(isOn: Binding(
                        get: { chosen.contains(group.id) },
                        set: { on in if on { chosen.insert(group.id) } else { chosen.remove(group.id) } })
                    ) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.bundleID)
                                Text("\(group.items.count)개 · 마지막 수정 \(group.lastModified.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(group.size.formattedBytes).monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    private func load() {
        isLoading = true
        Task.detached {
            let apps = AppInventory.scan()
            let found = LeftoverFinder.orphans(
                installedBundleIDs: Set(apps.map(\.bundleID)), installedNames: AppInventory.installedNames(),
                isKnownToSystem: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
            await MainActor.run {
                groups = found
                chosen = chosen.filter { id in found.contains { $0.id == id } }
                isLoading = false
            }
        }
    }

    private func trashChosen() async {
        let urls = chosenGroups.flatMap { $0.items.map(\.url) }
        await trash.trash(urls, bytes: chosenBytes)
        chosen.removeAll()
        load()
        onFinish()
    }
}
