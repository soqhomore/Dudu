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

---

# v1.1 추가 설계 (2026-12-02)

세 화면을 사이드바에 추가. 공통 원칙: 목록 → 사용자가 선택 → 확인 → 실행.

## 디자인 툴 캐시
- 앱별 규칙(이름, 경로 패턴, 실행 중 확인용 번들 ID)으로 용량 표시
- 규칙: Adobe(미디어 캐시·Peak Files·Caches/Adobe·Caches/com.adobe.*·Camera Raw 캐시), Figma(DesktopProfile/*/Cache·Code Cache·GPUCache·Dawn*), Sketch
- 1.5에서 추가: Canva, Affinity, Pixelmator Pro, Blender, Cinema 4D(_assetcache·Redshift), Rhino(Preview·Texture 캐시), TouchDesigner(FontCache), UltiMaker Cura, DaVinci Resolve(CacheClip), Final Cut Pro(앱 캐시만), CapCut(썸네일·파형·미리 보기 하위 폴더만; cloudDraft·effect 제외), Spline, Framer, Principle, Zeplin, Miro, Notion. Xmind는 디자인 툴이 아니라서 뺐다.
- 경로 출처: 각 앱 문서와 Homebrew cask의 zap 목록. Electron 앱은 Chromium 캐시 폴더(Cache·Code Cache·GPUCache·Dawn*)만 지운다.
- 안전 검사(CoreChecks): 모든 경로의 어느 한 단계 이름에 cache가 들어가야 하고(예외: Adobe Peak Files), autosave·backup·cloudDraft·Projects·IndexedDB·Local Storage·effect·Documents가 들어간 경로는 금지.
- 화면에는 이 맥에서 캐시 폴더를 찾은 툴만 크기순으로 보인다.
- Blender·C4D는 확실한 사용자 캐시 경로가 없어 제외 (추측 경로로 지우지 않음)
- 캐시는 다시 생기므로 **영구 삭제**(휴지통으로 보내면 공간이 안 생김). 폴더 자체가 아니라 폴더 안의 내용만 삭제
- 해당 앱이 실행 중이면 그 규칙은 비활성화하고 "앱을 종료하세요" 표시

## 스크린샷·화면 기록
- 위치: `defaults read com.apple.screencapture location`(없으면 ~/Desktop) + Desktop·Downloads·Documents·Pictures
- 판별: xattr `com.apple.metadata:kMDItemIsScreenCapture` 있음, 또는 이름이 `스크린샷`/`Screenshot`/`Screen Shot`/`화면 기록`/`Screen Recording`으로 시작
- 월별로 묶어서 표시하고 "30일 지난 것 선택" 버튼 제공. **휴지통으로** 이동

## 원본이 있는 압축 파일
- Desktop·Downloads·Documents의 .zip 목록에서 zip 중앙 디렉터리를 직접 읽음 (외부 명령 없음)
- 원본 후보 폴더: zip과 같은 폴더(D), D/<zip 이름>
- zip 안의 모든 파일(`__MACOSX`, `.DS_Store` 제외)이 후보 폴더에 **같은 경로·같은 크기**로 있을 때만 "원본 있음"
- ZIP64나 이름 인코딩이 맞지 않으면 일치 안 함으로 처리 (안전한 쪽으로 판단). **휴지통으로** 이동

---

# 1.3 설계: Pearcleaner 대체 1단계 (2026-12-02)

## 범위
앱 완전 삭제, 드래그 앤 드롭, 지운 앱의 찌꺼기 찾기, 실행 취소, 스페이스바 미리 보기.
2단계(휴지통 감지 도우미, Finder 우클릭, 안 쓰는 앱)와 3단계(Steam, Intel 코드 제거)는 다음에.

## 결정
- **Mole `uninstall`을 쓰지 않음**: 앱 하나 미리 보기에 약 40초, 일부 항목 "검토만", 실행 중 질문이 있음. Swift로 정해진 위치만 확인하는 방식으로 직접 구현
- Pearcleaner 코드는 참고하지 않음 (Apache 2.0 + Commons Clause는 GPL-3.0과 호환되지 않음)
- 삭제는 모두 휴지통으로. 권한이 필요한 앱(관리자 소유)은 `NSWorkspace.recycle`로 Finder에 맡겨 비밀번호를 묻게 함
- 대상에서 제외: `com.apple.*` 앱, 두두 자신, Steam 게임(Steam 기능에서 따로 다룸)

## 앱별 남은 파일 (~/Library 기준)
| 분류 | 위치 | 일치 기준 | 기본 선택 |
|---|---|---|---|
| 캐시 | Caches, Logs, HTTPStorages, WebKit | 번들 ID(또는 `ID.`로 시작), 캐시·로그는 앱 이름 일치도 | 선택 |
| 설정 | Preferences(`ID.plist`, `ID.*.plist`, ByHost), Saved Application State, Cookies | 번들 ID | 선택 |
| 백그라운드 | LaunchAgents | 파일 이름이 번들 ID로 시작 | 선택 |
| 사용자 데이터 | Application Support, Containers, Application Scripts, Group Containers | 번들 ID, Application Support는 앱 이름 일치도 | **선택 안 함** (앱으로 만든 파일이 있을 수 있음) |

## 지운 앱의 찌꺼기
- 위 위치에서 이름이 역도메인 형식(`com.회사.앱`, 3단 이상)인 항목만 후보
- 아래면 제외: `com.apple.*`, 설치된 앱 ID와 앞부분이 겹침, LaunchServices가 그 ID의 앱을 알고 있음, **같은 회사(앞 2단)의 앱이 설치되어 있음** (공용 파일일 수 있어서 보수적으로)
- 번들 ID별로 묶어서 보여주고, 기본 선택 없음

## 실행 취소
- 휴지통으로 옮긴 직후 하단에 "n개를 휴지통으로 옮겼어요 · 되돌리기" 안내, ⌘Z도 지원
- 원래 위치에 같은 이름이 새로 생겼으면 덮어쓰지 않고 실패로 알림

## 미리 보기·단축키
- 목록에서 스페이스바로 Quick Look, ⌘⌫로 휴지통

---

# 1.4 설계: 백그라운드 도우미 (2026-12-03)

## 목적
두두를 열지 않아도 (1) 앱을 휴지통에 버리면 남은 파일 정리를 제안하고 (2) 쌓이는 것을 알려준다.
메뉴 막대 아이콘은 만들지 않는다. 남은 용량 표시는 다른 앱과 차별점이 없고, 알림만으로 충분하다.

## 구조
- `Dudu.app/Contents/Library/LoginItems/DuduHelper.app`: Dock 아이콘 없는 작은 앱(LSUIElement)
- 두두 설정(⌘,)에서 켜고 끔. `SMAppService.loginItem`으로 로그인 시 자동 실행
- 설정 공유: UserDefaults suite `io.github.soqhomore.dudu.shared`
- 알림을 누르면 `dudu://` 링크로 두두의 해당 화면이 열림

## 앱 삭제 뒷정리
- `/Applications`, `~/Applications`를 FSEvents로 감시 (전체 디스크 접근 권한 불필요)
- 변화가 생기면 3초 기다렸다가 다시 스캔. **경로가 사라졌고 같은 번들 ID의 앱이 어디에도 없을 때만** "삭제됨"으로 판단
  (앱 업데이트처럼 지웠다가 다시 생기는 경우, 다른 폴더로 옮긴 경우는 제외)
- 남은 파일 중 기본 선택 항목(캐시·설정·백그라운드)이 있으면 알림:
  "Figma를 지웠네요. 남은 설정·캐시 315MB도 정리할까요?" [정리하기] [두두에서 보기]
- [정리하기]는 기본 선택 항목만 휴지통으로. **앱 데이터는 절대 자동으로 건드리지 않음**
- 정리 후 "315MB를 휴지통으로 옮겼어요" 알림에 [되돌리기]

## 쌓이는 것 알림
- 로그인 시와 6시간마다 확인. 같은 종류는 **7일에 한 번**만
| 종류 | 기준 | 누르면 |
|---|---|---|
| 디자인 툴 캐시 | 합계 2GB 이상 | 디자인 툴 캐시 화면 |
| 스크린샷 | 30일 지난 것 50개 이상 또는 1GB 이상 | 스크린샷 화면 |
| 설치 파일 | Downloads에 1GB 이상 | 설치 파일 화면 |
| 디스크 부족 | 남은 공간 10% 미만 | 개요 화면 |

## 1.5 캐시 정리 합치기

- 사이드바의 "디자인 툴 캐시"를 없애고 "캐시 정리" 안에 두 갈래로 나눴다.
  - **간편 정리**(기본): 앱별 캐시 목록(지원 앱 21개). 앱 단위로 켜고 끄면 끝.
  - **세부 정리**: Mole `clean --dry-run` 미리 보기 표 → 정리. 시스템 전체의 캐시·로그를 항목별로 본다.
- 도우미 알림 링크 `dudu://pane/designCaches`는 캐시 정리(간편 정리)로 연다. 이전 버전 도우미와의 호환용.

### 1.5 안전 보강

- 간편 정리는 심볼릭 링크인 캐시 폴더를 건너뛴다(링크 대상이 외장 드라이브나 프로젝트 폴더일 수 있음).
- 도우미는 앱이 감시 폴더에서 사라져도, 시스템(LaunchServices)이 휴지통 밖 다른 위치에서 같은 번들 ID 앱을 알면 삭제로 보지 않는다.
- 압축 파일의 중앙 디렉터리가 64MB를 넘으면 읽지 않고 "일치 없음"으로 본다.
