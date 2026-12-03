# 두두 (Dudu)

터미널 없이 맥 저장 공간을 정리하는 작은 SwiftUI 앱입니다.

- **개요**: 디스크 사용량 한눈에 보기
- **캐시 정리**: 다시 생기는 캐시·로그를 미리 보고 정리 (실제 정리는 확인 후에만)
- **큰 폴더**: 어떤 폴더가 큰지 탐색하고 Finder에서 열기
- **설치 파일**: Downloads의 .dmg/.pkg/.exe/.iso를 골라 휴지통으로 이동
- **앱 삭제**: 앱과 함께 남는 설정·캐시까지 골라서 휴지통으로. 앱을 창이나 Dock 아이콘에 끌어다 놓아도 돼요. 이미 지운 앱이 남긴 찌꺼기도 찾아줘요
- **캐시 정리**: 간편 정리는 Adobe·Figma·Sketch·Canva·Affinity·Blender·Cinema 4D·Rhino·DaVinci Resolve·CapCut 등 21가지 캐시를 앱별로 보고 정리 (이 맥에 있는 것만 보이고, 앱이 실행 중이면 잠김). 세부 정리는 Mole로 시스템 전체의 캐시·로그를 미리 보고 정리
- **스크린샷**: 스크린샷과 화면 기록을 월별로 모아 보고, 오래된 것만 골라 휴지통으로 (저장 위치를 바꿨어도, 다른 폴더를 직접 추가해도 찾아요)
- **압축 파일**: 원본 폴더가 그대로 남아 있는 .zip만 찾아서 정리

**백그라운드 도우미** (설정 ⌘, 에서 켜기): 두두를 열지 않아도
- 앱을 휴지통에 버리면 "남은 설정·캐시도 정리할까요?" 알림을 보내요. [정리하기] 후에도 [되돌리기]로 돌려놓을 수 있어요. 앱이 만든 데이터는 건드리지 않아요.
- 앱 캐시, 오래된 스크린샷, 설치 파일이 쌓이거나 저장 공간이 부족하면 알려줘요 (같은 알림은 일주일에 한 번).
- 처음 켤 때 알림 허용 창이 뜨면 **허용**을 눌러 주세요. 놓쳤다면 시스템 설정 → 알림 → 두두 도우미에서 켤 수 있어요.

휴지통으로 옮긴 뒤에는 안내의 **되돌리기**나 **⌘Z**로 바로 되돌릴 수 있고, 목록에서 **스페이스바**를 누르면 미리 보기가 열려요.

정리 엔진으로 [Mole](https://github.com/tw93/Mole)을 앱 안에 포함하고 있어서 따로 설치할 것이 없습니다.

## 설치

1. `Dudu.zip`을 받아 압축을 풀고 `Dudu.app`을 응용 프로그램 폴더로 옮깁니다. (예전 이름인 `DiskTidy.app`이 있으면 지워도 됩니다.)
2. 처음 한 번은 **우클릭 → 열기 → 열기**로 실행합니다. (Apple 공증을 받지 않은 앱이라 그냥 더블클릭하면 막힙니다.)
3. "손상되었다"고 나오면 터미널에서 `xattr -dr com.apple.quarantine /Applications/Dudu.app` 후 다시 엽니다.

요구 사항: macOS 14 이상, Apple Silicon 맥.

## 빌드

Xcode 없이 Command Line Tools만으로 빌드합니다.

```sh
brew install mole   # MOLE_VERSION에 적힌 버전이 필요합니다
./build.sh            # build/Dudu.app 생성 (파서 점검 포함)
./build.sh --install  # /Applications에 설치
```

앱 아이콘 원본(`Resources/AppIcon/Mole-AppIcon2.png`)을 바꿨다면 `scripts/make-icon.py`로
`Resources/AppIcon.icns`를 다시 만드세요 (Pillow 필요). macOS 아이콘 비율에 자동으로 맞춰집니다.

`build.sh`는 SwiftPM 대신 `swiftc`를 직접 씁니다. 일부 Command Line Tools 설치본에서 SwiftPM과
Foundation 모듈이 깨지는 문제를 피하기 위해서입니다.

Mole 버전을 올릴 때는 `MOLE_VERSION`을 바꾸고 `./build.sh`가 파서 점검을 통과하는지, 앱의
미리 보기 화면이 제대로 나오는지 확인하세요. 앱은 Mole의 텍스트 출력을 읽기 때문에 출력 형식이 바뀌면
깨질 수 있습니다.

## 라이선스

GNU General Public License v3.0. 전문은 [LICENSE](LICENSE), 포함된 서드파티 소프트웨어는
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 보세요.
