"""아트 파이프라인: 나노 바나나로 그림 생성 → 픽셀 스내퍼로 진짜 픽셀 아트 변환 → 기준 규격에 맞춤 → 게임에 넣기 → 장부.
(김민 대표 방식: 제미나이 나노 바나나 → 픽셀 스내퍼. 유료 API 는 쓰지 않는다)

생성기 순서(auto): agy(Antigravity, 나노 바나나) → 할당량 막히면 Codex(gpt-6.3-astra, 추론 low = 아스트라 6.3 라이트)

■ 기준 픽셀 이미지 (모든 그림의 픽셀 하나 크기·칸 수·팔레트를 통일)
  python tools/art.py style set 기준그림.png            # 기준 등록: 캔버스 크기, 물체 칸 수, 팔레트를 뽑아 art/style.json 에 저장
  python tools/art.py style set 기준그림.png --canvas 32 # 캔버스 크기를 직접 정할 때
  python tools/art.py style show                         # 현재 기준 보기
  python tools/art.py audit                              # 모든 스프라이트가 기준을 지키는지 검사(픽셀 크기·캔버스·칸 수·팔레트)
  python tools/art.py restyle                            # 기준을 바꾼 뒤 기존 스프라이트를 전부 원본에서 다시 변환

■ 그림 만들기
  python tools/art.py gen sword "a short steel sword with a red hilt"
  python tools/art.py gen golem "huge stone golem" --scale 1.3      # 기준보다 큰 물체(칸 수만 늘고 픽셀 크기는 같음)
  python tools/art.py gen coin "gold coin" --scale 0.6 --align center
  python tools/art.py gen bow "a wooden bow" --backend codex        # 특정 생성기만
  python tools/art.py inbox                                         # 웹에서 만든 그림을 art/inbox/<id>.png 로 넣고 변환
  python tools/art.py pixelize 원본.png sword                        # 이미 있는 그림 하나 변환
  python tools/art.py selftest                                      # 사용량 없이 변환기만 점검
"""
import argparse
import json
import math
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import ART, OUT, ROOT, SPRITES, load_env, record_activity  # noqa: E402
import ledger  # noqa: E402

RAW = ART / "raw"
INBOX = ART / "inbox"
DONE = ART / "inbox" / "done"
PALETTE = ART / "palette.txt"
STYLE_JSON = ART / "style.json"
STYLE_REF = ART / "style_ref.png"          # 기준 그림(원래 크기: 1칸 = 1픽셀)
STYLE_REF_BIG = ART / "style_ref_x8.png"   # 생성기에 보여 줄 8배 확대본
CAND = OUT / "candidates"                  # 그림 후보(게임에 넣기 전): out/candidates/<id>/
META = ART / "sprite_meta.json"            # 스프라이트별 배율·정렬 기록(restyle·audit 용)
DEFAULT_STYLE = {"canvas": 32, "object_cells": 26}

# 주의: "32x32 로" 처럼 실제 해상도를 요구하면 생성기가 그림 모델 대신 코드로 작은 그림을 그려 버린다(실험으로 확인).
# 큰 그림(약 1024px)에 '큰 네모 블록 = 픽셀 한 칸'으로 그리게 하고, 격자 복원은 픽셀 스내퍼가 한다.
PROMPT = ("A large square image (about 1024x1024) of a retro pixel-art game sprite: {subject}. "
          "Chunky pixel art where every art pixel is a uniform square block of about {block}px; the subject is about "
          "{cells} blocks tall or wide (bigger subject = more blocks, never bigger blocks), single subject centered, full body visible, bold dark outline one block thick, flat shading "
          "with 2-3 tones per color, limited palette, no anti-aliasing, no gradients, no text, no ground shadow, "
          "flat solid pure magenta (#FF00FF) background.")
GEN_RULE = ("Use the built-in image generation model to create it. Do NOT draw it with code, scripts or by editing "
            "pixels yourself. ")


def sheet_names():
    """art/anims.json 에 등록된 동작 시트 파일 이름(확장자 없이) 모음"""
    try:
        d = json.loads((ROOT / "art" / "anims.json").read_text(encoding="utf-8"))
        return {f"{sid}_{act}" for sid, acts in d.items() for act in acts}
    except Exception:
        return set()


def is_sheet(stem):
    """동작 시트(<id>_<동작>) — 한 장 그림 검사·다시 변환에서 뺀다(tools/anim.py 가 관리)"""
    return stem in sheet_names() or re.search(r"_(idle|walk|attack|hit)$", stem) is not None


def stage(name, status, detail=""):
    """UI 가 읽는 진행 상태 줄."""
    print(f"@@STAGE {name}|{status}|{detail}", flush=True)


def output(path):
    print(f"@@OUTPUT {Path(path).resolve().relative_to(ROOT).as_posix()}", flush=True)


# ================= 기준(스타일) =================
def load_style():
    if STYLE_JSON.exists():
        st = dict(DEFAULT_STYLE)
        st.update(json.loads(STYLE_JSON.read_text(encoding="utf-8")))
        st["has_ref"] = STYLE_REF.exists()
        return st
    return dict(DEFAULT_STYLE, has_ref=False)


def load_meta():
    return json.loads(META.read_text(encoding="utf-8")) if META.exists() else {}


def save_meta(m):
    META.write_text(json.dumps(m, ensure_ascii=False, indent=2), encoding="utf-8")


def pixel_scale(im):
    """그림의 '픽셀 하나' 크기: 같은 색이 이어지는 길이들의 최대공약수. 진짜 1:1 픽셀 아트면 1, 2배 확대본이면 2."""
    im = im.convert("RGBA")
    w, h = im.size
    px = im.load()
    g = 0
    for y in range(h):
        run = 1
        for x in range(1, w + 1):
            if x < w and px[x, y] == px[x - 1, y]:
                run += 1
            else:
                g = math.gcd(g, run)
                run = 1
        if g == 1:
            return 1
    for x in range(w):
        run = 1
        for y in range(1, h + 1):
            if y < h and px[x, y] == px[x, y - 1]:
                run += 1
            else:
                g = math.gcd(g, run)
                run = 1
        if g == 1:
            return 1
    return max(1, g)


def block_factor(im, share=0.8):
    """스내퍼가 격자를 원래의 1/2·1/3 로 잘못 잡으면 그림 한 칸이 2x2·3x3 덩어리가 된다.
    같은 색이 이어지는 길이 대부분이 k 의 배수면 k 를 돌려준다(1 이면 정상)."""
    im = im.convert("RGBA")
    w, h = im.size
    px = im.load()
    runs = []
    for y in range(h):
        run = 1
        for x in range(1, w + 1):
            if x < w and px[x, y] == px[x - 1, y]:
                run += 1
            else:
                if px[x - 1, y][3]:
                    runs.append(run)
                run = 1
    for x in range(w):
        run = 1
        for y in range(1, h + 1):
            if y < h and px[x, y] == px[x, y - 1]:
                run += 1
            else:
                if px[x, y - 1][3]:
                    runs.append(run)
                run = 1
    if len(runs) < 20:
        return 1
    for k in (4, 3, 2):
        if sum(1 for r in runs if r % k == 0) / len(runs) >= share:
            return k
    return 1


def outline_cell(im):
    """원본(큰 그림)에서 '픽셀 한 칸' 크기를 외곽선 두께로 추정. 외곽선은 1칸 두께로 그려지므로
    어두운 줄의 가장 흔한 길이가 곧 한 칸 크기다. 못 찾으면 None."""
    import numpy as np
    from collections import Counter
    a = np.asarray(im.convert("RGBA")).astype(int)
    dark = (a[..., :3].sum(2) < 150) & (a[..., 3] > 0)
    runs = Counter()
    for m in (dark, dark.T):
        for row in m:
            d = np.diff(np.concatenate([[0], row.astype(int), [0]]))
            for L in np.where(d == -1)[0] - np.where(d == 1)[0]:
                if 3 <= L <= 120:
                    runs[int(L)] += 1
    if sum(runs.values()) < 50:
        return None
    best = max(runs, key=runs.get)
    # 주변 ±1 의 가중 평균으로 소수점까지
    tot = sum(runs.get(best + d, 0) for d in (-1, 0, 1))
    return sum((best + d) * runs.get(best + d, 0) for d in (-1, 0, 1)) / tot


def opaque_colors(im):
    im = im.convert("RGBA")
    cols = {}
    for r, g, b, a in im.getdata() if not hasattr(im, "get_flattened_data") else im.get_flattened_data():
        if a >= 128:
            cols[(r, g, b)] = cols.get((r, g, b), 0) + 1
    return cols


def style_set(path, canvas=None, colors=16, palette_from_ref=False):
    """기준 그림을 분석해 art/style.json·style_ref.png·palette.txt 를 만든다."""
    from PIL import Image
    stage("기준 분석", "run", Path(path).name)
    src = Image.open(path).convert("RGBA")
    has_alpha = src.getchannel("A").getextrema()[0] < 128
    im = src if has_alpha else remove_bg(src)
    sc = pixel_scale(im)
    if sc > 1:
        im = im.resize((im.size[0] // sc, im.size[1] // sc), Image.NEAREST)
        how = f"{sc}배 확대본 → 원래 크기로"
    elif max(im.size) > 160:
        # 진짜 픽셀 아트가 아닌 큰 그림(AI 그림 등): 픽셀 스내퍼로 격자를 찾는다
        from pixel_snapper import PixelSnapperConfig, process_file_cli
        RAW.mkdir(parents=True, exist_ok=True)
        tmp_in, tmp_out = RAW / "_styleref.pre.png", RAW / "_styleref.snap.png"
        flat = Image.new("RGBA", im.size, (255, 0, 255, 255))
        flat.alpha_composite(im)
        flat.convert("RGB").save(tmp_in)
        process_file_cli(str(tmp_in), str(tmp_out), PixelSnapperConfig(k_colors=colors))
        im = remove_bg(Image.open(tmp_out))
        how = f"큰 그림 → 픽셀 스내퍼로 격자 복원({im.size[0]}x{im.size[1]})"
    else:
        how = "1:1 픽셀 아트"
    bbox = im.getbbox()
    if not bbox:
        raise SystemExit("기준 그림에서 물체를 찾지 못했어요(전부 배경으로 보임).")
    obj = im.crop(bbox)
    cells = max(obj.size)
    if canvas is None:
        canvas = im.size[0] if (has_alpha and im.size[0] == im.size[1] and im.size[0] >= cells and sc >= 1 and max(src.size) <= 512) else 0
        if not canvas or canvas < cells:
            canvas = int(math.ceil((cells + 4) / 8.0) * 8)
    if cells > canvas:
        raise SystemExit(f"물체({cells}칸)가 캔버스({canvas})보다 커요. --canvas 를 키우세요.")
    # 팔레트: 기준 그림의 색. 너무 많으면 줄인다
    cols = opaque_colors(obj)
    if len(cols) > 32:
        q = obj.convert("RGB").quantize(colors=24)
        pal = q.getpalette()[:24 * 3]
        palette = sorted({tuple(pal[i:i + 3]) for i in range(0, len(pal), 3)})
    else:
        palette = sorted(cols, key=lambda c: -cols[c])
    if palette_from_ref:
        if PALETTE.exists():
            PALETTE.replace(PALETTE.with_suffix(".txt.bak"))
        PALETTE.write_text("# 기준 그림에서 뽑은 팔레트 (style set --palette-from-ref)\n" +
                           "\n".join("#%02x%02x%02x" % c for c in palette) + "\n", encoding="utf-8")
    ref = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    ref.alpha_composite(obj, ((canvas - obj.size[0]) // 2, canvas - obj.size[1] - 1 if obj.size[1] < canvas else 0))
    ref.save(STYLE_REF)
    big = Image.new("RGBA", (canvas, canvas), (255, 0, 255, 255))
    big.alpha_composite(ref)
    big.convert("RGB").resize((canvas * 8, canvas * 8), Image.NEAREST).save(STYLE_REF_BIG)
    st = {"canvas": canvas, "object_cells": cells, "colors": len(palette), "source": str(Path(path).name), "how": how}
    STYLE_JSON.write_text(json.dumps(st, ensure_ascii=False, indent=2), encoding="utf-8")
    stage("기준 분석", "ok", f"캔버스 {canvas}, 물체 {cells}칸, 색 {len(palette)}개")
    output(STYLE_REF_BIG)
    print(f"기준 등록: {how}\n  캔버스 {canvas}x{canvas}, 기준 물체 크기 {cells}칸, 기준 그림 색 {len(palette)}개" + (" → art/palette.txt" if palette_from_ref else " (팔레트는 art/palette.txt 유지)"))
    print("  기존 스프라이트를 이 기준에 맞추려면: python tools/art.py restyle")
    return st


# ================= 생성 백엔드 (무료 구독 로그인만 사용) =================
class QuotaError(RuntimeError):
    pass


def gen_agy(prompt, out_path, ref=None, timeout=420):
    """Antigravity CLI(agy)에게 나노 바나나 그림 생성을 시킨다. 사용자의 구글 로그인 할당량을 쓴다."""
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if out_path.exists():
        out_path.unlink()
    instr = f"Generate an image with your image generation tool (Nano Banana). {GEN_RULE}Prompt: {prompt} "
    if ref:
        instr += (f"Use the reference image at {Path(ref).resolve()} for art style, palette, outline thickness and "
                  "pixel size: the new sprite must look like it belongs to the same game. ")
    instr += (f"Save the result as a PNG file at exactly this path: {out_path.resolve()} . "
              "Do not modify any other files. Reply with only the saved path.")
    cmd = ["agy", "-p", instr, "--mode", "accept-edits", "--print-timeout", f"{timeout}s",
           "--add-dir", str(out_path.parent.resolve())]
    if ref:
        cmd += ["--add-dir", str(Path(ref).resolve().parent)]
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace",
                       cwd=str(out_path.parent), timeout=timeout + 60)
    text = (p.stdout or "") + (p.stderr or "")
    if ("RESOURCE_EXHAUSTED" in text or "quota" in text.lower()) and not out_path.exists():
        reset = text.split("Resets in", 1)[1].split(".")[0].strip() if "Resets in" in text else ""
        raise QuotaError(f"agy 할당량이 다 찼어요{(' (초기화까지 ' + reset + ')') if reset else ''}.")
    if not out_path.exists():
        pngs = sorted(out_path.parent.glob("*.png"), key=lambda q: q.stat().st_mtime, reverse=True)
        if pngs and pngs[0].stat().st_mtime > __import__("time").time() - timeout - 60 and not pngs[0].name.endswith((".pre.png", ".snap.png", ".preview.png")):
            pngs[0].replace(out_path)
    if not out_path.exists():
        raise RuntimeError(f"agy 가 그림을 저장하지 못했어요 (코드 {p.returncode}).\n{text[-1200:]}")
    return "agy (Antigravity, Nano Banana)"


def find_codex():
    """Codex CLI 찾기: CODEX_PATH → PATH 의 codex → (맥) 앱·brew 위치 → (윈도우) 스토어판 앱 안의 codex.exe."""
    load_env()
    if os.environ.get("CODEX_PATH") and Path(os.environ["CODEX_PATH"]).exists():
        return os.environ["CODEX_PATH"]
    import shutil
    w = shutil.which("codex")
    if w:
        return w
    if sys.platform == "darwin":
        for c in (Path("/Applications/Codex.app/Contents/Resources/codex"), Path.home() / ".local" / "bin" / "codex",
                  Path("/opt/homebrew/bin/codex"), Path("/usr/local/bin/codex")):
            if c.exists():
                return str(c)
    if sys.platform != "win32":
        return None
    try:
        loc = subprocess.run(["powershell", "-NoProfile", "-Command",
                              "(Get-AppxPackage OpenAI.Codex | Sort-Object Version -Descending | Select-Object -First 1).InstallLocation"],
                             capture_output=True, text=True, timeout=30).stdout.strip()
        if loc and (Path(loc) / "app" / "resources" / "codex.exe").exists():
            return str(Path(loc) / "app" / "resources" / "codex.exe")
    except Exception:
        pass
    return None


def gen_codex(prompt, out_path, ref=None, timeout=480):
    """Codex(기본 gpt-6.3-astra, 추론 low = 아스트라 6.3 라이트)의 그림 생성 도구. 사용자의 ChatGPT 로그인 사용량을 쓴다."""
    exe = find_codex()
    if not exe:
        raise RuntimeError("Codex 를 찾을 수 없어요. Codex 앱을 설치하거나 .env 에 CODEX_PATH 를 적어 주세요.")
    model = os.environ.get("CODEX_IMAGE_MODEL", "gpt-6.3-astra")
    effort = os.environ.get("CODEX_EFFORT", "low")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if out_path.exists():
        out_path.unlink()
    instr = f"Use your image generation tool to create the following image. {GEN_RULE}Image: {prompt} "
    if ref:
        instr += ("Use the attached reference image for art style, palette, outline thickness and pixel size: "
                  "the new sprite must look like it belongs to the same game. ")
    instr += f"Save the PNG at exactly this path: {out_path.resolve()} . Do not modify any other files. Reply with only the saved path."
    cmd = [exe, "exec", "-m", model, "-c", f'model_reasoning_effort="{effort}"', "--skip-git-repo-check",
           "--ephemeral", "-s", "workspace-write", "-C", str(out_path.parent.resolve())]
    # 주의: -i 는 그림을 여러 개 받는 옵션이라 뒤에 오는 프롬프트까지 그림 경로로 먹는다 → 프롬프트를 먼저 둔다
    cmd.append(instr)
    if ref:
        cmd += ["-i", str(Path(ref).resolve())]
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=timeout)
    text = (p.stdout or "") + (p.stderr or "")
    if any(k in text.lower() for k in ("usage limit", "rate limit", "quota", "429", "too many requests")) and not out_path.exists():
        raise QuotaError("Codex 사용량 한도에 걸렸어요.")
    if not out_path.exists():
        raise RuntimeError(f"Codex 가 그림을 저장하지 못했어요 (코드 {p.returncode}).\n{text[-1200:]}")
    return f"Codex ({model}, effort {effort})"


def generate(prompt, raw, ref, backend):
    """backend=auto 면 agy → codex 순서. 앞이 막히면 다음으로 넘어간다."""
    order = {"auto": ["agy", "codex"], "agy": ["agy"], "codex": ["codex"]}[backend]
    funcs = {"agy": gen_agy, "codex": gen_codex}
    errors = []
    for b in order:
        stage("생성", "run", b)
        try:
            tool = funcs[b](prompt, raw, ref)
            from PIL import Image
            size = Image.open(raw).size
            if max(size) < 256:
                # 그림 모델이 아니라 코드로 작은 그림을 그린 경우 → 품질이 나쁘므로 실패로 본다
                raise RuntimeError(f"생성된 그림이 너무 작아요 {size} — 그림 모델 대신 코드로 그린 것으로 보여요.")
            stage("생성", "ok", f"{tool} · {size[0]}x{size[1]}")
            return tool
        except (QuotaError, RuntimeError, FileNotFoundError, subprocess.TimeoutExpired) as e:
            errors.append(f"{b}: {e}")
            stage("생성", "warn", f"{b} 실패 → 다음 방법" if b != order[-1] else f"{b} 실패")
            print(f"[{b}] {e}", flush=True)
    stage("생성", "fail", "모든 방법 실패")
    raise QuotaError("그림 생성 실패:\n  " + "\n  ".join(errors) +
                     "\n  → 웹(제미나이 앱 등)에서 만들어 art/inbox/<id>.png 로 넣고 'python tools/art.py inbox' 를 쓰세요.")


# ================= 픽셀 변환 =================
def load_palette(path=PALETTE):
    """한 줄에 색 하나: '#RRGGBB  설명'. 첫 단어만 읽는다."""
    cols = []
    if path and Path(path).exists():
        for line in Path(path).read_text(encoding="utf-8").splitlines():
            tok = line.strip().split()
            if tok and re.fullmatch(r"#?[0-9a-fA-F]{6}", tok[0]):
                h = tok[0].lstrip("#")
                cols.append(tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)))
    return cols


def remove_bg(im, tol=90):
    """마젠타 배경(번진 마젠타 포함)과, 모서리에서 이어진 단색 배경을 투명하게."""
    from collections import deque
    im = im.convert("RGBA")
    px = im.load()
    w, h = im.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a and ((r > 255 - tol and b > 255 - tol and g < tol + 40) or (r > 170 and b > 170 and r - g > 90 and b - g > 90 and abs(r - b) < 70)):
                # 보라색 몬스터를 배경으로 착각하지 않게: 밝은 마젠타만 지운다
                px[x, y] = (0, 0, 0, 0)
    corner = px[0, 0]
    if corner[3] != 0:
        q = deque([(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)])
        seen = set()
        while q:
            x, y = q.popleft()
            if (x, y) in seen or not (0 <= x < w and 0 <= y < h):
                continue
            seen.add((x, y))
            c = px[x, y]
            if c[3] == 0 or sum(abs(c[i] - corner[i]) for i in range(3)) < 40:
                px[x, y] = (0, 0, 0, 0)
                q.extend([(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)])
    return im


def to_palette(im, palette):
    if not palette:
        return im
    px = im.load()
    cache = {}
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            r, g, b, a = px[x, y]
            if a < 128:
                px[x, y] = (0, 0, 0, 0)
                continue
            key = (r, g, b)
            if key not in cache:
                cache[key] = min(palette, key=lambda p: (p[0] - r) ** 2 + (p[1] - g) ** 2 + (p[2] - b) ** 2)
            px[x, y] = cache[key] + (255,)
    return im


def pixelize(src, sprite_id, scale=1.0, colors=16, pixel_size=None, palette=True, align="bottom",
             target_cells=None, out_dir=None, keep_grid=False, emit=True):
    """원본 → 배경 제거 → (기준 칸 수에 맞춰) 격자 맞춤 → 캔버스에 배치 → 팔레트 고정 → game/assets/sprites/<id>.png
    핵심: 결과 그림은 '1칸 = 1픽셀'. 칸 수만 물체마다 다르고, 픽셀 하나의 크기는 모든 그림이 같다."""
    from PIL import Image
    from pixel_snapper import PixelSnapperConfig, process_file_cli
    st = load_style()
    target = target_cells or max(4, round(st["object_cells"] * scale))
    RAW.mkdir(parents=True, exist_ok=True)
    out_dir = Path(out_dir) if out_dir else SPRITES
    out_dir.mkdir(parents=True, exist_ok=True)
    src = Path(src)

    stage("픽셀 변환", "run", f"목표 {target}칸")
    im = remove_bg(Image.open(src))
    bbox = im.getbbox()
    if not bbox:
        stage("픽셀 변환", "fail", "물체를 찾지 못함")
        raise SystemExit("그림에서 물체를 찾지 못했어요(전부 배경으로 보임).")
    obj_px = max(bbox[2] - bbox[0], bbox[3] - bbox[1])
    pre = RAW / f"{sprite_id}.pre.png"
    crop = im.crop(bbox)
    pad = max(8, obj_px // 20)
    flat = Image.new("RGBA", (crop.size[0] + pad * 2, crop.size[1] + pad * 2), (255, 0, 255, 255))
    flat.alpha_composite(crop, (pad, pad))
    flat.convert("RGB").save(pre)
    snapped = RAW / f"{sprite_id}.snap.png"

    def snap(cell=None):
        kw = {"k_colors": colors}
        if cell:
            kw["pixel_size_override"] = float(cell)
        process_file_cli(str(pre), str(snapped), PixelSnapperConfig(**kw))
        s = remove_bg(Image.open(snapped))
        b = s.getbbox()
        return s.crop(b) if b else s

    # 1순위: AI 가 실제로 그린 격자를 그대로 찾는다(가장 선명). 결과는 1칸=1픽셀이라 픽셀 크기는 자동 통일.
    # 칸 수를 억지로 맞추면 원래 격자와 어긋나 뭉개진다(실험으로 확인) → 강제는 감지가 엉뚱할 때만.
    if pixel_size:
        sn = snap(pixel_size)
        note, status = f"지정한 한 칸 {float(pixel_size):.1f}px → {sn.size[0]}x{sn.size[1]}칸", "ok"
    elif not keep_grid:
        # 기본: 목표 칸 수로 줄인다(사용자 선택: 작고 약간 뭉개진 쪽이 게임 크기에 맞음)
        sn = snap(obj_px / target)
        note, status = f"목표 {target}칸으로 맞춤 (원본 한 칸 {obj_px / target:.1f}px) → {sn.size[0]}x{sn.size[1]}칸", "ok"
    else:
        sn = snap()
        got = max(sn.size)
        note, status = f"원래 격자 감지 → {sn.size[0]}x{sn.size[1]}칸 (원본 한 칸 약 {obj_px / max(1, got):.0f}px)", "ok"
        oc = outline_cell(crop) if max(crop.size) > 160 else None
        if oc and abs(obj_px / max(1, got) - oc) / oc > 0.3:
            # 스내퍼가 격자를 잘못 잡음(흔히 절반) → 외곽선 두께로 잰 한 칸 크기로 다시
            sn = snap(oc)
            got = max(sn.size)
            note += f" → 외곽선 두께로 잰 한 칸 {oc:.1f}px 로 다시: {sn.size[0]}x{sn.size[1]}칸"
        if target_cells or not (0.5 * target <= got <= 2.0 * target):
            if not target_cells:
                note += f" — 기대({target}칸)와 너무 달라 강제 맞춤"
            sn = snap(obj_px / target)
            note += f" → {sn.size[0]}x{sn.size[1]}칸"
            status = "warn" if not target_cells else "ok"
    k = block_factor(sn)
    if k > 1:
        # 그림 한 칸이 k x k 로 쪼개짐 → 원래 격자로 되돌림(1칸 = 1픽셀 유지)
        from PIL import Image as _I
        sn = sn.resize((max(1, round(sn.size[0] / k)), max(1, round(sn.size[1] / k))), _I.NEAREST)
        note += f" → 한 칸이 {k}x{k} 로 쪼개져 있어 원래 격자로 복원: {sn.size[0]}x{sn.size[1]}칸"
    got = max(sn.size)
    if keep_grid and not target_cells and not pixel_size and abs(got - target) > max(4, target * 0.25):
        note += f" (요청 {target}칸 — 생성기가 블록 수를 다르게 그림. 픽셀 크기는 그대로 1칸=1픽셀)"
        status = "warn"
    if target_cells and abs(got - target) > 2:
        # 스내퍼 결과가 목표와 크게 다르면 칸 단위로 다시 맞춘다(여전히 1칸=1픽셀)
        s = target / got
        sn = sn.resize((max(1, round(sn.size[0] * s)), max(1, round(sn.size[1] * s))), Image.NEAREST)
        note += f" → {sn.size[0]}x{sn.size[1]}칸으로 보정"
        status = "warn"
    stage("픽셀 변환", status, note)

    # 캔버스는 물체 크기에 맞춰 자유롭게(8의 배수, 여백 1칸). 통일하는 건 '픽셀 한 칸 크기'뿐 → 보스는 큰 캔버스
    cw = max(8, int(math.ceil((sn.size[0] + 2) / 8.0) * 8))
    ch = max(8, int(math.ceil((sn.size[1] + 2) / 8.0) * 8))
    canvas_im = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    x = (cw - sn.size[0]) // 2
    y = (ch - sn.size[1]) // 2 if align == "center" else ch - sn.size[1] - 1
    canvas_im.alpha_composite(sn, (x, y))
    pal_cols = load_palette() if palette else []
    if pal_cols:
        stage("팔레트", "run")
        canvas_im = to_palette(canvas_im, pal_cols)
        stage("팔레트", "ok", f"기준 팔레트 {len(pal_cols)}색")
    else:
        stage("팔레트", "skip", "기준 팔레트 없음" if palette else "고정 안 함(새 색 허용)")
    out = out_dir / f"{sprite_id}.png"
    canvas_im.save(out)
    prev = RAW / f"{sprite_id}.preview.png"
    bg = Image.new("RGBA", (cw, ch), (40, 42, 54, 255))
    bg.alpha_composite(canvas_im)
    bg.resize((cw * 8, ch * 8), Image.NEAREST).save(prev)
    if out_dir == SPRITES:
        m = load_meta()
        m[sprite_id] = {"scale": scale, "align": align, "cells": [sn.size[0], sn.size[1]], "colors": colors,
                        "pixel_size": pixel_size, "palette": bool(palette), "keep_grid": bool(keep_grid)}
        save_meta(m)
        stage("게임에 넣기", "ok", out.relative_to(ROOT).as_posix())
    if emit:  # 후보 만들기는 파일을 옮긴 뒤 직접 알린다
        output(prev)
        output(out)
    return out, prev


# ================= 후보 여러 장 → 하나 고르기 =================
VARIATION = (" Variation {k} of {n}: make this one clearly different from the others "
             "(different pose, outfit details or color accents), same character concept.")


def make_candidates(sprite_id, raws, opts, prompt="", tools=None):
    """원본 여러 장을 각각 픽셀 변환해 out/candidates/<id>/ 에 둔다. 게임 스프라이트는 안 바꾼다."""
    import shutil
    d = CAND / sprite_id
    if d.exists():
        shutil.rmtree(d)
    d.mkdir(parents=True)
    info = {"id": sprite_id, "prompt": prompt, "opts": opts, "candidates": []}
    for k, raw in enumerate(raws, 1):
        cid = f"{sprite_id}__c{k}"
        out, prev = pixelize(raw, cid, out_dir=d, emit=False, **opts)
        prev.replace(d / f"c{k}.preview.png")
        out.replace(d / f"c{k}.png")
        (RAW / f"{cid}.pre.png").unlink(missing_ok=True)
        (RAW / f"{cid}.snap.png").unlink(missing_ok=True)
        info["candidates"].append({"k": k, "raw": Path(raw).resolve().relative_to(ROOT).as_posix(),
                                   "tool": (tools or {}).get(k, "")})
        output(d / f"c{k}.preview.png")
    (d / "info.json").write_text(json.dumps(info, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"후보 {len(raws)}장: {d.relative_to(ROOT)} — 통제 UI 그림 탭에서 고르거나 'python tools/art.py pick {sprite_id} <번호>'")
    return d


def pick(sprite_id, k):
    """후보 k 번을 게임 스프라이트로 넣는다(원본은 art/raw/<id>.raw.png 로 복사 → 다시 변환·장부)."""
    import shutil
    d = CAND / sprite_id
    info = json.loads((d / "info.json").read_text(encoding="utf-8"))
    c = next((c for c in info["candidates"] if c["k"] == k), None)
    if not c:
        raise SystemExit(f"후보 {k}번이 없어요")
    raw = RAW / f"{sprite_id}.raw.png"
    shutil.copyfile(ROOT / c["raw"], raw)
    out, prev = pixelize(raw, sprite_id, **info["opts"])
    src = "ai:" + c["tool"] if c["tool"] else "self"
    ledger.add(out, src, license="AI 생성 후 픽셀 변환(Pixel Snapper)", prompt=info.get("prompt", ""), note=f"후보 {k}번 선택")
    stage("장부", "ok", "assets_ledger.json")
    discard(sprite_id, keep_raw=k)
    print(f"후보 {k}번을 넣었어요: {out.relative_to(ROOT)}\n확대 미리보기: {prev.relative_to(ROOT)}")


def discard(sprite_id, keep_raw=None):
    """후보 폴더와 고르지 않은 원본을 지운다."""
    import shutil
    d = CAND / sprite_id
    if (d / "info.json").exists():
        info = json.loads((d / "info.json").read_text(encoding="utf-8"))
        for c in info["candidates"]:
            if c["k"] != keep_raw:
                (ROOT / c["raw"]).unlink(missing_ok=True)
    if keep_raw:
        (RAW / f"{sprite_id}.cand{keep_raw}.raw.png").unlink(missing_ok=True)
    shutil.rmtree(d, ignore_errors=True)


# ================= 규격 검사 =================
def audit():
    from PIL import Image
    st = load_style()
    meta = load_meta()
    pal = set(load_palette())
    files = sorted(f for f in SPRITES.glob("*.png") if not is_sheet(f.stem)) if SPRITES.exists() else []
    stage("규격 검사", "run", f"{len(files)}개")
    if not files:
        print("검사할 스프라이트가 없어요.")
        stage("규격 검사", "ok", "스프라이트 없음")
        return 0
    hard, warn = 0, 0
    print(f"기준: 픽셀 한 칸 = 1픽셀(모든 그림 공통), 배율 1.0 물체 = {st['object_cells']}칸. 그림 크기는 자유."
          + ("" if st["has_ref"] else "  ※ 기준 그림 미등록 — 'python tools/art.py style set <그림>' 권장"))
    for f in files:
        im = Image.open(f).convert("RGBA")
        probs, notes = [], []
        sc = pixel_scale(im)
        if sc > 1:
            probs.append(f"픽셀 하나가 {sc}x{sc} 크기(확대된 그림) — 1칸=1픽셀 아님")
        bb = im.getbbox()
        if bb:
            cells = max(bb[2] - bb[0], bb[3] - bb[1])
            exp = round(st["object_cells"] * meta.get(f.stem, {}).get("scale", 1.0))
            if abs(cells - exp) > max(2, exp * 0.15):
                notes.append(f"물체 {cells}칸 (기대 {exp}칸)")
        bf = block_factor(im)
        if sc == 1 and bf > 1:
            probs.append(f"그림 한 칸이 대부분 {bf}x{bf} 덩어리 — 픽셀 크기가 다른 그림의 {bf}배")
        if pal and meta.get(f.stem, {}).get("palette"):
            off = [c for c in opaque_colors(im) if c not in pal]
            if off:
                notes.append(f"팔레트 밖 색 {len(off)}개")
        if f.stem not in meta:
            notes.append("도구로 만들지 않은 그림(배율 기록 없음)")
        if probs:
            hard += 1
            print(f"  ✗ {f.name}: " + "; ".join(probs + notes))
        elif notes:
            warn += 1
            print(f"  △ {f.name}: " + "; ".join(notes))
        else:
            print(f"  ✓ {f.name}  ({im.size[0]}x{im.size[1]})")
    print(f"결과: 규격 위반 {hard}개, 주의 {warn}개 / 전체 {len(files)}개")
    if hard:
        print("규격 위반 그림은 'python tools/art.py restyle' 또는 원본에서 다시 pixelize 하세요.")
    stage("규격 검사", "fail" if hard else ("warn" if warn else "ok"), f"위반 {hard} · 주의 {warn}")
    return 1 if hard else 0


def restyle():
    meta = load_meta()
    ids = sorted(set(meta) | {p.stem for p in SPRITES.glob("*.png") if not is_sheet(p.stem)}) if SPRITES.exists() else []
    done, missing = 0, []
    for sid in ids:
        raw = None
        for cand in (RAW / f"{sid}.raw.png", DONE / f"{sid}.png"):
            if cand.exists():
                raw = cand
                break
        if not raw:
            missing.append(sid)
            continue
        m = meta.get(sid, {})
        print(f"[{sid}] 다시 변환 (원본 {raw.relative_to(ROOT)})")
        pixelize(raw, sid, m.get("scale", 1.0), m.get("colors", 16), m.get("pixel_size"), m.get("palette", True), m.get("align", "bottom"), keep_grid=m.get("keep_grid", False))
        done += 1
    print(f"다시 변환 {done}개" + (f", 원본 없음 {len(missing)}개: {', '.join(missing)}" if missing else ""))
    return 0


# ================= 셀프테스트 =================
def selftest():
    """16x16 칼 그림 → AI 그림처럼 망가뜨림(칸 크기 22~26px 불규칙, 살짝 흐림, 잡음, 마젠타 배경) → 변환 → 원래 격자 복원 확인.
    그리고 같은 그림을 다른 확대율(12배)로 만들어도 '같은 칸 수'로 나오는지(= 픽셀 크기 통일) 확인."""
    import random
    from PIL import Image, ImageFilter
    OUT.mkdir(exist_ok=True)
    art = [
        "..............KK", ".............KWK", "............KWGK", "...........KWGK.",
        "..........KWGK..", ".........KWGK...", "..K.....KWGK....", "..KK...KWGK.....",
        "...KK.KWGK......", "....KKWGK.......", ".....KRK........", "....KRRK........",
        "...KRKKRK.......", "..KRK..KK.......", "..KK............", "................",
    ]
    cmap = {"K": (30, 24, 40), "W": (235, 235, 245), "G": (150, 160, 180), "R": (190, 40, 50)}
    small = Image.new("RGB", (16, 16), (255, 0, 255))
    for y, row in enumerate(art):
        for x, ch in enumerate(row):
            if ch in cmap:
                small.putpixel((x, y), cmap[ch])

    def ai_like(cell_lo, cell_hi, seed):
        rnd = random.Random(seed)
        xs, ys = [0], [0]
        for _ in range(16):
            xs.append(xs[-1] + rnd.randint(cell_lo, cell_hi))
            ys.append(ys[-1] + rnd.randint(cell_lo, cell_hi))
        big = Image.new("RGB", (xs[-1], ys[-1]))
        for gy in range(16):
            for gx in range(16):
                big.paste(small.getpixel((gx, gy)), (xs[gx], ys[gy], xs[gx + 1], ys[gy + 1]))
        big = big.filter(ImageFilter.GaussianBlur(0.8))
        px = big.load()
        for y in range(big.size[1]):
            for x in range(big.size[0]):
                r, g, b = px[x, y]
                n = rnd.randint(-10, 10)
                px[x, y] = (max(0, min(255, r + n)), max(0, min(255, g + n)), max(0, min(255, b + n)))
        return big

    orig = sum(row.count(c) for row in art for c in "KWGR")
    results = []
    for name, lo, hi in (("big", 22, 26), ("small", 11, 13)):
        src = OUT / f"selftest_{name}_ai_like.png"
        ai_like(lo, hi, 1).save(src)
        out, prev = pixelize(src, f"_selftest_{name}", target_cells=15, palette=False, align="center", out_dir=OUT)
        res = Image.open(out).convert("RGBA")
        bb = res.getbbox()
        w, h = (bb[2] - bb[0], bb[3] - bb[1]) if bb else (0, 0)
        opaque = res.getchannel("A").point(lambda v: 255 if v else 0).histogram()[255]
        results.append((name, w, h, opaque, pixel_scale(res)))
        print(f"[{name}: 원본 칸 {lo}~{hi}px, 입력 {Image.open(src).size}] → 물체 {w}x{h}칸, 칠해진 칸 {opaque} (원본 {orig}), 픽셀크기 {pixel_scale(res)}")
    ok = all(13 <= max(w, h) <= 17 and abs(op - orig) <= orig * 0.3 and sc == 1 for _, w, h, op, sc in results)
    ok = ok and abs(max(results[0][1:3]) - max(results[1][1:3])) <= 1
    print("셀프테스트 " + ("통과: 확대율이 다른 두 입력이 같은 칸 수·같은 픽셀 크기로 복원됐어요" if ok else "실패"))
    return 0 if ok else 1


# ================= 명령 =================
def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    def common(p):
        p.add_argument("--scale", type=float, default=1.0, help="기준 물체 크기 대비 배율 (1.0 = 기준과 같은 칸 수)")
        p.add_argument("--align", choices=["bottom", "center"], default="bottom", help="bottom=발이 바닥에 / center=가운데")
        p.add_argument("--colors", type=int, default=16)
        p.add_argument("--pixel-size", type=float, help="원본 한 칸 크기를 직접 지정(보통 자동)")
        p.add_argument("--keep-grid", action="store_true", help="목표 칸 수로 줄이지 않고 AI 가 그린 원래 격자 그대로(더 선명, 더 큼)")
        p.add_argument("--free-colors", action="store_true", help="팔레트 고정 끄기(기본은 art/palette.txt 의 어둑한 색으로 고정)")

    p = sub.add_parser("gen"); p.add_argument("id"); p.add_argument("subject")
    p.add_argument("--backend", choices=["auto", "agy", "codex"], default="auto")
    p.add_argument("--ref", help="화풍 참고 그림(생략하면 등록된 기준 그림을 자동 사용)")
    p.add_argument("--count", type=int, default=1, help="후보 몇 장(1~4). 2장 이상이면 out/candidates 에 두고 pick 으로 고른다. 장수만큼 사용량을 씀"); common(p)
    p = sub.add_parser("pick"); p.add_argument("id"); p.add_argument("k", type=int)
    p = sub.add_parser("discard"); p.add_argument("id")
    p = sub.add_parser("pixelize"); p.add_argument("src"); p.add_argument("id")
    p.add_argument("--source", default="self", help="장부에 적을 출처 (예: ai:gemini-app)"); common(p)
    p = sub.add_parser("inbox"); p.add_argument("--source", default="ai:Gemini 앱 (Nano Banana, 웹에서 직접 생성)"); common(p)
    p = sub.add_parser("style"); p.add_argument("action", choices=["set", "show"]); p.add_argument("path", nargs="?")
    p.add_argument("--canvas", type=int); p.add_argument("--colors", type=int, default=16)
    p.add_argument("--palette-from-ref", action="store_true", help="팔레트도 기준 그림의 색으로 바꾸기(기본은 art/palette.txt 유지)")
    sub.add_parser("audit"); sub.add_parser("restyle"); sub.add_parser("selftest")
    a = ap.parse_args()
    record_activity("style" if a.cmd in ("style", "audit", "restyle") else "art",
                    "art.py " + a.cmd + (" " + a.id if getattr(a, "id", None) else ""))

    if a.cmd == "selftest":
        sys.exit(selftest())
    if a.cmd == "audit":
        sys.exit(audit())
    if a.cmd == "restyle":
        sys.exit(restyle())
    if a.cmd == "style":
        if a.action == "set":
            if not a.path:
                sys.exit("기준 그림 경로를 주세요: python tools/art.py style set 그림.png")
            style_set(a.path, a.canvas, a.colors, a.palette_from_ref)
        else:
            st = load_style()
            print(json.dumps(st, ensure_ascii=False, indent=2))
            print(f"팔레트 {len(load_palette())}색 (art/palette.txt)")
        return

    if a.cmd == "pick":
        pick(a.id, a.k)
        return
    if a.cmd == "discard":
        discard(a.id)
        print(f"{a.id} 후보를 지웠어요")
        return
    pal = not a.free_colors
    st = load_style()
    if a.cmd == "gen":
        cells = max(4, round(st["object_cells"] * a.scale))
        prompt = PROMPT.format(subject=a.subject, cells=cells, block=max(6, round(1000 / (cells + 6))))
        ref = a.ref or (str(STYLE_REF_BIG) if STYLE_REF_BIG.exists() else None)
        if ref:
            print(f"화풍 참고: {Path(ref).resolve().relative_to(ROOT) if Path(ref).resolve().is_relative_to(ROOT) else ref}")
        if a.count > 1:
            n = max(2, min(4, a.count))
            raws, tools = [], {}
            for k in range(1, n + 1):
                stage("생성", "run", f"후보 {k}/{n}")
                raw = RAW / f"{a.id}.cand{k}.raw.png"
                vprompt = PROMPT.format(subject=a.subject + VARIATION.format(k=k, n=n), cells=cells,
                                        block=max(6, round(1000 / (cells + 6))))
                try:
                    tools[len(raws) + 1] = generate(vprompt, raw, ref, a.backend)
                    raws.append(raw)
                except QuotaError as e:
                    print(f"후보 {k} 실패: {e}")
                    break
            if not raws:
                sys.exit("후보를 하나도 못 만들었어요(사용량 막힘)")
            opts = {"scale": a.scale, "colors": a.colors, "pixel_size": a.pixel_size, "palette": pal,
                    "align": a.align, "keep_grid": a.keep_grid}
            make_candidates(a.id, raws, opts, prompt=prompt, tools=tools)
            stage("게임에 넣기", "skip", f"후보 {len(raws)}장 — 골라야 들어가요")
            return
        raw = RAW / f"{a.id}.raw.png"
        try:
            tool = generate(prompt, raw, ref, a.backend)
        except QuotaError as e:
            sys.exit(str(e))
        output(raw)
        out, prev = pixelize(raw, a.id, a.scale, a.colors, a.pixel_size, pal, a.align, keep_grid=a.keep_grid)
        ledger.add(out, "ai:" + tool, license="AI 생성 후 픽셀 변환(Pixel Snapper)", prompt=prompt)
        stage("장부", "ok", "assets_ledger.json")
        print(f"완료: {out.relative_to(ROOT)}\n원본: {raw.relative_to(ROOT)}\n확대 미리보기: {prev.relative_to(ROOT)}")
    elif a.cmd == "pixelize":
        out, prev = pixelize(a.src, a.id, a.scale, a.colors, a.pixel_size, pal, a.align, keep_grid=a.keep_grid)
        ledger.add(out, a.source, license="", note=f"원본 {a.src}")
        stage("장부", "ok", "assets_ledger.json")
        print(f"완료: {out.relative_to(ROOT)}\n확대 미리보기: {prev.relative_to(ROOT)}")
    elif a.cmd == "inbox":
        INBOX.mkdir(parents=True, exist_ok=True)
        DONE.mkdir(parents=True, exist_ok=True)
        files = [f for f in INBOX.iterdir() if f.is_file() and f.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp")]
        if not files:
            print(f"처리할 그림이 없어요. {INBOX.relative_to(ROOT)} 에 <유닛id>.png 로 넣으세요.")
        for f in files:
            out, prev = pixelize(f, f.stem, a.scale, a.colors, a.pixel_size, pal, a.align, keep_grid=a.keep_grid)
            ledger.add(out, a.source, license="AI 생성 후 픽셀 변환(Pixel Snapper)", note=f"원본 {f.name}")
            f.replace(DONE / f.name)
            print(f"완료: {out.relative_to(ROOT)}  (미리보기 {prev.relative_to(ROOT)})")
        stage("장부", "ok", f"{len(files)}개")


if __name__ == "__main__":
    main()
