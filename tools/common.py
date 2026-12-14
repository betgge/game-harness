"""하네스 공통: 경로, .env 읽기, LÖVE 찾기."""
import os
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GAME = ROOT / "game"
OUT = ROOT / "out"
SPRITES = GAME / "assets" / "sprites"
SFX = GAME / "assets" / "sfx"
MUSIC = GAME / "assets" / "music"
ART = ROOT / "art"
GOLDEN = ROOT / "tests" / "golden"

# 윈도우 콘솔에서 한글이 깨지지 않게
for stream in (sys.stdout, sys.stderr):
    try:
        stream.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def load_env():
    """루트의 .env 를 읽어 환경변수로 넣는다(이미 있는 값은 덮지 않음)."""
    env = ROOT / ".env"
    if env.exists():
        for line in env.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            os.environ.setdefault(k.strip(), v.strip())


def love_path(console=True):
    """LÖVE 실행 파일 경로(없으면 None). 윈도우: lovec.exe/love.exe, 맥: love.app 안의 love, 리눅스: love."""
    load_env()
    win = sys.platform == "win32"
    exe = ("lovec.exe" if console else "love.exe") if win else "love"
    cands = []
    if os.environ.get("LOVE_PATH"):
        p = Path(os.environ["LOVE_PATH"]).expanduser()
        if p.suffix == ".app":
            p = p / "Contents" / "MacOS" / "love"
        cands.append(p if p.is_file() or p.suffix else p / exe)
    if win:
        cands += [Path(r"C:\Program Files\LOVE") / exe, Path(r"C:\Program Files (x86)\LOVE") / exe]
    elif sys.platform == "darwin":
        cands += [Path("/Applications/love.app/Contents/MacOS/love"),
                  Path.home() / "Applications" / "love.app" / "Contents" / "MacOS" / "love"]
    w = shutil.which(exe) or shutil.which("love")
    if w:
        cands.append(Path(w))
    for c in cands:
        if c.exists():
            return c
    return None


def find_love(console=True):
    p = love_path(console)
    if p:
        return p
    if sys.platform == "darwin":
        sys.exit("LÖVE 를 찾을 수 없어요. brew install --cask love 로 설치하거나(또는 love2d.org 에서 love.app 을 /Applications 에) .env 에 LOVE_PATH 를 적어 주세요.")
    sys.exit("LÖVE 를 찾을 수 없어요. winget install Love2d.Love2d 로 설치하거나 .env 에 LOVE_PATH 를 적어 주세요.")


def open_folder(path):
    """탐색기(윈도우)·Finder(맥)·파일 관리자(리눅스)로 폴더 열기."""
    import subprocess
    if sys.platform == "win32":
        os.startfile(str(path))
    elif sys.platform == "darwin":
        subprocess.Popen(["open", str(path)])
    else:
        subprocess.Popen(["xdg-open", str(path)])


def love_save_dir(identity="game-harness"):
    """LÖVE 저장 폴더(튕김 로그 등). 윈도우 %APPDATA%/LOVE, 맥 ~/Library/Application Support/LOVE, 리눅스 ~/.local/share/love."""
    if sys.platform == "win32":
        return Path(os.environ.get("APPDATA", "")) / "LOVE" / identity
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Application Support" / "LOVE" / identity
    return Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share")) / "love" / identity


# ---------- 터미널에서 돌린 작업도 통제 UI 에 보이게 ----------
class _Tee:
    """표준 출력을 그대로 내보내면서 @@STAGE / @@OUTPUT 줄과 로그를 모은다."""
    def __init__(self, real, rec):
        self.real, self.rec, self.buf = real, rec, ""

    def write(self, s):
        self.real.write(s)
        self.buf += s
        while "\n" in self.buf:
            line, self.buf = self.buf.split("\n", 1)
            if line.startswith("@@STAGE "):
                name, status, detail = (line[8:].split("|", 2) + ["", ""])[:3]
                self.rec["stages"][name] = {"status": status, "detail": detail}
            elif line.startswith("@@OUTPUT "):
                o = line[9:].strip()
                if o not in self.rec["outputs"]:
                    self.rec["outputs"].append(o)
            else:
                self.rec["log"].append(line)
                del self.rec["log"][:-80]
        return len(s)

    def flush(self):
        self.real.flush()

    def __getattr__(self, k):
        return getattr(self.real, k)


def record_activity(pipe, title):
    """UI 가 아닌 곳(터미널·Claude)에서 실행한 명령을 out/activity.jsonl 에 남긴다. UI 가 이걸 읽어 같이 보여 준다."""
    import atexit
    import json
    import time
    if os.environ.get("HARNESS_UI"):
        return  # UI 가 띄운 작업은 UI 가 직접 기록
    rec = {"id": "t" + str(int(time.time() * 1000))[-9:], "pipe": pipe, "title": title + " (터미널)",
           "status": "running", "created": time.strftime("%H:%M:%S"), "started": time.strftime("%H:%M:%S"),
           "ended": None, "stages": {}, "outputs": [], "log": [], "epoch": time.time()}
    sys.stdout = _Tee(sys.stdout, rec)
    OUT.mkdir(exist_ok=True)
    path = OUT / "activity.jsonl"

    def write():
        lines = path.read_text(encoding="utf-8").splitlines()[-60:] if path.exists() else []
        lines = [l for l in lines if f'"id": "{rec["id"]}"' not in l]
        lines.append(json.dumps(rec, ensure_ascii=False))
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    write()
    orig_exit = sys.exit

    def finish(code=0):
        rec["status"] = "ok" if code in (0, None) else "fail"
        rec["ended"] = time.strftime("%H:%M:%S")
        write()

    def patched_exit(code=0):
        finish(code)
        sys.exit = orig_exit
        orig_exit(code)

    sys.exit = patched_exit
    atexit.register(lambda: rec["ended"] or finish(0))
