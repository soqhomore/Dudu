import SwiftUI

@main
struct DuduApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var router = AppRouter()
    @StateObject private var trash = TrashCoordinator()

    init() {
        // Launched as a bare binary (not via Finder) the app would otherwise stay a background process.
        NSApplication.shared.setActivationPolicy(.regular)
        HelperService.refreshAfterUpdate()
    }

    var body: some Scene {
        WindowGroup("두두") {
            ContentView()
                .frame(minWidth: 760, minHeight: 480)
                .environmentObject(router)
                .environmentObject(trash)
                .onAppear { appDelegate.router = router }
                // Notification links reuse the open window instead of opening another.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .windowResizability(.contentMinSize)
        .commands { TrashUndoCommands(trash: trash) }

        Settings {
            SettingsView()
        }
    }
}

enum Pane: String, CaseIterable, Identifiable {
    case overview = "개요"
    case clean = "캐시 정리"
    case folders = "큰 폴더"
    case installers = "설치 파일"
    case designCaches = "디자인 툴 캐시"
    case screenshots = "스크린샷"
    case archives = "압축 파일"
    case apps = "앱 삭제"

    var id: Self { self }

    /// The pane named in a `dudu://pane/<name>` link from a helper notification.
    init?(link: String) {
        let byLink: [String: Pane] = [
            "overview": .overview, "clean": .clean, "apps": .apps, "designCaches": .designCaches,
            "screenshots": .screenshots, "archives": .archives, "installers": .installers, "folders": .folders,
        ]
        guard let pane = byLink[link] else { return nil }
        self = pane
    }

    static let sidebarOrder: [Pane] = [.overview, .clean, .apps, .designCaches, .screenshots, .archives, .installers, .folders]

    var symbol: String {
        switch self {
        case .overview: "internaldrive"
        case .clean: "sparkles"
        case .folders: "folder"
        case .installers: "shippingbox"
        case .designCaches: "paintpalette"
        case .screenshots: "camera.viewfinder"
        case .archives: "doc.zipper"
        case .apps: "xmark.app"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var trash: TrashCoordinator
    @State private var selection: Pane? = .overview
    @State private var usage = VolumeUsage.current()
    @State private var isDropTargeted = false

    var body: some View {
        NavigationSplitView {
            List(Pane.sidebarOrder, selection: $selection) { pane in
                Label(pane.rawValue, systemImage: pane.symbol)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .safeAreaInset(edge: .bottom) { sidebarFooter }
        } detail: {
            switch selection ?? .overview {
            case .overview: OverviewView(usage: $usage)
            case .clean: CleanView(onFinish: refreshUsage)
            case .folders: FoldersView()
            case .installers: InstallersView(onFinish: refreshUsage)
            case .designCaches: DesignCacheView(onFinish: refreshUsage)
            case .screenshots: ScreenshotsView(onFinish: refreshUsage)
            case .archives: ArchivesView(onFinish: refreshUsage)
            case .apps: AppsView(onFinish: refreshUsage)
            }
        }
        .overlay(alignment: .bottom) { UndoBanner() }
        .animation(.snappy, value: trash.lastBatch?.id)
        .animation(.snappy, value: trash.message)
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.contains(where: { $0.pathExtension == "app" }) else { return false }
            router.handleDropped(urls)
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(6)
                    .overlay { Label("여기에 놓으면 앱 삭제를 시작해요", systemImage: "xmark.app").font(.title3).padding().background(.regularMaterial, in: Capsule()) }
                    .allowsHitTesting(false)
            }
        }
        .onOpenURL { url in
            switch url.host() {
            case "pane": selection = Pane(link: url.lastPathComponent) ?? selection
            case "leftovers":
                selection = .apps
                router.showLeftovers = true
            default: break
            }
        }
        .onChange(of: router.openAppsPane) { _, open in
            if open { selection = .apps; router.openAppsPane = false }
        }
        .onChange(of: trash.lastBatch?.id) { _, _ in refreshUsage() }
        .alert("이 앱은 지울 수 없어요", isPresented: Binding(get: { router.dropError != nil }, set: { if !$0 { router.dropError = nil } })) {
            Button("확인") { router.dropError = nil }
        } message: {
            Text(router.dropError ?? "")
        }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let usage {
                ProgressView(value: usage.usedFraction)
                HStack(spacing: 6) {
                    MoleGlyph(size: 18)
                    Text("\(usage.available.formattedBytes) 사용 가능")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }

    private func refreshUsage() {
        usage = VolumeUsage.current()
    }
}

/// Shown in place of a pane's content when Mole is missing.
struct MoleMissingView: View {
    var body: some View {
        ContentUnavailableView {
            Label("정리 도구를 찾을 수 없어요", systemImage: "exclamationmark.triangle")
        } description: {
            Text("앱 파일이 손상되었을 수 있어요. 두두를 다시 받아 설치해 주세요.")
        }
    }
}
