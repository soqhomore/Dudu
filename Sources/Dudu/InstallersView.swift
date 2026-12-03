import SwiftUI

struct InstallersView: View {
    var onFinish: () -> Void

    private let root = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")

    @State private var files: [InstallerFile] = []
    @State private var selection = Set<InstallerFile.ID>()
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var confirming = false
    @EnvironmentObject private var trash: TrashCoordinator
    @State private var sortOrder = [KeyPathComparator(\InstallerFile.size, order: .reverse)]

    private var selectedFiles: [InstallerFile] { files.filter { selection.contains($0.id) } }
    private var selectedBytes: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    var body: some View {
        VStack(spacing: 0) {
            if !files.isEmpty {
                HStack {
                    Text("\(files.count)개 · \(files.reduce(0) { $0 + $1.size }.formattedBytes)")
                        .font(.headline)
                    Spacer()
                    if !selection.isEmpty {
                        Text("\(selection.count)개 선택 · \(selectedBytes.formattedBytes)").foregroundStyle(.secondary)
                    }
                }
                .padding()
            }

            if let errorText {
                ContentUnavailableView("Downloads를 읽을 수 없어요", systemImage: "lock", description: Text(errorText))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isLoading {
                ProgressView("찾는 중…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if files.isEmpty {
                MoleEmptyState(title: "설치 파일이 없어요", message: "Downloads가 깔끔해요.")
            } else {
                table
            }
        }
        .navigationTitle("설치 파일")
        .navigationSubtitle("~/Downloads 안의 .dmg .pkg .exe .iso")
        .toolbar {
            Button("새로 고침", systemImage: "arrow.clockwise", action: load).disabled(isLoading)
            Button("휴지통으로", systemImage: "trash") { confirming = true }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(selection.isEmpty)
        }
        .confirmationDialog("\(selection.count)개 파일을 휴지통으로 옮길까요?", isPresented: $confirming) {
            Button("휴지통으로 옮기기", role: .destructive, action: trashSelected)
        } message: {
            Text("\(selectedBytes.formattedBytes)가 확보돼요. 바로 되돌릴 수 있어요.")
        }
        .task { load() }
        .onReceive(NotificationCenter.default.publisher(for: .duduFilesRestored)) { _ in load() }
    }

    private var table: some View {
        Table(files, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("이름", value: \.name) { file in
                Label(file.name, systemImage: "shippingbox").lineLimit(1)
            }
            TableColumn("종류", value: \.kind).width(50)
            TableColumn("받은 날짜", value: \.modified) { file in
                Text(file.modified, format: .dateTime.year().month().day())
            }
            .width(110)
            TableColumn("크기", value: \.size) { file in
                Text(file.size.formattedBytes).monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(80)
        }
        .onChange(of: sortOrder) { _, order in files.sort(using: order) }
        .quickLookOnSpace(selectedFiles.map(\.url))
        .contextMenu(forSelectionType: InstallerFile.ID.self) { ids in
            Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting(Array(ids)) }
        }
    }

    private func load() {
        isLoading = true
        errorText = nil
        let root = root
        let order = sortOrder
        Task.detached {
            let result = Result { try InstallerScanner.scan(root: root) }
            await MainActor.run {
                switch result {
                case .success(let found): files = found.sorted(using: order)
                case .failure(let error): errorText = error.localizedDescription
                }
                selection.removeAll()
                isLoading = false
            }
        }
    }

    private func trashSelected() {
        let urls = selectedFiles.map(\.url)
        let bytes = selectedBytes
        Task {
            await trash.trash(urls, bytes: bytes)
            load()
            onFinish()
        }
    }
}
