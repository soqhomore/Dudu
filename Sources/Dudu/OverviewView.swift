import SwiftUI

struct OverviewView: View {
    @Binding var usage: VolumeUsage?

    var body: some View {
        Form {
            if let usage {
                Section("내장 디스크") {
                    Gauge(value: usage.usedFraction) {
                        Text("사용 중")
                    } currentValueLabel: {
                        Text(usage.usedFraction, format: .percent.precision(.fractionLength(0)))
                    }
                    .gaugeStyle(.linearCapacity)
                    .tint(usage.usedFraction > 0.9 ? .red : usage.usedFraction > 0.75 ? .orange : .accentColor)

                    LabeledContent("전체", value: usage.total.formattedBytes)
                    LabeledContent("사용 중", value: usage.used.formattedBytes)
                    LabeledContent("사용 가능", value: usage.available.formattedBytes)
                }
            } else {
                Text("디스크 정보를 읽을 수 없어요.")
            }

            Section("빠른 안내") {
                Label("캐시 정리: 다시 생기는 캐시와 로그를 정리해요", systemImage: "sparkles")
                Label("큰 폴더: 어디에 용량이 쓰이는지 찾아요", systemImage: "folder")
                Label("설치 파일: 다 쓴 .dmg/.pkg를 휴지통으로 옮겨요", systemImage: "shippingbox")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("개요")
        .toolbar {
            Button("새로 고침", systemImage: "arrow.clockwise") {
                usage = VolumeUsage.current()
            }
        }
    }
}
