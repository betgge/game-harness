"""통제 UI: 브라우저에서 파이프라인을 입력·실행하고, 단계별 상태와 결과물을 본다.

  python tools/ui.py            → http://127.0.0.1:8790 이 자동으로 열림
  python tools/ui.py --no-open  → 브라우저 자동 열기 끔

이 컴퓨터(127.0.0.1)에서만 접속된다. 추가 설치 없이 파이썬 기본 기능만 쓴다.
파이프라인(그림/효과음/점검/빌드)은 각자 순서대로 돌고, 서로 다른 파이프라인은 동시에 돈다.
"""
import argparse
import json
import mimetypes
import os
import queue
import re
import shutil
import subprocess
import sys
import threading
import time
import uuid
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import GAME, OUT, ROOT, SFX, SPRITES, load_env  # noqa: E402

PAGE = Path(__file__).resolve().parent / "ui_page.html"
HISTORY = OUT / "ui_jobs.json"
PY = sys.executable
ALLOWED_PREFIX = ("out/", "art/", "game/assets/", "tests/golden/", "docs/", "ASSETS.md", "feedback/")

PIPES = {
    "art": {"name": "그림", "stages": ["생성", "픽셀 변환", "프레임 나누기", "프레임 만들기", "팔레트", "게임에 넣기", "장부"]},
    "style": {"name": "기준 그림", "stages": ["기준 분석", "규격 검사"]},
    "sfx": {"name": "효과음", "stages": ["생성", "형식 변환", "게임에 넣기", "장부"]},
    "roster": {"name": "캐릭터 역할", "stages": ["저장", "밸런스 맞추기", "테스트", "시뮬레이터", "웹 빌드"]},
    "check": {"name": "점검", "stages": ["테스트", "시뮬레이터", "스크린샷"]},
    "build": {"name": "빌드·기타", "stages": ["실행"]},
}

ID_RE = re.compile(r"^[a-z0-9_]{1,40}$")

jobs = []            # 최신이 앞
jobs_lock = threading.Lock()
queues = {p: queue.Queue() for p in PIPES}
procs = {}           # job id → Popen


def now():
    return time.strftime("%H:%M:%S")


def save_history():
    OUT.mkdir(exist_ok=True)
    with jobs_lock:
        data = [{k: v for k, v in j.items() if k != "proc"} for j in jobs[:100]]
    HISTORY.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")


def load_history():
    if HISTORY.exists():
        try:
            for j in json.loads(HISTORY.read_text(encoding="utf-8")):
                if j.get("status") in ("queued", "running"):
                    j["status"] = "fail"
                    j["log"].append("(UI 서버가 꺼져서 중단됨)")
                jobs.append(j)
        except Exception:
            pass


# ---------------- 작업 만들기 (사용자 입력 → 명령) ----------------
def build_command(pipe, p):
    """입력값을 검사해서 실행할 명령(리스트)과 제목을 돌려준다. 셸을 거치지 않는다."""
    def num(key, lo, hi, default=None, cast=float):
        v = p.get(key)
        if v in (None, ""):
            return default
        v = cast(v)
        if not (lo <= v <= hi):
            raise ValueError(f"{key} 는 {lo}~{hi}")
        return v

    if pipe == "art":
        act = p.get("action", "gen")
        if act == "inbox":
            return [PY, "tools/art.py", "inbox"], "inbox 그림 변환"
        if act == "selftest":
            return [PY, "tools/art.py", "selftest"], "픽셀 변환 셀프테스트"
        sid = (p.get("id") or "").strip()
        if not ID_RE.match(sid):
            raise ValueError("이름(id)은 영어 소문자·숫자·_ 만 (예: fire_mage)")
        if act == "pick":
            k = num("k", 1, 4, None, int)
            if not k or not (OUT / "candidates" / sid / f"c{k}.png").exists():
                raise ValueError("그 후보가 없어요")
            return [PY, "tools/art.py", "pick", sid, str(k)], f"{sid} 후보 {k}번 넣기"
        if act == "discard":
            return [PY, "tools/art.py", "discard", sid], f"{sid} 후보 버리기"
        if act.startswith("anim_"):
            if not (SPRITES / f"{sid}.png").exists():
                raise ValueError("그 스프라이트가 없어요")
            action = p.get("anim_action") or ""
            acts = ("idle", "walk", "attack", "hit")
            if act == "anim_proc":
                chosen = [a for a in (p.get("anim_actions") or "").split(",") if a in acts] or list(acts)
                return [PY, "tools/anim.py", "proc", sid, "--actions", ",".join(chosen)], f"{sid} 프레임(코드로: {', '.join(chosen)})"
            if action not in acts:
                raise ValueError("동작을 골라 주세요(idle/walk/attack/hit)")
            if act == "anim_gen":
                n = num("frames", 2, 8, 4, int)
                c = num("count", 1, 4, 3, int)
                return ([PY, "tools/anim.py", "gen", sid, action, "--frames", str(n), "--count", str(c)],
                        f"{sid} {action} AI 시트 후보 {c}장 ({n}프레임)")
            if act == "anim_pick":
                k = num("k", 1, 4, None, int)
                return [PY, "tools/anim.py", "pick", sid, action, str(k)], f"{sid} {action} 후보 {k}번 넣기"
            if act == "anim_discard":
                return [PY, "tools/anim.py", "discard", sid, action], f"{sid} {action} 후보 버리기"
            if act == "anim_remove":
                return [PY, "tools/anim.py", "remove", sid, action], f"{sid} {action} 프레임 빼기"
            raise ValueError("알 수 없는 애니메이션 작업")
        opts = ["--scale", str(num("scale", 0.2, 8, 1.0)), "--colors", str(num("colors", 2, 64, 16, int))]
        if p.get("align") in ("bottom", "center"):
            opts += ["--align", p["align"]]
        ps = num("pixel_size", 1, 200)
        if ps:
            opts += ["--pixel-size", str(ps)]
        if p.get("free_colors"):
            opts.append("--free-colors")
        if act == "repixel":
            raw = ROOT / "art" / "raw" / f"{sid}.raw.png"
            if not raw.exists():
                raise ValueError(f"원본이 없어요: art/raw/{sid}.raw.png")
            return [PY, "tools/art.py", "pixelize", str(raw), sid, "--source", "ai:재변환", *opts], f"{sid} 다시 픽셀 변환"
        subject = (p.get("subject") or "").strip()
        if not subject:
            raise ValueError("무엇을 그릴지 설명을 적어 주세요(영어 권장)")
        backend = p.get("backend", "auto")
        if backend not in ("auto", "agy", "codex"):
            raise ValueError("생성기 선택이 이상해요")
        count = num("count", 1, 4, 1, int)
        cmd = [PY, "tools/art.py", "gen", sid, subject, "--backend", backend, "--count", str(count), *opts]
        ref = (p.get("ref") or "").strip()
        if ref:
            if not ID_RE.match(ref) or not (SPRITES / f"{ref}.png").exists():
                raise ValueError("참고 그림이 없어요")
            cmd += ["--ref", str(SPRITES / f"{ref}.png")]
        return cmd, f"{sid} 그리기 ({backend}{', 후보 ' + str(count) + '장' if count > 1 else ''})"

    if pipe == "style":
        act = p.get("action", "audit")
        if act == "audit":
            return [PY, "tools/art.py", "audit"], "규격 검사"
        if act == "restyle":
            return [PY, "tools/art.py", "restyle"], "기준에 맞춰 전부 다시 변환"
        if act == "set":
            ref = (p.get("ref") or "").strip()
            if ref:
                if not ID_RE.match(ref) or not (SPRITES / f"{ref}.png").exists():
                    raise ValueError("기준으로 쓸 스프라이트가 없어요")
                path = SPRITES / f"{ref}.png"
            else:
                path = Path((p.get("path") or "").strip().strip('"'))
                if not path.is_file() or path.suffix.lower() not in (".png", ".jpg", ".jpeg", ".webp"):
                    raise ValueError("기준 그림 파일 경로가 없거나 그림 파일이 아니에요")
            return [PY, "tools/art.py", "style", "set", str(path)], f"기준 그림 등록 ({path.name})"
        raise ValueError("알 수 없는 작업")

    if pipe == "roster":
        sid = (p.get("id") or "").strip()
        if not ID_RE.match(sid):
            raise ValueError("캐릭터(스프라이트)를 골라 주세요")
        if p.get("action") == "remove":
            return [PY, "tools/roster.py", "remove", sid], f"{sid} 게임에서 빼기"
        if p.get("action") == "sandbox":
            return [PY, "tools/dev.py", "run", "--sandbox", sid], f"{sid} 테스트 맵 (게임 창)"
        keep = ("id", "role", "preset", "name", "note", "hp", "atk", "speed", "range", "cooldown", "weight",
                "pool_weight", "from_round", "ranged", "fly", "boss", "faces")
        req = {k: p[k] for k in keep if k in p}
        role = {"unit": "슬롯 유닛", "enemy": "적", "hero": "주인공"}.get(req.get("role"), "?")
        return [PY, "tools/roster.py", "set", json.dumps(req, ensure_ascii=False)], f"{sid} → {role}"

    if pipe == "sfx":
        name = (p.get("name") or "").strip()
        if not ID_RE.match(name):
            raise ValueError("효과음 이름은 영어 소문자·숫자·_ 만 (예: spin)")
        prompt = (p.get("prompt") or "").strip()
        if not prompt:
            raise ValueError("어떤 소리인지 설명을 적어 주세요(영어 권장)")
        cmd = [PY, "tools/sfx.py", "gen", name, prompt]
        dur = num("dur", 0.5, 22)
        if dur:
            cmd += ["--dur", str(dur)]
        return cmd, f"{name} 효과음"

    if pipe == "check":
        act = p.get("action", "check")
        table = {
            "replay": ([PY, "tools/dev.py", "replay"], "자동 플레이 녹화"),
            "check": ([PY, "tools/dev.py", "check"], "전체 점검"),
            "quick": ([PY, "tools/dev.py", "check", "--quick"], "빠른 점검"),
            "test": ([PY, "tools/dev.py", "test"], "테스트"),
            "sim": ([PY, "tools/dev.py", "sim", "-n", str(num("n", 10, 100000, 1000, int))], "시뮬레이터"),
            "shot": ([PY, "tools/dev.py", "shot", "all"], "스크린샷 비교"),
            "shot_update": ([PY, "tools/dev.py", "shot", "all", "--update"], "기준 화면 갱신"),
        }
        if act not in table:
            raise ValueError("알 수 없는 점검")
        return table[act]

    if pipe == "build":
        act = p.get("action", "build")
        table = {
            "build": ([PY, "tools/dev.py", "build"], "윈도우 빌드"),
            "run": ([PY, "tools/dev.py", "run"], "게임 창으로 실행"),
            "run_sandbox": ([PY, "tools/dev.py", "run", "--sandbox"], "테스트 맵 창으로 실행"),
            "web": ([PY, "tools/dev.py", "web"], "웹 빌드(게임 탭용, 모든 화면)"),
            "variants": ([PY, "tools/dev.py", "variants"], "화면별 미리보기 찍기"),
            "logs": ([PY, "tools/dev.py", "logs"], "튕김 로그"),
            "ledger": ([PY, "tools/ledger.py", "check"], "에셋 장부 점검"),
            "ledger_report": ([PY, "tools/ledger.py", "report"], "장부·스팀 고지 갱신"),
        }
        if act not in table:
            raise ValueError("알 수 없는 작업")
        return table[act]

    raise ValueError("알 수 없는 파이프라인")


def add_job(pipe, params):
    cmd, title = build_command(pipe, params)
    job = {
        "id": uuid.uuid4().hex[:8], "pipe": pipe, "title": title, "params": params,
        "status": "queued", "created": now(), "epoch": time.time(), "started": None, "ended": None,
        "stages": {s: {"status": "pending", "detail": ""} for s in PIPES[pipe]["stages"]},
        "outputs": [], "log": [], "cmd": cmd,
    }
    with jobs_lock:
        jobs.insert(0, job)
    queues[pipe].put(job)
    save_history()
    return job


def worker(pipe):
    while True:
        job = queues[pipe].get()
        if job["status"] == "canceled":
            continue
        job["status"] = "running"
        job["started"] = now()
        env = dict(os.environ, PYTHONUNBUFFERED="1", PYTHONIOENCODING="utf-8", HARNESS_UI="1")
        try:
            proc = subprocess.Popen(job["cmd"], cwd=str(ROOT), stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    text=True, encoding="utf-8", errors="replace", env=env)
            procs[job["id"]] = proc
            for line in proc.stdout:
                line = line.rstrip("\n")
                if line.startswith("@@STAGE "):
                    name, status, detail = (line[8:].split("|", 2) + ["", ""])[:3]
                    job["stages"].setdefault(name, {"status": "pending", "detail": ""})
                    job["stages"][name] = {"status": status, "detail": detail}
                elif line.startswith("@@OUTPUT "):
                    rel = line[9:].strip()
                    if rel not in job["outputs"]:
                        job["outputs"].append(rel)
                else:
                    job["log"].append(line)
                    if len(job["log"]) > 400:
                        del job["log"][:100]
            code = proc.wait()
            if job["status"] != "canceled":
                job["status"] = "ok" if code == 0 else "fail"
            if pipe == "build" and job["stages"].get("실행", {}).get("status") == "pending":
                job["stages"]["실행"] = {"status": "ok" if code == 0 else "fail", "detail": f"종료 코드 {code}"}
            # 끝났는데 아직 대기 상태로 남은 단계 정리
            for s in job["stages"].values():
                if s["status"] in ("pending", "run") and job["status"] != "ok":
                    s["status"] = "skip" if s["status"] == "pending" else "fail"
        except Exception as e:
            job["status"] = "fail"
            job["log"].append(f"실행 오류: {e}")
        finally:
            procs.pop(job["id"], None)
            job["ended"] = now()
            save_history()


# ---------------- 상태 ----------------
_health = {"t": 0, "data": {}}


def health():
    if time.time() - _health["t"] < 20:
        return _health["data"]
    load_env()
    import importlib.util
    from art import find_codex  # 지연 import (PIL 등)
    from common import love_path
    d = {
        "LÖVE 엔진": love_path() is not None,
        "agy (나노 바나나)": bool(shutil.which("agy")),
        "Codex (아스트라 6.3 라이트)": bool(find_codex()),
        "ElevenLabs 키": bool(os.environ.get("ELEVENLABS_API_KEY")),
        "ffmpeg": bool(shutil.which("ffmpeg")),
        "픽셀 스내퍼": importlib.util.find_spec("pixel_snapper") is not None,
    }
    # 최근 작업 로그에서 할당량 상태 알아내기
    notes = {}
    with jobs_lock:
        recent = list(jobs[:30])
    for j in recent:
        text = "\n".join(j["log"][-40:])
        if "agy 할당량" in text and "agy (나노 바나나)" not in notes:
            m = re.search(r"초기화까지 ([^)]+)\)", text)
            notes["agy (나노 바나나)"] = f"할당량 소진 ({j['created']} 기준{', 초기화까지 ' + m.group(1) if m else ''})"
        if "Codex 사용량 한도" in text and "Codex (아스트라 6.3 라이트)" not in notes:
            notes["Codex (아스트라 6.3 라이트)"] = f"사용량 한도 ({j['created']} 기준)"
    _health.update(t=time.time(), data={"ok": d, "notes": notes})
    return _health["data"]


def assets():
    try:
        _an = json.loads((ROOT / "art" / "anims.json").read_text(encoding="utf-8"))
        _sheets = {f"{a}_{b}" for a, v in _an.items() for b in v}
    except Exception:
        _sheets = set()
    sprites = sorted(p.stem for p in SPRITES.glob("*.png") if p.stem not in _sheets and not re.search(r"_(idle|walk|attack|hit)$", p.stem)) if SPRITES.exists() else []  # 동작 시트는 따로(애니메이션 칸)
    sfx = sorted(p.name for p in SFX.glob("*.*")) if SFX.exists() else []
    led = ROOT / "assets_ledger.json"
    n = len(json.loads(led.read_text(encoding="utf-8"))["entries"]) if led.exists() else 0
    sim = None
    if (OUT / "sim.json").exists():
        try:
            s = json.loads((OUT / "sim.json").read_text(encoding="utf-8"))
            sim = {"runs": s["runs"], "win_rate": s["win_rate"], "reached": s["reached_wave"], "lost": s["lost_at_wave"]}
        except Exception:
            pass
    style = None
    sj = ROOT / "art" / "style.json"
    if sj.exists():
        try:
            style = json.loads(sj.read_text(encoding="utf-8"))
            style["has_ref"] = (ROOT / "art" / "style_ref_x8.png").exists()
        except Exception:
            pass
    sizes = {}
    try:
        from PIL import Image
        for sp in sprites:
            sizes[sp] = list(Image.open(SPRITES / f"{sp}.png").size)
    except Exception:
        pass
    rp = OUT / "replay.gif"
    replay = time.strftime("%m-%d %H:%M:%S", time.localtime(rp.stat().st_mtime)) if rp.exists() else None
    variants = []
    vj = OUT / "variants.json"
    if vj.exists():
        try:
            for v in json.loads(vj.read_text(encoding="utf-8")):
                idx = OUT / "web" / v["id"] / "index.html"
                th = OUT / "variants" / f"{v['id']}.png"
                v["web"] = time.strftime("%m-%d %H:%M:%S", time.localtime(idx.stat().st_mtime)) if idx.exists() else None
                v["thumb"] = int(th.stat().st_mtime) if th.exists() else None
                variants.append(v)
        except Exception:
            pass
    shots = sorted(p.name for p in (OUT / "shots").glob("*.png") if not p.name.endswith(".diff.png")) if (OUT / "shots").exists() else []
    web = OUT / "web" / "index.html"
    # 테스트 맵 탭: 웹 빌드 시각 + 게임 안 고르기 판 순서(유닛 → 적, 동전 제외)
    testweb = {}
    for b in ("test", "test_zoom"):
        idx = OUT / "web" / b / "index.html"
        testweb[b] = time.strftime("%m-%d %H:%M:%S", time.localtime(idx.stat().st_mtime)) if idx.exists() else None
    sandbox_list = []
    try:
        dd = ROOT / "game" / "data"
        ent = json.loads((ROOT / "art" / "roster.json").read_text(encoding="utf-8")) if (ROOT / "art" / "roster.json").exists() else []
        for f, team in (("symbols.lua", "ally"), ("enemies.lua", "enemy")):
            for line in (dd / f).read_text(encoding="utf-8").split("{ id = ")[1:]:
                sid = line.split('"')[1]
                if "gold =" not in line:
                    sandbox_list.append({"id": sid, "team": team})
            role = "unit" if team == "ally" else "enemy"
            sandbox_list += [{"id": e["id"], "team": team, "note": e.get("note", "")} for e in ent if e["role"] == role]
    except Exception:
        pass
    anims, anim_cands = {}, []
    try:
        aj = ROOT / "art" / "anims.json"
        anims = json.loads(aj.read_text(encoding="utf-8")) if aj.exists() else {}
        cd = OUT / "candidates_anim"
        if cd.exists():
            for d in sorted(cd.iterdir()):
                info = json.loads((d / "info.json").read_text(encoding="utf-8")) if (d / "info.json").exists() else None
                if info:
                    anim_cands.append({"dir": d.name, "id": info["id"], "action": info["action"], "frames": info["frames"],
                                       "t": int((d / "info.json").stat().st_mtime), "cands": info["candidates"]})
    except Exception:
        pass
    candidates = []
    cdir = OUT / "candidates"
    if cdir.exists():
        for d in sorted(cdir.iterdir()):
            try:
                info = json.loads((d / "info.json").read_text(encoding="utf-8"))
                ks = [c["k"] for c in info["candidates"] if (d / f"c{c['k']}.png").exists()]
                candidates.append({"id": d.name, "ks": ks, "t": int((d / "info.json").stat().st_mtime),
                                   "exists": (SPRITES / f"{d.name}.png").exists()})
            except Exception:
                pass
    roster_info = {}
    try:
        sys.path.insert(0, str(ROOT / "tools"))
        import roster as _roster
        roster_info = {"entries": _roster.load(), "builtin": _roster.builtin_ids(), "presets": _roster.PRESETS,
                       "roles": _roster.ROLES}
    except Exception as ex:
        roster_info = {"error": str(ex)}
    return {"anims": anims, "anim_cands": anim_cands, "testweb": testweb, "sandbox_list": sandbox_list, "candidates": candidates, "roster": roster_info, "variants": variants, "replay": replay, "web": web.exists(), "web_time": time.strftime("%m-%d %H:%M", time.localtime(web.stat().st_mtime)) if web.exists() else None,
            "shots": shots, "sprites": sprites, "sizes": sizes, "sfx": sfx, "ledger_count": n, "sim": sim, "style": style}


def terminal_jobs():
    """터미널·Claude 가 직접 돌린 dev.py/art.py 작업(out/activity.jsonl)."""
    path = OUT / "activity.jsonl"
    out = []
    if path.exists():
        for line in path.read_text(encoding="utf-8").splitlines()[-30:]:
            try:
                j = json.loads(line)
            except Exception:
                continue
            if j.get("status") == "running" and time.time() - j.get("epoch", 0) > 1800:
                j["status"] = "fail"  # 30분 넘게 안 끝난 기록은 중단된 것으로
            j["terminal"] = True
            out.append(j)
    return out


def state():
    with jobs_lock:
        js = [{k: v for k, v in j.items() if k not in ("cmd",)} | {"log": j["log"][-60:]} for j in jobs[:40]]
    for j in js:
        j.setdefault("epoch", j.get("epoch_created", 0))
    js = sorted(js + terminal_jobs(), key=lambda j: j.get("epoch", 0), reverse=True)[:50]
    pipes = {}
    for p, info in PIPES.items():
        running = next((j for j in js if j["pipe"] == p and j["status"] == "running"), None)
        waiting = sum(1 for j in js if j["pipe"] == p and j["status"] == "queued")
        pipes[p] = {"name": info["name"], "running": running["id"] if running else None, "waiting": waiting}
    return {"pipes": pipes, "jobs": js, "health": health(), "assets": assets(), "time": now()}


# ---------------- 바뀔 때만 알리기 (SSE) ----------------
# 페이지가 1초마다 묻는 대신, 연결 하나를 열어 두고 서버가 '바뀐 게 있을 때만' 새 상태를 보낸다.
# 터미널 작업·파일 변화는 알림이 없으니 서버 안에서만 살펴보고, 같으면 아무것도 보내지 않는다.
subs = []
subs_lock = threading.Lock()
latest = {"payload": None, "sig": None}


def watcher():
    import queue as _q  # noqa: F401
    while True:
        try:
            # 8배 보기용 사본도 그림이 바뀌면 바로 맞춘다(버튼을 누를 때만 만들어서, 열어 둔 폴더에 새 그림이 없었음)
            make_sprite_view(OUT / "sprites_x8")
        except Exception as e:
            print("8배 사본 만들기 오류:", e, flush=True)
        try:
            st = state()
            sig = json.dumps({k: v for k, v in st.items() if k != "time"}, ensure_ascii=False, sort_keys=True)
            if sig != latest["sig"]:
                latest["sig"] = sig
                latest["payload"] = json.dumps(st, ensure_ascii=False)
                with subs_lock:
                    for q in subs:
                        q.put(latest["payload"])
        except Exception as e:  # 살피다 오류가 나도 서버는 계속
            print("상태 살피기 오류:", e, flush=True)
        time.sleep(0.5)


def poke():
    """버튼으로 작업을 넣은 직후처럼, 바로 알려야 할 때(다음 살피기를 기다리지 않음)."""
    latest["sig"] = None


# ---------------- HTTP ----------------
class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send(self, code, body, ctype="application/json; charset=utf-8"):
        if isinstance(body, (dict, list)):
            body = json.dumps(body, ensure_ascii=False).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def events(self):
        import queue
        q = queue.Queue()
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "keep-alive")
        self.end_headers()
        with subs_lock:
            subs.append(q)
        try:
            first = latest["payload"] or json.dumps(state(), ensure_ascii=False)
            self.wfile.write(("data: " + first + "\n\n").encode())
            self.wfile.flush()
            while True:
                try:
                    msg = q.get(timeout=20)
                    while not q.empty():  # 밀린 게 여럿이면 마지막 것만
                        msg = q.get_nowait()
                    self.wfile.write(("data: " + msg + "\n\n").encode())
                except queue.Empty:
                    self.wfile.write(b": keep\n\n")  # 연결 유지용 빈 줄(화면은 안 바뀜)
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError, OSError):
            pass
        finally:
            with subs_lock:
                if q in subs:
                    subs.remove(q)

    def do_GET(self):
        path = unquote(urlparse(self.path).path)
        if path == "/":
            return self.send(200, PAGE.read_text(encoding="utf-8"), "text/html; charset=utf-8")
        if path == "/api/state":
            return self.send(200, state())
        if path == "/api/events":
            return self.events()
        if path.startswith("/f/"):
            rel = path[3:]
            target = (ROOT / rel).resolve()
            if not rel.startswith(ALLOWED_PREFIX) or ROOT not in target.parents or not target.is_file():
                return self.send(404, {"error": "없는 파일"})
            ctype = mimetypes.guess_type(str(target))[0] or "application/octet-stream"
            return self.send(200, target.read_bytes(), ctype)
        self.send(404, {"error": "없음"})

    def do_POST(self):
        # 다른 웹사이트가 몰래 요청을 보내지 못하게: 우리 페이지만 붙이는 헤더를 요구
        if self.headers.get("X-Harness") != "1":
            return self.send(403, {"error": "허용되지 않은 요청"})
        n = int(self.headers.get("Content-Length") or 0)
        try:
            body = json.loads(self.rfile.read(n) or b"{}")
        except Exception:
            return self.send(400, {"error": "JSON 형식 오류"})
        path = urlparse(self.path).path
        if path == "/api/job":
            pipe = body.get("pipe")
            if pipe not in PIPES:
                return self.send(400, {"error": "알 수 없는 파이프라인"})
            try:
                job = add_job(pipe, body.get("params") or {})
            except (ValueError, TypeError) as e:
                return self.send(400, {"error": str(e)})
            poke()
            return self.send(200, {"id": job["id"]})
        if path == "/api/cancel":
            jid = body.get("id")
            with jobs_lock:
                job = next((j for j in jobs if j["id"] == jid), None)
            if not job:
                return self.send(404, {"error": "없는 작업"})
            if job["status"] == "queued":
                job["status"] = "canceled"
            elif job["status"] == "running" and jid in procs:
                job["status"] = "canceled"
                procs[jid].kill()
            job["log"].append("(사용자가 취소함)")
            save_history()
            return self.send(200, {"ok": True})
        if path == "/api/open":
            # 정해진 폴더만 연다(아무 경로나 열지 못하게)
            folders = {"sprites": SPRITES, "raw": ROOT / "art" / "raw", "candidates": OUT / "candidates",
                       "candidates_anim": OUT / "candidates_anim", "sprites_view": OUT / "sprites_x8"}
            d = folders.get(body.get("folder"))
            if body.get("folder") == "sprites_view":
                try:
                    make_sprite_view(d)
                except Exception as e:
                    return self.send(500, {"error": f"보기용 사본을 못 만들었어요: {e}"})
            if not d:
                return self.send(400, {"error": "알 수 없는 폴더"})
            d.mkdir(parents=True, exist_ok=True)
            try:
                from common import open_folder
                open_folder(d)
            except Exception as e:
                return self.send(500, {"error": f"폴더를 못 열었어요: {e}"})
            return self.send(200, {"ok": True, "path": str(d.relative_to(ROOT))})
        if path == "/api/clear":
            with jobs_lock:
                jobs[:] = [j for j in jobs if j["status"] in ("queued", "running")]
            save_history()
            act = OUT / "activity.jsonl"
            if act.exists():
                act.write_text("\n".join(l for l in act.read_text(encoding="utf-8").splitlines() if '"status": "running"' in l) + "\n", encoding="utf-8")
            return self.send(200, {"ok": True})
        self.send(404, {"error": "없음"})


def make_sprite_view(d, k=8):
    """게임 그림(1칸=1픽셀, 아주 작음)을 계단 그대로 8배 키운 보기용 사본. 사진 앱이 작은 그림을 번지게 키우는 걸 피한다.
    게임은 원본만 쓴다. 원본에서 사라진 그림은 사본도 지운다."""
    from PIL import Image
    d.mkdir(parents=True, exist_ok=True)
    names = set()
    for f in sorted(SPRITES.glob("*.png")):
        names.add(f.name)
        out = d / f.name
        if out.exists() and out.stat().st_mtime >= f.stat().st_mtime:
            continue
        im = Image.open(f).convert("RGBA")
        im.resize((im.size[0] * k, im.size[1] * k), Image.NEAREST).save(out)
    for old in d.glob("*.png"):
        if old.name not in names:
            old.unlink()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", type=int, default=8790)
    ap.add_argument("--no-open", action="store_true")
    a = ap.parse_args()
    load_history()
    for p in PIPES:
        threading.Thread(target=worker, args=(p,), daemon=True).start()
    threading.Thread(target=watcher, daemon=True).start()
    srv = ThreadingHTTPServer(("127.0.0.1", a.port), H)
    url = f"http://127.0.0.1:{a.port}"
    print(f"통제 UI: {url}  (끄려면 Ctrl+C)", flush=True)
    if not a.no_open:
        webbrowser.open(url)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
