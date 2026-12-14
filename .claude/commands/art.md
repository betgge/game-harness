---
description: 스프라이트 생성
---

요청: $ARGUMENTS
CLAUDE.md 의 아트 규칙대로 `python tools/art.py gen <id> "<영어 설명>"` (보스는 --scale 2, 공중은 --align center). art/raw/<id>.preview.png 를 직접 보고 판단, 이상하면 pixelize 로 다시 변환(사용량 0). 끝나면 `python tools/art.py audit` 와 `python tools/dev.py web`.
