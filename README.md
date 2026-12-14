# 게임 하네스 — 슬롯바운드식 1인 AI 게임 개발 환경

LÖVE2D + Lua 로 만드는 2D 픽셀 게임을, AI(Claude·Codex)가 코딩하고 사람이 방향만 잡도록 짜 둔 개발 환경입니다.
예제 게임: 슬롯을 돌려 유닛을 소환하고, 필드에서 영웅을 움직이며 몰려오는 몬스터와 싸우는 게임.

## 처음 한 번

### 공통으로 필요한 것
- **LÖVE 11.5** (게임 엔진)
- **파이썬 3.10~3.13** (도구·통제 UI. 3.12 권장 — 픽셀 변환 패키지가 3.14 를 아직 지원하지 않음)
- **Node.js 18 이상** (웹 빌드 = 통제 UI 게임 탭에서 브라우저로 플레이)
- 선택: `ffmpeg`(효과음 변환), `agy`·Codex(그림 생성 — 각자 구독 로그인), ElevenLabs 키(효과음)

### 윈도우
```powershell
winget install love2d.love2d
winget install Python.Python.3.12
winget install OpenJS.NodeJS.LTS
pip install --user -r requirements.txt
cd tools/web; npm install; cd ../..
```

### 맥 (macOS)
```bash
brew install --cask love          # 또는 love2d.org 에서 받은 love.app 을 /Applications 로
brew install python@3.12 node
python3.12 -m pip install --user -r requirements.txt
(cd tools/web && npm install)
```
- 맥에서는 명령의 `python` 을 `python3`(또는 `python3.12`)로 바꿔 쓰면 됩니다. 예: `python3 tools/ui.py`
- 픽셀 변환 패키지(`pixel-snapper`)는 **애플 실리콘(M1 이후)** 용만 있습니다. 인텔 맥에서는 그림 변환 도구만 안 되고, 게임·테스트·통제 UI 는 됩니다.
- LÖVE 를 다른 곳에 두었으면 `.env` 에 `LOVE_PATH=/경로/love.app` 을 적습니다.
- 처음 `love.app` 을 열 때 "확인되지 않은 개발자" 경고가 뜨면 Finder 에서 love.app 을 오른쪽 클릭 → 열기 를 한 번 해 줍니다.
- `dev.py build` 는 맥에서 `dist/<이름>/<이름>.app` 을 만듭니다(윈도우는 `.exe`).

### 둘 다
1. `.env.example` 을 `.env` 로 복사하고 **직접** 값을 채웁니다(효과음을 쓸 때만 `ELEVENLABS_API_KEY`). 키는 AI 에게 주지 마세요. `.env` 는 깃에 올라가지 않습니다.
2. 그림 생성기는 각자 로그인된 구독을 씁니다: agy(구글 로그인, 나노 바나나) → 막히면 Codex(ChatGPT 로그인). 유료 API 는 쓰지 않습니다.
3. 잘 깔렸는지: `python tools/dev.py test` (맥은 `python3 ...`) → "결과: 통과 …" 가 나오면 됩니다. 이어서 `python tools/dev.py web` 으로 웹 빌드를 만든 뒤 통제 UI 를 엽니다.

## 통제 UI (메인 화면)
```
python tools/ui.py
```
→ http://127.0.0.1:8790 이 열립니다. 위쪽 탭으로 화면을 고릅니다.

| 탭 | 하는 일 |
|---|---|
| 🎮 게임 | 화면 배치 3종(기본·확대 카메라·던전) 중 골라 브라우저에서 바로 플레이 · AI 가 테스트할 때마다 갱신되는 **자동 플레이 녹화** · 최근 테스트 결과 · 시뮬 승률 |
| 🖼️ 그림 | 설명을 넣으면 생성 → 픽셀 변환 → 게임에 넣기 → 장부까지 단계별 진행 표시. 기준 그림 등록·규격 검사 |
| 🔊 효과음 | ElevenLabs 로 효과음 생성 → ogg 변환 → 게임에 넣기 |
| ✅ 점검·빌드 | 테스트·시뮬·스크린샷 비교·녹화, 윈도우/웹 빌드, 튕김 로그, 에셋 장부·스팀 AI 고지 |
| 🗂️ 작업 기록 | UI 에서 누른 작업 + 터미널에서 AI 가 돌린 작업이 모두 보입니다 |

## 주요 명령
| 명령 | 설명 |
|---|---|
| `python tools/dev.py check` | 완료 조건: 테스트 → 밸런스 시뮬 → 스크린샷 비교 → 자동 플레이 녹화 |
| `python tools/dev.py replay` | 15초 자동 플레이를 `out/replay.gif` 로 녹화(UI 게임 탭에 뜸) |
| `python tools/dev.py sim -n 1000` | 1000판 자동 플레이로 승률·웨이브별 탈락률 |
| `python tools/dev.py web` / `build` | 웹 빌드(게임 탭용, 모든 화면 배치) / 윈도우 실행 파일 |
| `python tools/dev.py sim --endless` | 무한 모드 시뮬(라운드 분포·메달 도달률·카드별 성적) |
| `python tools/dev.py run --sandbox elf` | 테스트 맵: 캐릭터를 골라 필드를 눌러 소환해 싸움 확인 |
| `python tools/art.py gen <id> "..." --count 3` | 그림 후보 3장 → `art.py pick <id> <번호>` 로 하나 넣기 |
| `python tools/dev.py variants` | 화면 배치별 미리보기 그림(게임 탭 선택 카드) |
| `python tools/art.py gen <id> "<설명>"` | 그림 생성 + 픽셀 변환. 보스 `--scale 2`, 공중 `--align center` |
| `python tools/art.py style set <그림>` · `audit` · `restyle` | 기준 그림 등록 · 규격 검사 · 전부 다시 변환 |
| `python tools/sfx.py gen <이름> "<설명>"` | 효과음 생성 |
| `python tools/ledger.py check` / `report` | 에셋 출처 장부 점검 / 스팀 AI 고지 초안 |

Claude Code 슬래시 명령: `/check` `/test` `/balance` `/shot` `/play` `/art` `/sfx` `/feedback` `/build` `/ui`

## 그림 규격 (사용자가 정한 것)
- **픽셀 한 칸 크기만 통일**합니다. 모든 스프라이트는 1칸 = 1픽셀로 저장하고, 게임은 모든 그림을 같은 배율로 그립니다. 그림 크기는 자유라서 보스는 크게 만들 수 있습니다.
- 기준 물체 = 26칸(영웅 기사). 목표 칸 수로 줄이면서 생기는 약간의 뭉개짐은 의도한 것입니다.
- 색은 `art/palette.txt` 의 어둑한 21색으로 고정합니다.

## 자동 안전장치
- AI 가 `.lua` 를 고칠 때마다 자동 테스트를 돌리고, 실패하면 AI 에게 되돌려 고치게 합니다(`.claude/settings.json` 훅).
- AI 가 끝내려 할 때 코드가 바뀌었으면 빠른 점검을 돌리고, 실패하면 끝내지 못하게 막습니다.
- 규칙 문서: `CLAUDE.md`(Claude), `AGENTS.md`(Codex).

## 김민 대표(슬롯바운드) 환경과의 대응
| 슬롯바운드 | 이 하네스 |
|---|---|
| 코드 위주 엔진, AI 가 코드를 전부 작성 | LÖVE2D + Lua(발라트로와 같은 엔진), 에디터 없이 코드·데이터만 |
| Copilot → Codex → Claude | Claude Code(`CLAUDE.md`) + Codex(`AGENTS.md`) 둘 다 같은 규칙으로 |
| 제미나이 나노 바나나로 그림 | agy(나노 바나나) → 막히면 Codex 그림 생성 |
| 픽셀 스내퍼로 진짜 픽셀 아트 변환 | `pixel-snapper` + 기준 칸 수·팔레트·규격 검사 |
| ElevenLabs 효과음 + 산 에셋 | `tools/sfx.py` (gen / add) |
| 고칠 때마다 자동 테스트, 스크린샷 픽셀 검사 | 훅 + `dev.py check`(테스트·시뮬·골든 이미지 비교·녹화) |
| AI 규칙 문서 | `CLAUDE.md` 의 완료 조건·금지·교훈 기록 |
| 데모 → 열성 플레이어 피드백 | `feedback/backlog.md` + `/feedback` |
| 스팀 AI 사용 고지 | `assets_ledger.json` → `docs/steam_ai_disclosure.md` |
