# MicMute

가벼운 macOS 메뉴바 마이크 음소거 앱. 어느 앱을 쓰고 있든 전역 단축키 한 번(기본 `⌃⌥M`)으로 마이크 입력을 끄고 켭니다. Dock 아이콘 없이 메뉴바에만 상주하며, 외부 의존성 없이 Swift + AppKit으로 만들었습니다.

## 주요 기능

- **마이크 입력 음소거 (CoreAudio)** — 시스템 기본 입력 장치(내장·외장·블루투스 마이크)의 하드웨어 음소거(`kAudioDevicePropertyMute`)와 입력 볼륨을 함께 0으로 내려 확실히 끕니다.
- **볼륨 복원** — 음소거 직전 입력 볼륨을 기억했다가 해제할 때 그대로 되돌립니다(기억된 값이 없으면 80%).
- **상태 동기화** — 기본 입력 장치 변경, 시스템 설정 등 외부에서 바뀐 볼륨·음소거도 리스너로 감지해 아이콘에 바로 반영합니다.
- **전역 단축키** — Carbon `RegisterEventHotKey`를 써서 손쉬운 사용(Accessibility) 권한 없이 동작합니다. 기본 `⌃⌥M`, 메뉴에서 원하는 조합으로 바꿀 수 있습니다.
- **HUD 피드백** — 토글하면 화면 하단 중앙에 "마이크 음소거됨 / 마이크 켜짐"이 0.8초간 떴다 사라집니다(포커스를 뺏지 않음).
- **메뉴바 아이콘** — 켜짐은 `mic.fill`, 음소거는 빨간 `mic.slash.fill` + `OFF`로 한눈에 구분됩니다.
- **로그인 시 자동 실행** — 메뉴에서 켜고 끌 수 있습니다(사용자 LaunchAgent).

## 요구 사항

- macOS 13 이상
- Xcode Command Line Tools (`xcode-select --install`) — `swiftc`, `codesign`

## 빌드 / 설치

```sh
git clone https://github.com/Taerande/mic-mute.git
cd mic-mute
./build.sh            # 스모크 테스트 → build/MicMute.app 빌드 → ad-hoc 서명
./build.sh --install  # 위 과정 + /Applications/MicMute.app 설치 후 실행
```

Xcode 프로젝트 없이 `swiftc`만으로 빌드합니다. 로컬 ad-hoc 서명이라 다른 Mac으로 옮긴 빌드는 Gatekeeper 경고가 날 수 있으니 각자 빌드해서 쓰는 것을 권장합니다.

## 사용법

| 동작 | 방법 |
|---|---|
| 음소거 / 해제 | `⌃⌥M` 또는 메뉴바 아이콘 → "마이크 음소거" |
| 단축키 변경 | 메뉴 → "단축키 설정..." → 원하는 조합을 누르면 바로 저장·적용 (예: `⌘⇧M`, `⌥Space`, `F5`) |
| 자동 실행 | 메뉴 → "로그인 시 자동 실행" 체크 |
| 종료 | 메뉴 → "종료" |

- 단축키는 보조키(⌘ ⌥ ⌃ ⇧)와 함께 눌러야 하며, F1~F20만 단독으로 쓸 수 있습니다. 설정 창에서 `Esc`는 취소입니다.
- 다른 앱과 충돌해 등록에 실패하면 안내 문구를 보여 주고 이전 단축키를 유지합니다.
- 자동 실행은 `~/Library/LaunchAgents/com.taerande.micmute.plist`를 만들고 지우는 방식입니다.

### 점검용 명령

```sh
/Applications/MicMute.app/Contents/MacOS/MicMute --probe              # 기본 입력 장치·볼륨·음소거 상태 출력 (상태 변경 없음)
/Applications/MicMute.app/Contents/MacOS/MicMute --probe --roundtrip  # 음소거 → 해제 후 볼륨 복원 확인
```

실행 로그는 `~/Library/Logs/MicMute.log`에 남습니다.

## 구조

```
Sources/Core.swift             음소거/복원 판단, 볼륨 기억, 단축키 모델·직렬화 (순수 로직)
Sources/AudioController.swift  CoreAudio 제어 + 속성 리스너
Sources/HotKey.swift           Carbon 전역 단축키
Sources/UI.swift               HUD, 단축키 설정 창, 로그인 항목
Sources/main.swift             메뉴바 앱
Tests/main.swift               Core 스모크 테스트 (build.sh가 먼저 실행)
```

## 라이선스

[MIT](LICENSE)
