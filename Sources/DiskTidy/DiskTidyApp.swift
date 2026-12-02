import SwiftUI

@main
struct DiskTidyApp: App {
    init() {
        // Launched as a bare binary (not via Finder) the app would otherwise stay a background process.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("DiskTidy") {
            ContentView()
                .frame(minWidth: 760, minHeight: 480)
        }
        .windowResizability(.contentMinSize)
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

    var id: Self { self }

    static let basics: [Pane] = [.overview, .clean, .folders, .installers]
    static let forDesigners: [Pane] = [.designCaches, .screenshots, .archives]

    var symbol: String {
        switch self {
        case .overview: "internaldrive"
        case .clean: "sparkles"
        case .folders: "folder"
        case .installers: "shippingbox"
        case .designCaches: "paintpalette"
        case .screenshots: "camera.viewfinder"
        case .archives: "doc.zipper"
        }
    }
}

struct ContentView: View {
    @State private var selection: Pane? = .overview
    @State private var usage = VolumeUsage.current()

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("기본") {
                    ForEach(Pane.basics) { pane in Label(pane.rawValue, systemImage: pane.symbol) }
                }
                Section("디자이너용") {
                    ForEach(Pane.forDesigners) { pane in Label(pane.rawValue, systemImage: pane.symbol) }
                }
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
            }
        }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let usage {
                ProgressView(value: usage.usedFraction)
                Text("\(usage.available.formattedBytes) 사용 가능")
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
            Text("앱 파일이 손상되었을 수 있어요. DiskTidy를 다시 받아 설치해 주세요.")
        }
    }
}
