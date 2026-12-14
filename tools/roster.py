"""캐릭터 역할 정하기: 스프라이트를 게임의 유닛(슬롯) / 적 / 주인공으로 넣는다.

통제 UI 그림 탭의 '캐릭터 역할' 칸이 이 명령을 부른다. 터미널에서도 쓸 수 있다.
  python tools/roster.py list
  python tools/roster.py presets
  python tools/roster.py set '{"id":"elf","role":"unit","preset":"fast"}'
  python tools/roster.py remove elf

저장 순서: art/roster.json(원본) → game/data/roster.lua(게임이 읽음) → 테스트 → 시뮬레이터 → 웹 빌드.
테스트가 실패하면 저장 전 상태로 자동으로 되돌린다. 손으로 쓴 data/symbols.lua 등은 건드리지 않는다.
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAME = ROOT / "game"
SPRITES = GAME / "assets" / "sprites"
ROSTER_JSON = ROOT / "art" / "roster.json"
ROSTER_LUA = GAME / "data" / "roster.lua"
PY = sys.executable
ID_RE = re.compile(r"^[a-z0-9_]{1,40}$")

ROLES = {"unit": "슬롯 유닛", "enemy": "적", "hero": "주인공"}

# 역할별 기본 능력치. UI 에서 고르면 칸이 채워지고, 숫자는 바꿀 수 있다.
PRESETS = {
    "unit": {
        "fighter": {"label": "근접 전사(균형)", "hp": 30, "atk": 6, "speed": 55, "range": 16, "cooldown": 0.7, "weight": 30},
        "fast": {"label": "빠른 검사(공격 빠르고 체력 낮음)", "hp": 22, "atk": 5, "speed": 75, "range": 16, "cooldown": 0.45, "weight": 25},
        "tank": {"label": "탱커(체력 높고 느림)", "hp": 80, "atk": 2, "speed": 38, "range": 14, "cooldown": 1.0, "weight": 20},
        "archer": {"label": "궁수(멀리서 화살)", "hp": 18, "atk": 5, "speed": 45, "range": 120, "cooldown": 0.9, "ranged": True, "weight": 25},
        "mage": {"label": "마법사(멀리서 한 방이 셈)", "hp": 16, "atk": 11, "speed": 40, "range": 100, "cooldown": 1.4, "ranged": True, "weight": 15},
    },
    "enemy": {
        "basic": {"label": "일반 몬스터", "hp": 20, "atk": 3, "speed": 30, "range": 14, "cooldown": 1.0, "pool_weight": 4, "from_round": 1},
        "fast": {"label": "빠르고 약함", "hp": 12, "atk": 3, "speed": 60, "range": 12, "cooldown": 0.6, "pool_weight": 3, "from_round": 2},
        "flying": {"label": "날아다님", "hp": 14, "atk": 3, "speed": 55, "range": 12, "cooldown": 0.7, "fly": True, "pool_weight": 3, "from_round": 3},
        "heavy": {"label": "느리고 단단함", "hp": 90, "atk": 7, "speed": 20, "range": 22, "cooldown": 1.3, "pool_weight": 1, "from_round": 6},
        "boss": {"label": "보스(보스 라운드에 나옴)", "hp": 140, "atk": 8, "speed": 18, "range": 24, "cooldown": 1.4, "boss": True},
    },
    "hero": {
        "hero": {"label": "주인공(지금 영웅 대신)", "hp": 40, "atk": 4, "speed": 80, "range": 24, "cooldown": 0.5},
    },
}

LIMITS = {"hp": (1, 2000), "atk": (0, 500), "speed": (5, 300), "range": (4, 300), "cooldown": (0.1, 10),
          "weight": (1, 200), "pool_weight": (1, 50), "from_round": (1, 500)}
COLORS = {"unit": [0.90, 0.80, 0.40], "enemy": [0.85, 0.40, 0.40], "hero": [0.95, 0.95, 1.0]}


def stage(name, status, detail=""):
    print(f"@@STAGE {name}|{status}|{detail}", flush=True)


def builtin_ids():
    """손으로 쓴 데이터 파일의 id(겹치면 안 됨)와 그 역할"""
    out = {}
    for f, role in (("symbols.lua", "unit"), ("enemies.lua", "enemy")):
        for m in re.finditer(r'\bid\s*=\s*"([a-z0-9_]+)"', (GAME / "data" / f).read_text(encoding="utf-8")):
            out[m.group(1)] = role
    hero = (GAME / "data" / "hero.lua").read_text(encoding="utf-8")
    m = re.search(r'sprite\s*=\s*"([a-z0-9_]+)"', hero)
    if m:
        out[m.group(1)] = "hero"
    return out


def load():
    if ROSTER_JSON.exists():
        return json.loads(ROSTER_JSON.read_text(encoding="utf-8"))
    return []


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def lua_val(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(round(v, 4)) if isinstance(v, float) else str(v)
    if isinstance(v, list):
        return "{ " + ", ".join(lua_val(x) for x in v) + " }"
    if isinstance(v, dict):
        return "{ " + ", ".join(f"{k} = {lua_val(x)}" for k, x in v.items()) + " }"
    return lua_str(v)


def to_lua(entries):
    lines = ["-- 자동 생성 파일: tools/roster.py (통제 UI 그림 탭 '캐릭터 역할'). 손으로 고치지 말 것 — 원본은 art/roster.json",
             "return {"]
    for e in entries:
        role = e["role"]
        d = {"id": e["id"] if role != "hero" else "hero", "name": e.get("name") or e["id"].replace("_", " ").title(),
             "sprite": e["id"], "glyph": (e.get("name") or e["id"])[0].upper(), "color": COLORS[role],
             "faces": e.get("faces", 1 if role != "enemy" else -1)}
        for k in ("hp", "atk", "speed", "range", "cooldown"):
            d[k] = e[k]
        if e.get("ranged"):
            d["ranged"] = True
        if e.get("fly"):
            d["fly"] = True
        if role == "unit":
            d["weight"] = e["weight"]
        if role == "enemy" and e.get("boss"):
            d["boss"] = True
        item = {"role": role, "note": e.get("note", ""), "def": d}
        if role == "enemy":
            if e.get("boss"):
                item["boss_round"] = True
            else:
                item["pool"] = {"weight": e["pool_weight"], "from_round": e["from_round"]}
        lines.append("  " + lua_val(item) + ",")
    lines.append("}")
    return "\n".join(lines) + "\n"


def normalize(req):
    """입력 검사 + 기본값 채우기. 문제가 있으면 ValueError"""
    sid = str(req.get("id", "")).strip()
    if not ID_RE.match(sid):
        raise ValueError("id 는 영어 소문자·숫자·_ 만")
    if not (SPRITES / f"{sid}.png").exists():
        raise ValueError(f"스프라이트가 없어요: game/assets/sprites/{sid}.png")
    role = req.get("role")
    if role not in ROLES:
        raise ValueError("역할은 unit / enemy / hero 중 하나")
    taken = builtin_ids()
    if sid in taken and not (role == "hero" and taken[sid] == "hero"):
        raise ValueError(f"'{sid}' 는 이미 기본 데이터에 있는 이름이에요(data/*.lua 에서 직접 고치세요)")
    preset = req.get("preset") or next(iter(PRESETS[role]))
    if preset not in PRESETS[role]:
        raise ValueError(f"{ROLES[role]} 의 기본값 종류가 아니에요: {preset}")
    e = {k: v for k, v in PRESETS[role][preset].items() if k != "label"}
    e.update({"id": sid, "role": role, "preset": preset})
    for k, v in req.items():
        if k in LIMITS and v not in (None, ""):
            v = float(v)
            lo, hi = LIMITS[k]
            if not (lo <= v <= hi):
                raise ValueError(f"{k} 는 {lo}~{hi}")
            e[k] = int(v) if k in ("hp", "atk", "speed", "range", "weight", "pool_weight", "from_round") and v == int(v) else v
    for k in ("ranged", "fly", "boss"):
        if k in req:
            e[k] = bool(req[k])
    if "faces" in req and req["faces"] not in (None, ""):
        e["faces"] = 1 if int(req["faces"]) >= 0 else -1
    name = str(req.get("name") or "").strip()
    if name and not re.match(r"^[A-Za-z0-9 '\-]{1,20}$", name):
        raise ValueError("게임에 보이는 이름은 영어·숫자·공백만 20자까지(게임 글꼴이 영어뿐)")
    e["name"] = name or sid.replace("_", " ").title()
    e["note"] = str(req.get("note") or "")[:500]
    return e


def run(cmd, timeout=900):
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=timeout)
    out = "\n".join(l for l in (r.stdout + r.stderr).splitlines() if not l.startswith("@@"))
    return r.returncode, out


BALANCE_LUA = ROOT / "game" / "data" / "balance.lua"
SPIN_COSTS = range(1, 7)      # 자동으로 맞출 때 시험해 볼 '한 번 돌리기' 비용
TUNE_RUNS = 400               # 자동 맞추기 시뮬 판 수(값 하나당)


def bronze_rate():
    """무한 모드 시뮬 → 동메달(10라운드) 도달률(0~1). 못 읽으면 None."""
    _, out = run([PY, "tools/dev.py", "sim", "--endless", "-n", str(TUNE_RUNS)])
    m = re.search(r"bronze\s+\(round\s+\d+\):\s+([\d.]+)%", out)
    return float(m.group(1)) / 100 if m else None


def get_spin_cost():
    m = re.search(r"^\s*spin_cost\s*=\s*(\d+)", BALANCE_LUA.read_text(encoding="utf-8"), re.M)
    return int(m.group(1)) if m else None


def set_spin_cost(v):
    txt = BALANCE_LUA.read_text(encoding="utf-8")
    BALANCE_LUA.write_text(re.sub(r"^(\s*spin_cost\s*=\s*)\d+", lambda m: m.group(1) + str(v), txt, count=1, flags=re.M),
                           encoding="utf-8")


def tune_balance():
    """캐릭터가 늘거나 줄면 줄 맞을 확률이 달라져 난이도가 크게 변한다(성기사 추가 때 동메달 71%→35%).
    동메달 도달률이 목표 밖이면 '한 번 돌리기' 비용을 바꿔 가며 시뮬로 목표 가운데에 가장 가까운 값을 고른다."""
    from dev import ENDLESS_BRONZE_RANGE
    lo, hi = ENDLESS_BRONZE_RANGE
    mid = (lo + hi) / 2
    stage("밸런스 맞추기", "run", "무한 모드 시뮬로 난이도 확인 중")
    cur = get_spin_cost()
    b = bronze_rate()
    if b is None or cur is None:
        stage("밸런스 맞추기", "warn", "시뮬 결과를 못 읽음 — 그대로 둠")
        return
    if lo <= b <= hi:
        stage("밸런스 맞추기", "ok", f"그대로 둠 — 동메달 {b*100:.1f}% (목표 {lo*100:.0f}~{hi*100:.0f}%)")
        return
    print(f"동메달 도달률 {b*100:.1f}% 가 목표({lo*100:.0f}~{hi*100:.0f}%) 밖 → 돌리기 비용을 맞춥니다")
    tried = {cur: b}
    # 쉬워야 하면 싸게, 어려워야 하면 비싸게 — 그쪽 방향으로만 한 칸씩
    step = -1 if b < lo else 1
    v = cur + step
    while v in SPIN_COSTS:
        set_spin_cost(v)
        stage("밸런스 맞추기", "run", f"돌리기 {v}골드 시험 중")
        tried[v] = bronze_rate() or 0
        print(f"  돌리기 {v}골드 → 동메달 {tried[v]*100:.1f}%")
        if (step < 0 and tried[v] >= mid) or (step > 0 and tried[v] <= mid):
            break
        v += step
    best = min(tried, key=lambda k: (not (lo <= tried[k] <= hi), abs(tried[k] - mid)))
    set_spin_cost(best)
    ok = lo <= tried[best] <= hi
    detail = f"돌리기 {cur}→{best}골드: 동메달 {b*100:.1f}% → {tried[best]*100:.1f}%"
    stage("밸런스 맞추기", "ok" if ok else "warn", detail + ("" if ok else " (목표 안으로 못 넣음)"))
    print(detail)


def apply(entries, web=True):
    """저장 → 밸런스 맞추기(돌리기 비용) → 테스트(실패하면 전부 되돌림) → 시뮬 → 웹 빌드"""
    old_json = ROSTER_JSON.read_text(encoding="utf-8") if ROSTER_JSON.exists() else None
    old_lua = ROSTER_LUA.read_text(encoding="utf-8") if ROSTER_LUA.exists() else None
    old_bal = BALANCE_LUA.read_text(encoding="utf-8")
    stage("저장", "run")
    ROSTER_JSON.parent.mkdir(exist_ok=True)
    ROSTER_JSON.write_text(json.dumps(entries, ensure_ascii=False, indent=1), encoding="utf-8")
    ROSTER_LUA.write_text(to_lua(entries), encoding="utf-8")
    stage("저장", "ok", f"{len(entries)}명")

    tune_balance()

    stage("테스트", "run")
    code, out = run([PY, "tools/dev.py", "test"])
    if code != 0:
        print(out[-3000:])
        for path, old in ((ROSTER_JSON, old_json), (ROSTER_LUA, old_lua), (BALANCE_LUA, old_bal)):
            if old is None:
                path.unlink(missing_ok=True)
            else:
                path.write_text(old, encoding="utf-8")
        fails = [l.split("::", 1)[-1].strip() for l in out.splitlines() if l.startswith("FAIL")]
        stage("테스트", "fail", "실패 → 저장 전으로 되돌림: " + " / ".join(fails[:2]))
        print("테스트가 실패해서 캐릭터·밸런스를 저장 전 상태로 되돌렸어요. 위 로그를 확인하세요.")
        return 1
    stage("테스트", "ok", next((l for l in out.splitlines() if l.startswith("결과:")), ""))

    stage("시뮬레이터", "run")
    _, s1 = run([PY, "tools/dev.py", "sim", "-n", "500"])
    _, s2 = run([PY, "tools/dev.py", "sim", "--endless", "-n", "500"])
    print(s1.strip() + "\n" + s2.strip())
    win = re.search(r"win_rate=([\d.]+)%", s1)
    bronze = re.search(r"bronze\s+\(round\s+\d+\):\s+([\d.]+)%", s2)
    avg = re.search(r"avg_round=([\d.]+)", s2)
    detail = f"스테이지 승률 {win.group(1) if win else '?'}% · 무한 평균 {avg.group(1) if avg else '?'}라운드 · 동메달 {bronze.group(1) if bronze else '?'}%"
    warn = "경고" in s1 + s2
    stage("시뮬레이터", "warn" if warn else "ok", detail)

    if web:
        stage("웹 빌드", "run")
        code, out = run([PY, "tools/dev.py", "web"])
        stage("웹 빌드", "ok" if code == 0 else "fail", "게임 탭에서 바로 플레이" if code == 0 else "실패")
    print("완료. 슬롯 확률·기준 스크린샷이 달라질 수 있어요 → 점검 탭에서 '빠른 점검' 후 차이 그림을 확인하세요.")
    return 0


def main():
    ap = argparse.ArgumentParser(description="캐릭터 역할 정하기")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list")
    sub.add_parser("presets")
    p = sub.add_parser("set"); p.add_argument("json"); p.add_argument("--no-web", action="store_true")
    p = sub.add_parser("remove"); p.add_argument("id"); p.add_argument("--no-web", action="store_true")
    a = ap.parse_args()
    try:
        from common import record_activity
        if a.cmd in ("set", "remove"):
            record_activity("roster", f"roster.py {a.cmd}")
    except Exception:
        pass
    if a.cmd == "list":
        for e in load():
            print(f"{e['id']:<14} {ROLES[e['role']]:<6} {e.get('preset', '')}  {e.get('note', '')}")
        return 0
    if a.cmd == "presets":
        print(json.dumps(PRESETS, ensure_ascii=False, indent=1))
        return 0
    entries = load()
    if a.cmd == "remove":
        if not any(e["id"] == a.id for e in entries):
            print(f"'{a.id}' 는 캐릭터 역할 목록에 없어요")
            return 1
        print(f"{a.id} 를 게임에서 뺍니다(그림 파일은 그대로)")
        return apply([e for e in entries if e["id"] != a.id], web=not a.no_web)
    try:
        e = normalize(json.loads(a.json))
    except (ValueError, json.JSONDecodeError) as ex:
        stage("저장", "fail", str(ex))
        print(f"입력 오류: {ex}")
        return 2
    # 같은 id 는 바꿔 쓰기, 주인공은 하나만
    entries = [x for x in entries if x["id"] != e["id"] and not (e["role"] == "hero" and x["role"] == "hero")]
    entries.append(e)
    print(f"{e['id']} → {ROLES[e['role']]} ({PRESETS[e['role']][e['preset']]['label']})")
    return apply(entries, web=not a.no_web)


if __name__ == "__main__":
    sys.exit(main())
