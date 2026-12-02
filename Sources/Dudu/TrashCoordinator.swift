import AppKit
import SwiftUI

/// One "move to Trash" action that the user can still undo.
struct TrashBatch: Identifiable {
    let id = UUID()
    let records: [TrashRecord]
    let bytes: Int64
}

/// Every screen trashes through here so there is one undo banner and one ⌘Z for the whole app.
@MainActor
final class TrashCoordinator: ObservableObject {
    @Published private(set) var lastBatch: TrashBatch?
    @Published var message: String?
    /// Every batch that can still be put back, newest last. ⌘Z walks back through it.
    @Published private(set) var undoStack: [TrashBatch] = []

    private var hideTask: Task<Void, Never>?

    /// Moves items to the Trash. Items the app can't move itself (e.g. admin-owned apps) go
    /// through Finder, which asks for a password. Returns the URLs that were not trashed.
    @discardableResult
    func trash(_ urls: [URL], bytes: Int64) async -> [URL] {
        var outcome = FileOps.trash(urls)
        if !outcome.failed.isEmpty {
            let viaFinder = await recycleWithFinder(outcome.failed)
            outcome.records += viaFinder.records
            outcome.failed = viaFinder.failed
        }
        guard !outcome.records.isEmpty else {
            message = "휴지통으로 옮기지 못했어요"
            return outcome.failed
        }

        let batch = TrashBatch(records: outcome.records, bytes: bytes)
        lastBatch = batch
        message = outcome.failed.isEmpty ? nil : "\(outcome.failed.count)개는 옮기지 못했어요"
        undoStack.append(batch)
        scheduleHide()
        return outcome.failed
    }

    func undo(_ batch: TrashBatch? = nil) {
        guard let batch = batch ?? undoStack.last else { return }
        undoStack.removeAll { $0.id == batch.id }
        let failed = FileOps.restore(batch.records)
        lastBatch = nil
        message = failed.isEmpty ? "되돌렸어요" : "휴지통에서 직접 꺼내 주세요: \(failed.joined(separator: ", "))"
        NotificationCenter.default.post(name: .duduFilesRestored, object: nil)
        scheduleHide()
    }

    func dismiss() {
        lastBatch = nil
        message = nil
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            // Long enough to notice; ⌘Z keeps working after the banner hides.
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }

    private func recycleWithFinder(_ urls: [URL]) async -> TrashOutcome {
        await withCheckedContinuation { continuation in
            NSWorkspace.shared.recycle(urls) { moved, _ in
                let records = moved.map { TrashRecord(original: $0.key, trashed: $0.value) }
                let movedOriginals = Set(moved.keys)
                continuation.resume(returning: TrashOutcome(records: records, failed: urls.filter { !movedOriginals.contains($0) }))
            }
        }
    }
}

/// Edit ▸ Undo: text fields keep their own typing undo; otherwise ⌘Z puts back the last trashed batch.
struct TrashUndoCommands: Commands {
    @ObservedObject var trash: TrashCoordinator

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button(trash.undoStack.isEmpty || isEditingText ? "실행 취소" : "휴지통으로 이동 실행 취소") {
                if isEditingText || trash.undoStack.isEmpty {
                    NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
                } else {
                    trash.undo()
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            Button("실행 복귀") { NSApp.sendAction(Selector(("redo:")), to: nil, from: nil) }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
    }

    /// True only when a focused text field has typing of its own to undo; an idle, focused
    /// search field must not swallow ⌘Z.
    private var isEditingText: Bool {
        guard let textView = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        return textView.undoManager?.canUndo == true
    }
}

extension Notification.Name {
    /// Posted after an undo so lists can rescan and show the restored files again.
    static let duduFilesRestored = Notification.Name("duduFilesRestored")
}

/// The banner at the bottom of the window after something was trashed.
struct UndoBanner: View {
    @EnvironmentObject private var trash: TrashCoordinator

    var body: some View {
        if let text = bannerText {
            HStack(spacing: 12) {
                Image(systemName: trash.lastBatch == nil ? "info.circle" : "trash")
                Text(text)
                if trash.lastBatch != nil {
                    Button("되돌리기") { trash.undo() }
                }
                Button {
                    trash.dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("닫기")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(radius: 6, y: 2)
            .padding(.bottom, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var bannerText: String? {
        if let batch = trash.lastBatch {
            let base = "\(batch.records.count)개를 휴지통으로 옮겼어요 · \(batch.bytes.formattedBytes)"
            return trash.message.map { "\(base) (\($0))" } ?? base
        }
        return trash.message
    }
}
