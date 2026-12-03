import AppKit
import SwiftUI

struct ScreenshotsView: View {
    var onFinish: () -> Void

    @State private var files: [ScreenshotFile] = []
    @State private var selection = Set<ScreenshotFile.ID>()
    @State private var isLoading = false
    @State private var confirming = false
    @EnvironmentObject private var trash: TrashCoordinator
    @AppStorage("extraScreenshotFolders") private var storedFolders = ""

    private var extraFolders: [URL] { ScreenshotScanner.decodeFolders(storedFolders) }

    private static let monthFormat = Date.FormatStyle().year().month(.wide)

    private var months: [(title: String, files: [ScreenshotFile])] {
        let grouped = Dictionary(grouping: files) { $0.created.formatted(Self.monthFormat) }
        return grouped
            .map { (title: $0.key, files: $0.value) }
            .sorted { ($0.files.first?.created ?? .distantPast) > ($1.files.first?.created ?? .distantPast) }
    }

    private var selectedFiles: [ScreenshotFile] { files.filter { selection.contains($0.id) } }
    private var selectedBytes: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    var body: some View {
        VStack(spacing: 0) {
            if !files.isEmpty { summary }
            if isLoading && files.isEmpty {
                ProgressView("스크린샷을 찾는 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if files.isEmpty {
                MoleEmptyState(title: "스크린샷이 없어요", message: "찾는 폴더를 확인했어요. 깔끔하네요!")
            } else {
                list
            }
        }
        .navigationTitle("스크린샷")
        .navigationSubtitle("저장 위치: \(displayPath(ScreenshotScanner.saveLocation()))")
        .toolbar {
            Menu("선택", systemImage: "checklist") {
                Button("30일 지난 것") { selectOlder(than: 30) }
                Button("90일 지난 것") { selectOlder(than: 90) }
                Button("화면 기록만") { selection = Set(files.filter(\.isVideo).map(\.id)) }
                Divider()
                Button("선택 해제") { selection.removeAll() }
            }
            foldersMenu
            Button("새로 고침", systemImage: "arrow.clockwise", action: load).disabled(isLoading)
            Button("휴지통으로", systemImage: "trash") { confirming = true }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(selection.isEmpty)
        }
        .confirmationDialog("\(selection.count)개를 휴지통으로 옮길까요?", isPresented: $confirming) {
            Button("휴지통으로 옮기기", role: .destructive, action: trashSelected)
        } message: {
            Text("\(selectedBytes.formattedBytes)가 확보돼요. 바로 되돌릴 수 있어요.")
        }
        .task { load() }
        .onReceive(NotificationCenter.default.publisher(for: .duduFilesRestored)) { _ in load() }
    }

    private var foldersMenu: some View {
        Menu("찾는 폴더", systemImage: "folder.badge.plus") {
            Button("폴더 추가…", action: addFolder)
            Section("기본으로 찾는 곳") {
                ForEach(ScreenshotScanner.defaultRoots(), id: \.self) { folder in
                    Text(displayPath(folder))
                }
            }
            if !extraFolders.isEmpty {
                Section("직접 추가한 폴더 (누르면 빼기)") {
                    ForEach(extraFolders, id: \.self) { folder in
                        Button(displayPath(folder)) { removeFolder(folder) }
                    }
                }
            }
        }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "추가"
        panel.message = "외부 캡처 앱이나 외장 드라이브처럼 스크린샷이 있는 폴더를 골라 주세요."
        guard panel.runModal() == .OK else { return }
        let merged = extraFolders + panel.urls.filter { !extraFolders.contains($0) }
        storedFolders = ScreenshotScanner.encodeFolders(merged)
        load()
    }

    private func removeFolder(_ folder: URL) {
        storedFolders = ScreenshotScanner.encodeFolders(extraFolders.filter { $0 != folder })
        load()
    }

    private func displayPath(_ url: URL) -> String {
        url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private var summary: some View {
        HStack {
            Text("\(files.count)개 · \(files.reduce(0) { $0 + $1.size }.formattedBytes)").font(.headline)
            Spacer()
            if !selection.isEmpty {
                Text("\(selection.count)개 선택 · \(selectedBytes.formattedBytes)").foregroundStyle(.secondary)
            }
        }
        .padding()
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(months, id: \.title) { month in
                Section {
                    ForEach(month.files) { file in row(file).tag(file.id) }
                } header: {
                    HStack {
                        Text(month.title)
                        Spacer()
                        Text("\(month.files.count)개 · \(month.files.reduce(0) { $0 + $1.size }.formattedBytes)")
                    }
                }
            }
        }
        .contextMenu(forSelectionType: ScreenshotFile.ID.self) { ids in
            Button("열기") { ids.forEach { NSWorkspace.shared.open($0) } }
            Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting(Array(ids)) }
        } primaryAction: { ids in
            ids.forEach { NSWorkspace.shared.open($0) }
        }
        .quickLookOnSpace(selectedFiles.map(\.url))
    }

    private func row(_ file: ScreenshotFile) -> some View {
        HStack {
            Thumbnail(url: file.url)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).lineLimit(1).truncationMode(.middle)
                Text(displayPath(file.url.deletingLastPathComponent()))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            if file.isVideo {
                Image(systemName: "video").foregroundStyle(.secondary)
            }
            Text(file.created, format: .dateTime.month().day())
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
            Text(file.size.formattedBytes)
                .monospacedDigit()
                .frame(width: 70, alignment: .trailing)
        }
    }

    private func selectOlder(than days: Int) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        selection = Set(files.filter { $0.created < cutoff }.map(\.id))
    }

    private func load() {
        isLoading = true
        let roots = ScreenshotScanner.defaultRoots(extra: extraFolders)
        Task.detached {
            let found = ScreenshotScanner.scan(roots: roots)
            await MainActor.run {
                files = found
                selection = selection.filter { id in found.contains { $0.id == id } }
                isLoading = false
            }
        }
    }

    private func trashSelected() {
        let urls = selectedFiles.map(\.url)
        let bytes = selectedBytes
        Task {
            await trash.trash(urls, bytes: bytes)
            selection.removeAll()
            load()
            onFinish()
        }
    }
}
