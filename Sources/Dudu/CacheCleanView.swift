import SwiftUI

/// 캐시 정리: a quick, app-by-app clean first, and Mole's full itemized clean for those who want detail.
struct CacheCleanView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case quick = "간편 정리"
        case detailed = "세부 정리"
        var id: Self { self }
    }

    var onFinish: () -> Void

    @State private var mode: Mode = .quick

    var body: some View {
        Group {
            switch mode {
            case .quick: DesignCacheView(onFinish: onFinish)
            case .detailed: CleanView(onFinish: onFinish)
            }
        }
        .navigationTitle("캐시 정리")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("보기", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }
}
