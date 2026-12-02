import SwiftUI

struct FoldersView: View {
    @State private var path = URL(fileURLWithPath: NSHomeDirectory())
    @State private var entries: [DiskEntry] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var selection: DiskEntry.ID?

    private var largest: Int64 { entries.first?.size ?? 1 }

    var body: some View {
        Group {
            if !Shell.isMoleInstalled {
                MoleMissingView()
            } else if isLoading {
                ProgressView("\(path.lastPathComponent) 크기를 재는 중…")
            } else if let errorText {
                ContentUnavailableView("폴더를 읽을 수 없어요", systemImage: "exclamationmark.triangle", description: Text(errorText))
            } else {
                list
            }
        }
        .navigationTitle(path.lastPathComponent)
        .navigationSubtitle(path.path)
        .toolbar {
            Button("상위 폴더", systemImage: "chevron.up") { open(path.deletingLastPathComponent()) }
                .disabled(isLoading || path.path == "/")
            Button("Finder에서 보기", systemImage: "magnifyingglass") { revealSelectedOrCurrent() }
            Button("새로 고침", systemImage: "arrow.clockwise") { load() }
                .disabled(isLoading)
        }
        .task(id: path) { load() }
    }

    private var list: some View {
        List(entries, selection: $selection) { entry in
            HStack {
                Image(systemName: entry.isDir ? "folder.fill" : "doc")
                    .foregroundStyle(entry.isDir ? Color.accentColor : .secondary)
                    .frame(width: 20)
                Text(entry.name).lineLimit(1)
                Spacer()
                ProgressView(value: Double(entry.size), total: Double(largest))
                    .frame(width: 120)
                Text(entry.size.formattedBytes)
                    .monospacedDigit()
                    .frame(width: 80, alignment: .trailing)
            }
            .contextMenu {
                Button("Finder에서 보기") { reveal(entry.path) }
            }
        }
        .contextMenu(forSelectionType: DiskEntry.ID.self) { _ in } primaryAction: { ids in
            guard let id = ids.first, let entry = entries.first(where: { $0.id == id }), entry.isDir else { return }
            open(URL(fileURLWithPath: entry.path))
        }
        .overlay(alignment: .bottom) {
            Text("폴더를 더블클릭하면 안으로 들어가요")
                .font(.caption).foregroundStyle(.secondary).padding(6)
        }
    }

    private func open(_ url: URL) {
        selection = nil
        path = url
    }

    private func load() {
        isLoading = true
        errorText = nil
        let target = path
        Task {
            do {
                let output = try await Shell.mole(["analyze", "--json", target.path])
                let parsed = try AnalyzeParser.parse(Data(output.utf8))
                if target == path { entries = parsed }
            } catch {
                errorText = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func revealSelectedOrCurrent() {
        if let selection { reveal(selection) } else { NSWorkspace.shared.open(path) }
    }

    private func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
