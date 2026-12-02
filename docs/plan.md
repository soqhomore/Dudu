# DiskTidy Implementation Plan

**Goal:** design.md의 4개 화면을 가진 SwiftUI 맥 앱을 만들어 /Applications에 설치
**Architecture:** SwiftPM 패키지. `DiskTidyCore`(파싱·셸 실행, UI 없음) + `DiskTidy`(SwiftUI 앱). `build.sh`가 release 빌드 후 .app 번들 생성.
**Tech Stack:** Swift 6.0 (CommandLineTools, Xcode 없음), SwiftUI, macOS 14+
**Spec:** docs/design.md

## Global Constraints
- 삭제는 `mo clean` 또는 `FileManager.trashItem`만 사용. 영구 삭제 금지
- 모든 삭제 동작 전에 확인 알림
- mo 경로: /opt/homebrew/bin/mo

## Review Focus
1. mo 미설치 → 화면에 안내 문구, 크래시 금지
2. dry-run 출력의 ANSI 색 코드/모르는 줄 → 무시하고 파싱 가능한 줄만 표시
3. 크기 표기 단위 혼합(KB/MB/GB, "0B") → 모두 바이트로 변환
4. Downloads 접근 권한 거부 → 빈 목록 + 오류 문구
5. 긴 작업 중 UI 멈춤 → 비동기 실행 + 진행 표시

### Task 1: Core (파서 + 셸)
- `Shell.run(_ args: [String]) async throws -> String`
- `CleanParser.parse(_ output: String) -> CleanReport` (`items: [CleanItem(name, detail, bytes)]`, `potentialBytes`, `summary`)
- `SizeParser.bytes(_ s: String) -> Int64?` ("21.7MB"→22_754_099, "1.2GB", "61KB", "0B")
- `AnalyzeParser.parse(_ json: Data) throws -> [DiskEntry(name, path, size, isDir)]`
- `InstallerScanner.scan(root: URL) -> [InstallerFile]` (dmg/pkg/exe/iso/mpkg, 재귀)
- 검증: `swift run CoreChecks` 실행 파일이 위 Review Focus 2·3 포함 단정문 통과 (CLT에 XCTest 없음)

### Task 2: SwiftUI 앱 + 번들
- NavigationSplitView: 개요 / 캐시 정리 / 큰 폴더 / 설치 파일
- `build.sh` → `build/DiskTidy.app` (Info.plist 포함), `/Applications`로 복사
- 검증: 빌드 성공, 앱 실행 후 프로세스 확인
