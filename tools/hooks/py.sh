#!/usr/bin/env bash
# 훅용 파이썬 실행기: 윈도우는 보통 python, 맥은 python3 만 있다(윈도우의 python3 는 스토어 안내용 빈 껍데기일 수 있음).
# 실제로 돌아가는 파이썬 3 을 골라 인자를 그대로 넘긴다(표준 입력도 그대로).
for p in python python3; do
  if command -v "$p" >/dev/null 2>&1 && "$p" -c "import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)" >/dev/null 2>&1; then
    exec "$p" "$@"
  fi
done
echo "파이썬 3.9 이상을 찾을 수 없어요" >&2
exit 1
