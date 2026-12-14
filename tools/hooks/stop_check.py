"""Claude Code 훅: Claude 가 '끝났다'고 멈추기 전에, 게임 코드가 마지막 점검 이후 바뀌었으면 빠른 점검을 돌린다.
실패하면 멈추지 못하게 하고(종료 코드 2) 이유를 알려 준다. 통과하면 녹화가 UI 게임 탭에 뜬다."""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
try:
    data = json.load(sys.stdin)
except Exception:
    data = {}
if data.get("stop_hook_active"):
    sys.exit(0)  # 무한 반복 방지
import dev  # noqa: E402
last = ROOT / "out" / ".last_check"
if last.exists() and last.read_text(encoding="utf-8").strip() == dev.source_fingerprint():
    sys.exit(0)
r = subprocess.run([sys.executable, str(ROOT / "tools" / "dev.py"), "check", "--quick"], cwd=str(ROOT),
                   capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=280)
if r.returncode != 0:
    tail = [l for l in r.stdout.splitlines() if not l.startswith("@@")][-25:]
    sys.stderr.write("게임 코드가 바뀌었는데 점검이 실패했어요. 고친 뒤 끝내세요:\n" + "\n".join(tail))
    sys.exit(2)
sys.exit(0)
