import SwiftUI

struct CleanView: View {
    var onFinish: () -> Void

    @State private var report: CleanReport?
    @State private var isRunning = false
    @State private var statusText = ""
    @State private var errorText: String?
    @State private var confirming = false
    @State private var lastResult: String?

    var body: some View {
        Group {
            if !Shell.isMoleInstalled {
                MoleMissingView()
            } else if let report {
                reportTable(report)
            } else if isRunning {
                ProgressView(statusText)
            } else {
                ContentUnavailableView {
                    Label("정리할 항목을 확인해 보세요", systemImage: "sparkles")
                } description: {
                    Text("미리 보기는 아무것도 지우지 않아요.")
                } actions: {
                    Button("미리 보기", action: preview).buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("캐시 정리")
        .toolbar {
            if isRunning { ProgressView().controlSize(.small) }
            Button("미리 보기", systemImage: "eye", action: preview)
                .disabled(isRunning || !Shell.isMoleInstalled)
            Button("정리하기", systemImage: "trash") { confirming = true }
                .disabled(isRunning || report?.cleanableItems.isEmpty != false)
        }
        .confirmationDialog("캐시를 정리할까요?", isPresented: $confirming) {
            Button("정리하기", role: .destructive, action: clean)
        } message: {
            Text("미리 보기에 나온 캐시와 로그를 지워요. 문서·사진·설정은 건드리지 않아요.\n예상 용량: \(report?.potentialBytes?.formattedBytes ?? "알 수 없음")")
        }
        .alert("실행 중 문제가 생겼어요", isPresented: .constant(errorText != nil)) {
            Button("확인") { errorText = nil }
        } message: {
            Text(errorText ?? "")
        }
    }

    private func reportTable(_ report: CleanReport) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(lastResult ?? "정리 가능: \(report.potentialBytes?.formattedBytes ?? "-") · \(report.cleanableItems.count)개 항목")
                    .font(.headline)
                Spacer()
                if isRunning { Text(statusText).foregroundStyle(.secondary) }
            }
            .padding()

            Table(report.items) {
                TableColumn("분류", value: \.section).width(min: 100, ideal: 130)
                TableColumn("항목") { item in
                    Label(item.name, systemImage: item.skipped ? "minus.circle" : "checkmark.circle")
                        .foregroundStyle(item.skipped ? .secondary : .primary)
                }
                TableColumn("내용", value: \.detail)
                TableColumn("크기") { item in
                    Text(item.bytes?.formattedBytes ?? "")
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(80)
            }
        }
    }

    private func preview() {
        run(status: "확인하는 중…", args: ["clean", "--dry-run"]) { output in
            report = CleanParser.parse(output)
            lastResult = nil
        }
    }

    private func clean() {
        run(status: "정리하는 중…", args: ["clean"]) { output in
            let result = CleanParser.parse(output)
            lastResult = result.summary.isEmpty ? "정리를 마쳤어요" : "완료 · \(result.summary)"
            report = result
            onFinish()
        }
    }

    private func run(status: String, args: [String], then handle: @escaping (String) -> Void) {
        isRunning = true
        statusText = status
        Task {
            do {
                let output = try await Shell.mole(args)
                handle(output)
            } catch {
                errorText = error.localizedDescription
            }
            isRunning = false
        }
    }
}
