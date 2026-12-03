import ServiceManagement
import SwiftUI

/// Settings (⌘,): turning the background helper on and choosing what it may do.
struct SettingsView: View {
    @AppStorage(HelperSettings.watchUninstallsKey, store: HelperSettings.defaults) private var watchUninstalls = true
    @AppStorage(HelperSettings.nudgesKey, store: HelperSettings.defaults) private var nudges = true
    @State private var status = HelperService.status
    @State private var errorText: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: setHelper)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("백그라운드 도우미")
                        Text("두두를 열지 않아도 로그인할 때부터 조용히 지켜보다가 알림으로 알려줘요.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if status == .requiresApproval {
                    HStack {
                        Label("시스템 설정에서 허용해야 켜져요", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("로그인 항목 열기") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let errorText {
                    Label(errorText, systemImage: "xmark.octagon").foregroundStyle(.red)
                }
            }

            Section("도우미가 할 일") {
                Toggle(isOn: $watchUninstalls) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("앱 삭제 뒷정리")
                        Text("앱을 휴지통에 버리면 남은 설정·캐시를 정리할지 물어봐요. 앱이 만든 데이터는 건드리지 않아요.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $nudges) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("쌓이는 것 알림")
                        Text("디자인 툴 캐시 2GB, 30일 지난 스크린샷 50개, 설치 파일 1GB를 넘거나 남은 공간이 10% 아래면 알려줘요. 같은 알림은 일주일에 한 번만.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(status != .enabled)
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = HelperService.status
        }
    }

    private func setHelper(_ on: Bool) {
        errorText = nil
        do {
            try on ? HelperService.enable() : HelperService.disable()
        } catch {
            errorText = on ? "도우미를 켜지 못했어요: \(error.localizedDescription)" : "도우미를 끄지 못했어요: \(error.localizedDescription)"
        }
        status = HelperService.status
    }
}

enum HelperService {
    private static var service: SMAppService { SMAppService.loginItem(identifier: HelperSettings.helperBundleID) }

    static var status: SMAppService.Status { service.status }

    static func enable() throws {
        try service.register()
        HelperSettings.defaults.set(helperStamp, forKey: registeredStampKey)
    }

    static func disable() throws { try service.unregister() }

    private static let registeredStampKey = "helperRegisteredStamp"

    /// Changes whenever the helper binary is replaced, even by a reinstall of the same version.
    private static var helperStamp: String {
        let binary = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LoginItems/DuduHelper.app/Contents/MacOS/DuduHelper")
        let modified = (try? binary.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return "\(modified.timeIntervalSince1970)"
    }

    /// macOS pins a login item to the code signature it had when registered. Dudu is ad-hoc signed,
    /// so every reinstall changes that signature and launchd refuses the new helper
    /// (OS_REASON_CODESIGNING). Registering again after a reinstall records the new signature.
    static func refreshAfterUpdate() {
        guard status == .enabled,
              HelperSettings.defaults.string(forKey: registeredStampKey) != helperStamp
        else { return }
        try? service.unregister()
        try? enable()
    }
}
