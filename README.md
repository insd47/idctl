# idctl

Audient iD14 MkII를 Audient iD 앱 없이 macOS에서 제어하는 명령줄 도구입니다.

> Audient와 관계없는 비공식 도구입니다. Audient 전용 제어(광 입력 모드)는 [monix](https://github.com/sKuhLight/monix)가 리버스 엔지니어링한 프로토콜을 따르며, iD14 MkII 한 대에서만 확인했습니다.

## 요구 사항

- macOS 15 이상
- Audient iD14 MkII (VID `0x2708`, PID `0x0008`)
- Audient iD 앱이 실행 중이지 않아야 합니다. iD 앱은 USB 장치를 계속 열어 두므로, 실행 중이면 `idctl`이 장치를 열 수 없습니다.

## 설치

```sh
swift build -c release
cp .build/release/idctl /usr/local/bin/
```

## 사용법

```sh
# 샘플레이트, 클럭, 광 입력, 메인 믹스 상태를 표시합니다
idctl status

# 광 입력으로 S/PDIF 신호를 받고, 그 신호에 클럭을 맞춥니다
idctl optical-mode spdif
idctl clock optical

# 광 입력(Digi 1, 2)을 메인 출력으로 0dB로 보냅니다. off는 send를 끕니다
idctl mixer digi1 main-left 0
idctl mixer digi2 main-right 0

# 현재 광 입력 모드와 믹서 설정을 저장하고, 장치를 다시 연결한 뒤 그대로 적용합니다
idctl save ~/.config/idctl/default.json
idctl apply ~/.config/idctl/default.json

# 장치 연결, 광 신호, 클럭이 바뀔 때마다 JSON 한 줄을 출력합니다
idctl watch
```

각 명령의 인자는 `idctl help <명령>`으로 확인해 주십시오.

장치를 다시 연결하면 믹서와 광 입력 모드가 공장 초기값으로 돌아갑니다. 연결할 때마다 `idctl apply`로 설정을 복원해야 합니다.

## 구조

```
Sources/idctl/
├── Idctl.swift          # 명령 목록
├── ID14.swift           # iD14 MkII의 제어 항목과 USB 요청
├── Commands/            # 명령별 구현
├── CoreAudio/           # 샘플레이트와 클럭 소스(CoreAudio)
└── USB/                 # USB 제어 요청과 장치 연결 알림(IOUSBHost, IOKit)
```

측정한 장치 동작과 설계의 근거는 [docs/DESIGN.md](docs/DESIGN.md)에 정리했습니다.
