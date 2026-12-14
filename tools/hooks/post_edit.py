"""Claude Code 훅: 게임 코드(.lua)를 고칠 때마다 자동 테스트. 실패하면 Claude 에게 되돌려 고치게 한다(종료 코드 2)."""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
path = (data.get("tool_input") or {}).get("file_path") or ""
p = Path(path)
if p.suffix != ".lua" or "game" not in p.parts:
    sys.exit(0)
r = subprocess.run([sys.executable, str(ROOT / "tools" / "dev.py"), "test"], cwd=str(ROOT),
                   capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=110)
if r.returncode != 0:
    fails = [l for l in r.stdout.splitlines() if l.startswith(("FAIL", "결과", "ERROR"))]
    sys.stderr.write("자동 테스트 실패 — 고친 뒤 다시 확인하세요:\n" + "\n".join(fails[-15:]) + "\n" + r.stderr[-800:])
    sys.exit(2)
sys.exit(0)
