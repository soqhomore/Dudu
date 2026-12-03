import SwiftUI

struct ArchivesView: View {
    var onFinish: () -> Void

    @State private var matches: [ArchiveMatch] = []
    @State private var selection = Set<ArchiveMatch.ID>()
    @State private var isLoading = false
    @State private var confirming = false
    @EnvironmentObject private var trash: TrashCoordinator
    @State private var sortOrder = [KeyPathComparator(\ArchiveMatch.size, order: .reverse)]

    private var selectedMatches: [ArchiveMatch] { matches.filter { selection.contains($0.id) } }
    private var selectedBytes: Int64 { selectedMatches.reduce(0) { $0 + $1.size } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                if !matches.isEmpty {
                    HStack {
                        Text("\(matches.count)개 · \(matches.reduce(0) { $0 + $1.size }.formattedBytes)").font(.headline)
                        Spacer()
                        if !selection.isEmpty {
                            Text("\(selection.count)개 선택 · \(selectedBytes.formattedBytes)").foregroundStyle(.secondary)
                        }
                    }
                }
                Text("압축 파일 안의 모든 파일이 원본 폴더에 같은 크기로 남아 있는 것만 보여줘요. 제출 기록으로 보관해야 하는 파일은 남겨두세요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()

            if isLoading && matches.isEmpty {
                ProgressView("압축 파일을 원본과 비교하는 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if matches.isEmpty {
                MoleEmptyState(title: "원본이 남아 있는 압축 파일이 없어요",
                               message: "Desktop, Downloads, Documents를 확인했어요.")
            } else {
                table
            }
        }
        .navigationTitle("압축 파일")
        .navigationSubtitle("원본이 남아 있는 .zip")
        .toolbar {
            Button("새로 고침", systemImage: "arrow.clockwise", action: load).disabled(isLoading)
            Button("휴지통으로", systemImage: "trash") { confirming = true }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(selection.isEmpty)
        }
        .confirmationDialog("압축 파일 \(selection.count)개를 휴지통으로 옮길까요?", isPresented: $confirming) {
            Button("휴지통으로 옮기기", role: .destructive, action: trashSelected)
        } message: {
            Text("원본 폴더는 그대로 남아요. \(selectedBytes.formattedBytes)가 확보돼요.")
        }
        .task { load() }
        .onReceive(NotificationCenter.default.publisher(for: .duduFilesRestored)) { _ in load() }
    }

    private var table: some View {
        Table(matches, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("압축 파일", value: \.name) { match in
                Label(match.name, systemImage: "doc.zipper").lineLimit(1).truncationMode(.middle)
            }
            TableColumn("원본 폴더") { match in
                Text(displayPath(match.originalFolder))
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            TableColumn("파일 수", value: \.fileCount) { match in
                Text("\(match.fileCount)").monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(55)
            TableColumn("크기", value: \.size) { match in
                Text(match.size.formattedBytes).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(80)
        }
        .onChange(of: sortOrder) { _, order in matches.sort(using: order) }
        .quickLookOnSpace(selectedMatches.map(\.url))
        .contextMenu(forSelectionType: ArchiveMatch.ID.self) { ids in
            Button("압축 파일 Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting(Array(ids)) }
            Button("원본 폴더 열기") {
                matches.filter { ids.contains($0.id) }.forEach { NSWorkspace.shared.open($0.originalFolder) }
            }
        }
    }

    private func displayPath(_ url: URL) -> String {
        url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    private func load() {
        isLoading = true
        let order = sortOrder
        Task.detached {
            let found = ArchiveMatcher.scan()
            await MainActor.run {
                matches = found.sorted(using: order)
                selection = selection.filter { id in found.contains { $0.id == id } }
                isLoading = false
            }
        }
    }

    private func trashSelected() {
        let urls = selectedMatches.map(\.url)
        let bytes = selectedBytes
        Task {
            await trash.trash(urls, bytes: bytes)
            selection.removeAll()
            load()
            onFinish()
        }
    }
}
