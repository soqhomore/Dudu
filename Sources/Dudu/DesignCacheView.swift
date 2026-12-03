import AppKit
import SwiftUI

struct DesignCacheView: View {
    var onFinish: () -> Void

    @State private var targets: [CacheTarget] = []
    @State private var selection = Set<String>()
    @State private var runningIDs: [String] = []
    @State private var isLoading = true
    @State private var confirming = false
    @State private var message: String?

    private var selectable: [CacheTarget] { targets.filter { $0.bytes > 0 && !isLocked($0) } }
    private var selectedTargets: [CacheTarget] { selectable.filter { selection.contains($0.id) } }
    private var selectedBytes: Int64 { selectedTargets.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        Form {
            Section {
                ForEach(targets) { target in row(target) }
            } header: {
                Text("디자인 앱이 만든 캐시")
            } footer: {
                Text("캐시는 앱을 다시 열면 새로 만들어져요. 휴지통을 거치지 않고 바로 지워서 공간이 곧바로 생겨요. "
                     + "지원하는 툴 \(DesignCaches.rules.count)개 중 이 맥에 캐시가 있는 것만 보여요.")
                    .foregroundStyle(.secondary)
            }
            if let message {
                Section { Label(message, systemImage: "checkmark.circle").foregroundStyle(.green) }
            }
        }
        .formStyle(.grouped)
        .overlay {
            if isLoading && targets.isEmpty {
                ProgressView("크기를 재는 중…")
            } else if !isLoading && targets.isEmpty {
                MoleEmptyState(title: "디자인 툴 캐시가 없어요", message: "지원하는 툴을 쓰면 여기에 나타나요")
            }
        }
        .navigationTitle("디자인 툴 캐시")
        .toolbar {
            Button("새로 고침", systemImage: "arrow.clockwise", action: load).disabled(isLoading)
            Button("정리하기", systemImage: "trash") { confirming = true }
                .disabled(selectedTargets.isEmpty || isLoading)
        }
        .confirmationDialog("선택한 캐시 \(selectedBytes.formattedBytes)를 지울까요?", isPresented: $confirming) {
            Button("지우기", role: .destructive, action: clear)
        } message: {
            Text(selectedTargets.map(\.rule.appName).joined(separator: ", "))
        }
        .task { load() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            refreshRunning()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            refreshRunning()
        }
    }

    private func row(_ target: CacheTarget) -> some View {
        let locked = isLocked(target)
        let empty = target.bytes == 0
        return Toggle(isOn: binding(for: target.id)) {
            HStack {
                Image(systemName: target.rule.symbol).frame(width: 22).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.rule.appName)
                    Text(locked ? "앱이 실행 중이에요. 종료한 뒤 정리할 수 있어요" : target.rule.note)
                        .font(.caption)
                        .foregroundStyle(locked ? .orange : .secondary)
                }
                Spacer()
                Text(empty ? "없음" : target.bytes.formattedBytes)
                    .monospacedDigit()
                    .foregroundStyle(empty ? .secondary : .primary)
            }
        }
        .disabled(locked || empty)
    }

    private func binding(for id: String) -> Binding<Bool> {
        Binding(
            get: { selection.contains(id) },
            set: { isOn in if isOn { selection.insert(id) } else { selection.remove(id) } })
    }

    private func isLocked(_ target: CacheTarget) -> Bool {
        DesignCaches.isLocked(target.rule, runningBundleIDs: runningIDs)
    }

    private func refreshRunning() {
        // Only apps with a Dock icon count. Vendors keep background helpers running all the time
        // (Figma's font agent, Creative Cloud's sync services), and those don't hold these caches open.
        runningIDs = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier)
        selection = selection.filter { id in selectable.contains { $0.id == id } }
    }

    private func load() {
        isLoading = true
        refreshRunning()
        Task.detached {
            // Tools that aren't on this Mac have no cache folders; leave them out. Biggest first.
            let measured = DesignCaches.rules.map { DesignCaches.measure($0) }
                .filter { !$0.folders.isEmpty }
                .sorted { $0.bytes > $1.bytes }
            await MainActor.run {
                targets = measured
                // Preselect everything that is safe to clear right now.
                selection = Set(selectable.map(\.id))
                isLoading = false
            }
        }
    }

    private func clear() {
        refreshRunning()
        let chosen = selectedTargets
        let freed = chosen.reduce(0) { $0 + $1.bytes }
        isLoading = true
        Task.detached {
            let failed = chosen.flatMap { DesignCaches.empty($0) }
            await MainActor.run {
                message = failed.isEmpty
                    ? "\(freed.formattedBytes)를 정리했어요"
                    : "정리했지만 \(failed.count)개 항목은 사용 중이라 남겨뒀어요"
                onFinish()
                load()
            }
        }
    }
}
