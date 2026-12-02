# DiskTidy 설계 (2026-12-02)

## 목적
터미널 없이 맥 용량을 직접 관리할 수 있는 개인용 GUI. 애플 기본 SwiftUI 모양.

## 목표 / 비목표
- 목표: 남은 용량 확인, 캐시 미리보기·정리, 큰 폴더 탐색, Downloads 설치파일 정리
- 비목표: 자체 삭제 로직, 배포·서명, 디자인 커스터마이징
- 안티 목표: 사용자 확인 없이 지우는 것, 영구 삭제

## 방식
- 고려한 것: (1) SwiftUI 앱 + Mole CLI 호출 ← 선택, (2) SwiftUI로 삭제 로직 직접 구현, (3) 웹 UI
- 선택 이유: 삭제는 이미 검증된 Mole에 맡겨 위험을 줄이고, 앱은 네이티브로 가볍게 유지
- Xcode 없음 → Swift Package(executable) 빌드 후 스크립트로 .app 번들 생성

## 화면 (NavigationSplitView 사이드바)
1. 개요: 디스크 사용량 Gauge + 수치 (FileManager volume 정보)
2. 캐시 정리: `mo clean --dry-run` → 항목 표 + 예상 용량, [정리하기]는 확인 알림 후 `mo clean`
3. 큰 폴더: `mo analyze --json <경로>` → 크기순 목록, 더블클릭 시 하위로 이동, Finder에서 보기
4. 설치 파일: ~/Downloads 아래 dmg/pkg/exe/iso 목록, 선택 항목만 휴지통으로 (`FileManager.trashItem`)

## 빌더 재량
- 출력 파싱 세부, 레이아웃 간격, 아이콘(SF Symbols)
