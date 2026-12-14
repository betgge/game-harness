"""프레임 애니메이션 시트 만들기.

두 가지 방법:
  1) 코드로(사용량 0):  python tools/anim.py proc <id> [--actions idle,walk,attack,hit]
     게임 그림 한 장에서 픽셀을 정수 칸 단위로 옮겨 프레임을 만든다(숨쉬기·걸음·젖힘→찌르기→복귀·맞아서 젖힘).
     픽셀 크기·팔레트가 절대 안 깨진다. 팔다리가 크게 움직이지는 않는다.
  2) AI 시트(구독 사용량 씀): python tools/anim.py gen <id> <action> --frames 4 --count 3
     게임 그림을 참고로 보여 주고 '한 그림에 여러 프레임 가로 한 줄'로 그리게 한다 → 나누기·픽셀 맞춤·발 정렬·팔레트 → 후보.
     python tools/anim.py pick <id> <action> <번호> / discard <id> <action>

결과: game/assets/sprites/<id>_<action>.png (가로 시트) + art/anims.json → game/data/anims.lua(자동 생성)
"""
import argparse
import re
import json
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import ART, OUT, ROOT, SPRITES, record_activity  # noqa: E402
import ledger  # noqa: E402

ANIMS_JSON = ART / "anims.json"
ANIMS_LUA = ROOT / "game" / "data" / "anims.lua"
CAND = OUT / "candidates_anim"
ACTIONS = ("idle", "walk", "attack", "hit")
FPS = {"idle": 2, "walk": 8, "attack": 0, "hit": 0}   # 그 밖의 동작(스킬 등)은 가져올 때 정한 fps(기본 10)로 반복
PAD_X, PAD_TOP = 3, 1   # 코드 프레임은 몸을 기울이므로 좌우 3·위 1 칸 여유(가운데·바닥 기준은 그대로)


def stage(name, status, detail=""):
    print(f"@@STAGE {name}|{status}|{detail}", flush=True)


def output(path):
    print(f"@@OUTPUT {Path(path).resolve().relative_to(ROOT).as_posix()}", flush=True)


# ---------------- anims.json ↔ anims.lua ----------------
def load_anims():
    return json.loads(ANIMS_JSON.read_text(encoding="utf-8")) if ANIMS_JSON.exists() else {}


def save_anims(data):
    ANIMS_JSON.write_text(json.dumps(data, ensure_ascii=False, indent=1), encoding="utf-8")
    lines = ["-- 자동 생성 파일: tools/anim.py (proc / gen). 손으로 고치지 말 것 — 원본은 art/anims.json",
             "-- 시트: game/assets/sprites/<id>_<action>.png (가로로 frames 칸, 칸 크기 w x h)", "return {"]
    for sid in sorted(data):
        acts = ", ".join(f"{a} = {{ frames = {v['frames']}, fps = {v.get('fps') or 8}, w = {v['w']}, h = {v['h']} }}"
                         for a, v in sorted(data[sid].items()))
        lines.append(f"  {sid} = {{ {acts} }},")
    lines.append("}")
    ANIMS_LUA.write_text("\n".join(lines) + "\n", encoding="utf-8")


# ---------------- 코드로 프레임 ----------------
def _px(im):
    return im.load()


def padded(base):
    """좌우 PAD_X, 위 PAD_TOP 칸 여유를 둔 캔버스(가운데·바닥 위치는 그대로)."""
    from PIL import Image
    w, h = base.size
    out = Image.new("RGBA", (w + PAD_X * 2, h + PAD_TOP), (0, 0, 0, 0))
    out.paste(base, (PAD_X, PAD_TOP))
    return out


def bbox_rows(im):
    b = im.getbbox()
    return b[1], b[3] - 1, (b[0] + b[2]) // 2  # 위 줄, 아래 줄, 가운데 열


def transform(base, row_dx=lambda y: 0, upper_dy=0, split=None, legs_dx=None):
    """정수 칸 이동만으로 새 프레임: 줄마다 좌우 이동(row_dx), 윗몸(split 위)을 위아래로(upper_dy),
    다리 줄(split 아래)은 왼쪽/오른쪽 절반을 legs_dx=(왼쪽, 오른쪽)만큼."""
    from PIL import Image
    w, h = base.size
    src = _px(base)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    dst = _px(out)
    top, bottom, cx = bbox_rows(base)
    split = split if split is not None else bottom + 1
    # 다리
    for y in range(split, h):
        for x in range(w):
            p = src[x, y]
            if p[3] == 0:
                continue
            dx = row_dx(y)
            if legs_dx:
                dx += legs_dx[0] if x < cx else legs_dx[1]
            nx = x + dx
            if 0 <= nx < w:
                dst[nx, y] = p
    # 윗몸(나중에 그려서 경계에서 다리를 덮음 → 끊김 없음)
    for y in range(0, split):
        for x in range(w):
            p = src[x, y]
            if p[3] == 0:
                continue
            nx, ny = x + row_dx(y), y + upper_dy
            if 0 <= nx < w and 0 <= ny < h:
                dst[nx, ny] = p
    # 윗몸을 올렸으면 경계 줄을 원래 줄로 메워서 몸이 끊기지 않게(늘어나는 느낌)
    if upper_dy < 0:
        for x in range(w):
            if src[x, split - 1][3] and not dst[x, split - 1][3]:
                dst[x, split - 1] = src[x, split - 1]
    return out


def lean(top, legs_top, px):
    """윗몸 기울이기: 머리 쪽이 px 칸, 허리(다리 시작)에서 0칸. 정수만."""
    def f(y):
        if y >= legs_top:
            return 0
        t = (legs_top - y) / max(1, legs_top - top)
        return int(round(px * t))
    return f


# ---------------- 무기 휘두르기(코드) ----------------
SKIN = {(0xe8, 0xb0, 0x8a), (0xb8, 0x7a, 0x5a)}


def _lum(c):
    return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]


def find_weapon(base):
    """무기 찾기: 가장 밝은 색(칼날)의 가장 큰 덩어리 → 위아래로 이어진 손잡이까지(손=살색 줄 바로 위에서 멈춤).
    돌려줌: (무기 픽셀 집합, 축(손 가운데) x, y) / 못 찾으면 None"""
    w, h = base.size
    px = base.load()
    cols = {}
    for y in range(h):
        for x in range(w):
            if px[x, y][3]:
                cols[px[x, y][:3]] = cols.get(px[x, y][:3], 0) + 1
    if not cols:
        return None
    bright = max((c for c in cols if cols[c] >= 6), key=_lum, default=None)
    if bright is None or _lum(bright) < 200:
        return None

    def comp(seed, ok):
        seen, st = {seed}, [seed]
        while st:
            x, y = st.pop()
            for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in seen and ok(nx, ny):
                    seen.add((nx, ny)); st.append((nx, ny))
        return seen
    blades, done = [], set()
    for y in range(h):
        for x in range(w):
            if (x, y) not in done and px[x, y][3] and px[x, y][:3] == bright:
                c = comp((x, y), lambda a, b: px[a, b][3] and px[a, b][:3] == bright)
                done |= c; blades.append(c)
    blade = max(blades, key=len)
    if len(blade) < 6:
        return None
    bx0, bx1 = min(x for x, _ in blade), max(x for x, _ in blade)
    by1 = max(y for _, y in blade)
    # 손: 칼날 아래, 칼날 가로 범위 ±5 안의 첫 살색 줄
    hand = None
    for y in range(by1 + 1, h):
        xs = [x for x in range(max(0, bx0 - 5), min(w, bx1 + 6)) if px[x, y][3] and px[x, y][:3] in SKIN]
        if xs:
            hand = (y, xs); break
    if not hand:
        return None
    ylim = hand[0] - 1
    wpn = comp(next(iter(blade)), lambda a, b: b <= ylim and px[a, b][3] > 0)
    if any(x < bx0 - 8 for x, _ in wpn) or len(wpn) > len(blade) * 4:
        return None   # 몸까지 번짐 → 무기만 못 떼어냄
    # 칼에 붙은 외곽선(칼날 옆 검은 테두리)도 포함됨. 축 = 손 가운데
    return wpn, (min(hand[1]) + max(hand[1])) / 2 + 0.5, hand[0] + 0.5


def _scale2x(im):
    from PIL import Image
    w, h = im.size
    s = im.load()
    out = Image.new("RGBA", (w * 2, h * 2))
    d = out.load()
    for y in range(h):
        for x in range(w):
            P = s[x, y]
            A = s[x, y - 1] if y > 0 else P
            B = s[x + 1, y] if x < w - 1 else P
            C = s[x - 1, y] if x > 0 else P
            D = s[x, y + 1] if y < h - 1 else P
            e0 = e1 = e2 = e3 = P
            if C == A and C != D and A != B: e0 = A
            if A == B and A != C and B != D: e1 = B
            if D == C and D != B and C != A: e2 = C
            if B == D and B != A and D != C: e3 = D
            d[2 * x, 2 * y], d[2 * x + 1, 2 * y], d[2 * x, 2 * y + 1], d[2 * x + 1, 2 * y + 1] = e0, e1, e2, e3
    return out


def rotsprite(im, pivot, deg, dst_pivot, size):
    """픽셀 그림 회전(RotSprite 방식): 8배로 부드럽게 키움 → 축 기준 회전(최근접) → 칸 가운데 샘플로 1배.
    새 색이 생기지 않는다."""
    import math
    from PIL import Image
    big = _scale2x(_scale2x(_scale2x(im)))
    bp = big.load()
    bw, bh = big.size
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    d = out.load()
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)
    for y in range(size[1]):
        for x in range(size[0]):
            # 목적지 칸 가운데 → 원래 좌표(역회전)
            dx, dy = x + 0.5 - dst_pivot[0], y + 0.5 - dst_pivot[1]
            sx = ca * dx + sa * dy + pivot[0]
            sy = -sa * dx + ca * dy + pivot[1]
            ix, iy = int(math.floor(sx * 8)), int(math.floor(sy * 8))
            if 0 <= ix < bw and 0 <= iy < bh and bp[ix, iy][3]:
                d[x, y] = bp[ix, iy]
    return out


def smear(size, pivot, a0, a1, r_in, r_out, color):
    """휘두른 궤적(잔상): 축 중심, 각도 a0→a1(시계 방향, 위쪽=0도), 끝으로 갈수록 두꺼운 초승달"""
    import math
    from PIL import Image
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    d = out.load()
    for y in range(size[1]):
        for x in range(size[0]):
            dx, dy = x + 0.5 - pivot[0], y + 0.5 - pivot[1]
            r = math.hypot(dx, dy)
            ang = math.degrees(math.atan2(dx, -dy))  # 위=0, 시계 방향 +
            t = (ang - a0) / (a1 - a0) if a1 != a0 else 0
            if 0 <= t <= 1:
                inner = r_out - (r_out - r_in) * (t ** 0.8)   # 끝쪽일수록 안쪽까지 채움
                if inner <= r <= r_out:
                    d[x, y] = color + (255,)
    return out


def weapon_frames(base, faces, info, arm_box=None, shoulder=None):
    """칼 휘두르기 4프레임 — 팔(소매+손)과 칼을 몸에서 떼어 어깨를 축으로 돌리고, 손목도 꺾는다.
    젖힘(팔을 머리 위로, 칼은 등 뒤로) → 내리침(팔 앞아래, 큰 잔상) → 따라감(칼끝 아래) → 복귀"""
    import math
    from PIL import Image
    wpn, hx, hy = info
    w, h = base.size
    src = base.load()
    # 팔 상자: 기본은 손에서 뒤로 4칸·앞으로 2칸, 손 줄 위 1칸~아래 2칸
    if arm_box is None:
        arm_box = (int(hx - 0.5) - 5, int(hy - 0.5) - 1, int(hx - 0.5) + 2, int(hy - 0.5) + 2)
    ax0, ay0, ax1, ay1 = arm_box
    if shoulder is None:
        shoulder = (ax0 + 0.5, hy)
    sx, sy = shoulder
    arm = {(x, y) for x in range(ax0, ax1 + 1) for y in range(ay0, ay1 + 1)
           if 0 <= x < w and 0 <= y < h and src[x, y][3] and (x, y) not in wpn}
    body = base.copy(); bp = body.load()
    sword = Image.new("RGBA", (w, h), (0, 0, 0, 0)); sp = sword.load()
    armim = Image.new("RGBA", (w, h), (0, 0, 0, 0)); ap = armim.load()
    for x, y in wpn:
        sp[x, y] = src[x, y]; bp[x, y] = (0, 0, 0, 0)
    for x, y in arm:
        ap[x, y] = src[x, y]; bp[x, y] = (0, 0, 0, 0)
    tip = max(wpn, key=lambda q: (q[0] + 0.5 - hx) ** 2 + (q[1] + 0.5 - hy) ** 2)
    blade_col = max({src[x, y][:3] for x, y in wpn if src[x, y][3]}, key=_lum)
    fw = faces
    top, bottom, cx = bbox_rows(base)
    hgt = bottom - top + 1
    legs = bottom - max(2, round(hgt * 0.28)) + 1

    def rot(px_, py_, deg, ox, oy):
        a = math.radians(deg)
        dx, dy = px_ - ox, py_ - oy
        return ox + math.cos(a) * dx - math.sin(a) * dy, oy + math.sin(a) * dx + math.cos(a) * dy

    # (몸 기울기, 몸 위아래, 다리 벌림, 팔 회전, 손목 회전, 잔상?) — 각도는 시계 방향 +, 바라보는 쪽 기준
    poses = [(-2, 1, 0, -115, -35, False),   # 젖힘: 팔을 머리 위로 치켜들고 칼은 등 뒤로 넘김
             (3, 0, 1, 40, 45, True),        # 내리침: 몸 앞으로 확, 팔 앞아래, 손목 꺾어 칼 앞아래 + 잔상
             (2, 0, 1, 70, 55, False),       # 따라감: 팔이 더 내려가고 칼끝 아래
             (1, 0, 0, 10, 15, False)]       # 복귀: 팔을 앞으로, 칼을 다시 듦
    frames = []
    prev_tip = None
    for lean_px, dy, spread, arm_deg, wrist_deg, sm in poses:
        f = lean(top, legs, lean_px * fw)
        moved = transform(body, row_dx=f, upper_dy=dy, split=legs, legs_dx=(-spread * fw, spread * fw) if spread else None)
        nsx = sx + f(int(sy)); nsy = sy + (dy if sy < legs else 0)          # 어깨는 몸과 같이 움직임
        ad = arm_deg * fw
        td = (arm_deg + wrist_deg) * fw
        # 손 위치 = 어깨 기준으로 팔 회전
        nhx, nhy = rot(hx, hy, ad, sx, sy)
        nhx += nsx - sx; nhy += nsy - sy
        arm_r = rotsprite(armim, (sx, sy), ad, (nsx, nsy), (w, h))
        sw_r = rotsprite(sword, (hx, hy), td, (nhx, nhy), (w, h))
        ntx, nty = rot(tip[0] + 0.5, tip[1] + 0.5, td, hx, hy)
        ntx += nhx - hx; nty += nhy - hy
        out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        if sm and prev_tip:
            # 잔상: 어깨 중심, 젖힘 때 칼끝 각도 → 지금 칼끝 각도까지, 칼끝이 지나간 큰 호
            a1 = math.degrees(math.atan2(ntx - nsx, -(nty - nsy)))
            a0 = math.degrees(math.atan2(prev_tip[0] - nsx, -(prev_tip[1] - nsy)))
            if fw < 0:
                a0, a1 = a1, a0
            if a1 < a0:
                a1 += 360
            r = math.hypot(ntx - nsx, nty - nsy)
            out.alpha_composite(smear((w, h), (nsx, nsy), a0 + 0.35 * (a1 - a0), a1, r * 0.55, r + 0.5, blade_col))
        out.alpha_composite(moved)
        out.alpha_composite(sw_r)     # 칼 → 그 위에 팔(손이 칼자루를 쥔 모양)
        out.alpha_composite(arm_r)
        frames.append(out)
        prev_tip = (ntx, nty)
    return frames


def proc_frames(base, action, faces=1, weapon=None):
    top, bottom, cx = bbox_rows(base)
    hgt = bottom - top + 1
    legs = bottom - max(2, round(hgt * 0.28)) + 1        # 다리 시작 줄
    chest = top + round(hgt * 0.55)                     # 숨쉬기: 가슴 위만 내려앉음
    fw = faces
    if action == "idle":
        return [base.copy(), transform(base, upper_dy=1, split=chest)]
    if action == "walk":
        return [base.copy(),
                transform(base, upper_dy=-1, split=legs),
                transform(base, split=legs, legs_dx=(-1, 1)),
                transform(base, upper_dy=-1, split=legs)]
    if action == "attack" and weapon:
        return weapon_frames(base, fw, weapon)
    if action == "attack":
        return [transform(base, row_dx=lean(top, legs, -2 * fw), upper_dy=1, split=legs),   # 준비: 뒤로 젖히며 웅크림
                transform(base, row_dx=lean(top, legs, 3 * fw), split=legs, legs_dx=(-fw, fw)),  # 충격: 앞으로 확
                transform(base, row_dx=lean(top, legs, 1 * fw), split=legs)]                 # 복귀
    if action == "hit":
        return [transform(base, row_dx=lean(top, legs, -2 * fw), upper_dy=1, split=legs)]
    raise ValueError(action)


def to_sheet(frames):
    from PIL import Image
    w, h = frames[0].size
    sheet = Image.new("RGBA", (w * len(frames), h), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        sheet.alpha_composite(f, (i * w, 0))
    return sheet


def preview(sheet, n, path, scale=6):
    """미리보기: 프레임 띠(번호 칸 + 어두운 바탕) 확대"""
    from PIL import Image
    w, h = sheet.size[0] // n, sheet.size[1]
    bg = Image.new("RGBA", ((w + 2) * n, h + 2), (40, 42, 54, 255))
    for i in range(n):
        tile = Image.new("RGBA", (w, h), (52, 54, 70, 255) if i % 2 else (44, 46, 60, 255))
        tile.alpha_composite(sheet.crop((i * w, 0, (i + 1) * w, h)))
        bg.paste(tile, (1 + i * (w + 2), 1))
    bg.resize((bg.size[0] * scale, bg.size[1] * scale), Image.NEAREST).save(path)


def faces_of(sid):
    import re
    for f in ("symbols.lua", "enemies.lua", "roster.lua", "hero.lua"):
        p = ROOT / "game" / "data" / f
        if not p.exists():
            continue
        t = p.read_text(encoding="utf-8")
        m = re.search(r'(?:id|sprite)\s*=\s*"' + sid + r'"[^\n]*?faces\s*=\s*(-?1)', t)
        if m:
            return int(m.group(1))
    return 1


def check_frames(frames, base):
    """자동 검사: 프레임 수·색(원본에 없는 색 금지)·발 위치 흔들림"""
    colors = {p for p in base.get_flattened_data() if p[3]}
    problems = []
    feet = set()
    for i, f in enumerate(frames, 1):
        extra = {p for p in f.get_flattened_data() if p[3]} - colors
        if extra:
            problems.append(f"{i}번: 원본에 없는 색 {len(extra)}개")
        b = f.getbbox()
        if not b:
            problems.append(f"{i}번: 비어 있음")
            continue
        feet.add(b[3])
    if len(feet) > 1:
        problems.append(f"발 위치가 프레임마다 다름 {sorted(feet)}")
    return problems


def cmd_proc(sid, actions):
    from PIL import Image
    src = SPRITES / f"{sid}.png"
    if not src.exists():
        raise SystemExit(f"그림이 없어요: {src.relative_to(ROOT)}")
    raw = Image.open(src).convert("RGBA")
    base = padded(raw)
    fw = faces_of(sid)
    wraw = find_weapon(raw)
    data = load_anims()
    data.setdefault(sid, {})
    for act in actions:
        stage("프레임 만들기", "run", f"{sid} {act}")
        b = base
        weapon = None
        if act == "attack" and wraw:
            # 칼이 한 바퀴 돌 수 있게 좌우·위 여유를 칼 길이만큼(가운데·바닥 기준은 그대로)
            import math
            from PIL import Image as _I
            wpn, px_, py_ = wraw
            L = max(math.hypot(x + 0.5 - px_, y + 0.5 - py_) for x, y in wpn)
            ex = max(PAD_X, int(math.ceil(px_ + L - raw.size[0])) + 7, int(math.ceil(L - px_)) + 2)  # 팔을 뻗은 만큼 더
            et = max(PAD_TOP, int(math.ceil(L - py_)) + 8)   # 팔을 머리 위로 치켜든 칼까지
            b = _I.new("RGBA", (raw.size[0] + ex * 2, raw.size[1] + et), (0, 0, 0, 0))
            b.paste(raw, (ex, et))
            weapon = ({(x + ex, y + et) for x, y in wpn}, px_ + ex, py_ + et)
            stage("프레임 만들기", "run", f"무기 찾음: {len(wpn)}칸, 손 축 ({px_:.1f},{py_:.1f}) → 휘두르기")
        frames = proc_frames(b, act, fw, weapon)
        probs = check_frames(frames, b)
        sheet = to_sheet(frames)
        out = SPRITES / f"{sid}_{act}.png"
        sheet.save(out)
        prev = ART / "raw" / f"{sid}_{act}.preview.png"
        preview(sheet, len(frames), prev)
        data[sid][act] = {"frames": len(frames), "fps": FPS[act], "w": b.size[0], "h": b.size[1], "source": "proc"}
        ledger.add(out, "self", license="코드로 만든 프레임(원본 그림에서 파생)", note=f"tools/anim.py proc — 원본 {sid}.png")
        output(prev)
        stage("프레임 만들기", "warn" if probs else "ok", "; ".join(probs) if probs else f"{len(frames)}프레임")
        print(f"{sid} {act}: {len(frames)}프레임 → {out.relative_to(ROOT)}" + (f"  ⚠ {'; '.join(probs)}" if probs else ""))
    save_anims(data)
    stage("게임에 넣기", "ok", "data/anims.lua")


# ---------------- AI 시트 ----------------
ACT_DESC = {
    "walk": "a {n}-frame walk cycle loop (contact, passing, contact with the other leg, passing), legs and arms clearly moving",
    "attack": "a {n}-frame overhead sword slash where the WHOLE ARM swings the weapon (not just the sword rotating): "
              "frame 1 wind-up, arm raised high above the head with the sword pulled back behind the head, body leaning back; "
              "frame 2 the slash, arm swung forward and down at full extension, body lunging forward, with a curved white "
              "motion smear arc behind the blade; frame 3 follow-through, arm low with the sword pointing down-forward; "
              "frame 4 recovery back toward the ready pose. The weapon is a STRAIGHT sword: blade drawn as a perfectly "
              "regular pixel staircase (never wobbly or curved), two-tone blade (white edge and light grey side), one-block "
              "dark outline, clear crossguard, grip and pommel",
    "idle": "a subtle {n}-frame idle breathing loop",
    "hit": "a {n}-frame hit reaction, recoiling backwards in pain",
}
SHEET_PROMPT = (
    "A wide horizontal sprite sheet strip of exactly {n} animation frames of the SAME character shown in the reference "
    "image ({subject}): {act}. The {n} frames are in ONE row, left to right, evenly spaced, separated by wide empty "
    "background gaps (at least 8 blocks), each frame the same scale with feet on the same baseline, facing right. "
    "Chunky pixel art that matches the reference exactly: same block size, same colors, same dark outline one block thick, "
    "same proportions; every art pixel is a uniform square block of about {block}px and the character is about {cells} "
    "blocks tall in every frame. No anti-aliasing, no gradients, no text, no numbers, no grid lines, no ground shadow, "
    "flat solid pure magenta (#FF00FF) background.")


def subject_of(sid):
    """장부에 남은 원래 프롬프트에서 캐릭터 설명만 꺼낸다"""
    try:
        for e in json.loads((ROOT / "assets_ledger.json").read_text(encoding="utf-8"))["entries"]:
            if e["path"].endswith(f"/{sid}.png") and e.get("prompt"):
                t = e["prompt"]
                if "sprite: " in t:
                    return t.split("sprite: ", 1)[1].split(". Chunky", 1)[0]
    except Exception:
        pass
    return sid.replace("_", " ")


def make_ref(sid):
    """게임 그림을 8배로 키워 자홍색 바탕에 놓은 참고 그림(생성기가 블록 크기·색을 보고 따라 그리게)"""
    from PIL import Image
    im = Image.open(SPRITES / f"{sid}.png").convert("RGBA")
    big = im.resize((im.size[0] * 8, im.size[1] * 8), Image.NEAREST)
    bg = Image.new("RGBA", (big.size[0] + 64, big.size[1] + 64), (255, 0, 255, 255))
    bg.alpha_composite(big, (32, 32))
    path = ART / "raw" / f"{sid}.ref_x8.png"
    bg.convert("RGB").save(path)
    return path


def split_runs(alpha_cols, n):
    """불투명 열 구간들을 가장 좁은 틈부터 합쳐서 n 개 프레임으로"""
    runs, start = [], None
    for x, on in enumerate(alpha_cols):
        if on and start is None:
            start = x
        if not on and start is not None:
            runs.append([start, x]); start = None
    if start is not None:
        runs.append([start, len(alpha_cols)])
    runs = [r for r in runs if r[1] - r[0] >= 3]  # 부스러기 제거
    while len(runs) > n:
        gaps = [runs[i + 1][0] - runs[i][1] for i in range(len(runs) - 1)]
        i = gaps.index(min(gaps))
        runs[i] = [runs[i][0], runs[i + 1][1]]
        del runs[i + 1]
    return runs


def process_sheet(raw, sid, n, work):
    """AI 시트 → n 프레임(1칸=1픽셀, 원래 그림과 같은 키, 발·몸 중심 정렬, 팔레트 고정). 돌려줌: frames, notes"""
    import art
    from PIL import Image
    from pixel_snapper import PixelSnapperConfig, process_file_cli
    base = Image.open(SPRITES / f"{sid}.png").convert("RGBA")
    bb = base.getbbox()
    h0 = bb[3] - bb[1]
    im = art.remove_bg(Image.open(raw))
    a = im.split()[3]
    cols = [any(a.getpixel((x, y)) > 0 for y in range(0, im.size[1], 2)) for x in range(im.size[0])]
    runs = split_runs(cols, n)
    notes = []
    if len(runs) < n:
        raise ValueError(f"프레임을 {n}개로 나누지 못했어요(붙어 있음: {len(runs)}개)")
    # 키가 가장 큰 프레임을 원래 그림 키(h0칸)에 맞추는 한 칸 크기 → 모든 프레임에 같은 값(픽셀 크기 통일)
    crops = []
    for x0, x1 in runs:
        c = im.crop((x0, 0, x1, im.size[1]))
        cb = c.getbbox()
        crops.append(c.crop(cb))
    # 한 칸 크기: 1순위 외곽선 두께(AI 가 그린 실제 격자), 원래 키와 너무 다르면 프레임 키 중간값 / 원래 키
    hs = sorted(c.size[1] for c in crops)
    by_h = hs[len(hs) // 2] / h0
    oc = art.outline_cell(im)
    cell = oc if oc and 0.75 <= (hs[-1] / oc) / h0 <= 1.33 else by_h
    notes.append("한 칸 크기: " + ("외곽선 두께로 잼" if cell == oc else "프레임 키로 잼"))
    frames = []
    for i, c in enumerate(crops, 1):
        pad = max(8, int(cell * 2))
        flat = Image.new("RGBA", (c.size[0] + pad * 2, c.size[1] + pad * 2), (255, 0, 255, 255))
        flat.alpha_composite(c, (pad, pad))
        pre, snap = work / f"f{i}.pre.png", work / f"f{i}.snap.png"
        flat.convert("RGB").save(pre)
        process_file_cli(str(pre), str(snap), PixelSnapperConfig(k_colors=16, pixel_size_override=float(cell)))
        s = art.remove_bg(Image.open(snap))
        sb = s.getbbox()
        frames.append(s.crop(sb) if sb else s)
    notes.append(f"한 칸 {cell:.1f}px, 프레임 키 {[f.size[1] for f in frames]}칸 (원래 {h0}칸)")
    # 정렬: 발은 같은 줄(바닥), 몸 중심(아래 35% 줄의 불투명 열 가운데)은 같은 열 → 제자리에서 안 떨림
    def body_cx(f):
        px, (w, h) = f.load(), f.size
        xs = [x for y in range(int(h * 0.65), h) for x in range(w) if px[x, y][3]]
        return (min(xs) + max(xs)) / 2 if xs else w / 2
    cxs = [body_cx(f) for f in frames]
    left = max(cx for cx in cxs)
    right = max(f.size[0] - cx for f, cx in zip(frames, cxs))
    W = int(2 * max(left, right)) + 4  # 몸 중심이 캔버스 가운데(게임은 가운데·바닥 기준으로 그림)
    W += W % 2
    H = max(f.size[1] for f in frames) + 2
    pal = art.load_palette()
    out = []
    for f, cx in zip(frames, cxs):
        cv = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        cv.alpha_composite(f, (int(round(W / 2 - cx)), H - f.size[1] - 1))
        out.append(art.to_palette(cv, pal) if pal else cv)
    return out, notes


def similarity(frames, base):
    """색 구성 비슷한 정도(0~1): 원래 그림과 같은 캐릭터인지 대략"""
    from collections import Counter
    def hist(im):
        c = Counter(p[:3] for p in im.get_flattened_data() if p[3])
        t = sum(c.values()) or 1
        return {k: v / t for k, v in c.items()}
    hb = hist(base)
    return min(sum(min(v, hb.get(k, 0)) for k, v in hist(f).items()) for f in frames)


def gif(frames, act, path, scale=4):
    from PIL import Image
    w, h = frames[0].size
    imgs = []
    for f in frames:
        bg = Image.new("RGBA", (w, h), (40, 42, 54, 255))
        bg.alpha_composite(f)
        imgs.append(bg.resize((w * scale, h * scale), Image.NEAREST).convert("P", palette=Image.ADAPTIVE))
    if act == "attack" and len(frames) >= 3:
        dur = [220] + [180] * (len(frames) - 2) + [240]   # 준비 길게, 충격 멈칫, 복귀
    else:
        dur = [int(1000 / max(1, FPS.get(act) or 8))] * len(frames)
    imgs[0].save(path, save_all=True, append_images=imgs[1:], duration=dur, loop=0, disposal=2)


def cmd_gen(sid, act, n, count, backend):
    import art
    from PIL import Image
    if not (SPRITES / f"{sid}.png").exists():
        raise SystemExit(f"그림이 없어요: game/assets/sprites/{sid}.png")
    base = Image.open(SPRITES / f"{sid}.png").convert("RGBA")
    h0 = base.getbbox()[3] - base.getbbox()[1]
    ref = make_ref(sid)
    subject = subject_of(sid)
    prompt = SHEET_PROMPT.format(n=n, subject=subject, act=ACT_DESC[act].format(n=n), cells=h0,
                                 block=max(6, round(1000 / (n * (h0 + 10)))))
    d = CAND / f"{sid}_{act}"
    if d.exists():
        shutil.rmtree(d)
    d.mkdir(parents=True)
    info = {"id": sid, "action": act, "frames": n, "prompt": prompt, "candidates": []}
    for k in range(1, count + 1):
        stage("생성", "run", f"후보 {k}/{count}")
        raw = d / f"c{k}.raw.png"
        try:
            tool = art.generate(prompt, raw, str(ref), backend)
        except art.QuotaError as e:
            print(f"후보 {k} 실패: {e}")
            break
        stage("프레임 나누기", "run", f"후보 {k}")
        work = d / f"work{k}"
        work.mkdir()
        try:
            frames, notes = process_sheet(raw, sid, n, work)
        except Exception as e:
            stage("프레임 나누기", "warn", f"후보 {k}: {e}")
            print(f"후보 {k}: {e}")
            continue
        sheet = to_sheet(frames)
        sheet.save(d / f"c{k}.png")
        preview(sheet, n, d / f"c{k}.preview.png", scale=4)
        gif(frames, act, d / f"c{k}.gif", scale=4)
        sim = similarity(frames, base)
        hs = [f.getbbox()[3] - f.getbbox()[1] for f in frames]
        probs = []
        if sim < 0.45:
            probs.append(f"색 구성이 원래 그림과 많이 다름({sim:.2f})")
        if max(hs) - min(hs) > max(3, h0 * 0.2) and act != "attack":
            probs.append(f"프레임마다 키가 들쭉날쭉 {hs}")
        info["candidates"].append({"k": k, "tool": tool, "sim": round(sim, 2), "notes": notes, "problems": probs,
                                   "w": sheet.size[0] // n, "h": sheet.size[1]})
        stage("프레임 나누기", "warn" if probs else "ok", f"후보 {k}: 비슷함 {sim:.2f}" + (" ⚠ " + "; ".join(probs) if probs else ""))
        output(d / f"c{k}.gif")
        print(f"후보 {k}: {'; '.join(notes)} / 색 비슷함 {sim:.2f}" + (f" ⚠ {'; '.join(probs)}" if probs else ""))
    (d / "info.json").write_text(json.dumps(info, ensure_ascii=False, indent=1), encoding="utf-8")
    ok = len(info["candidates"])
    stage("게임에 넣기", "skip" if ok else "fail", f"후보 {ok}장 — 골라야 들어가요" if ok else "쓸 만한 후보 없음")
    print(f"후보 {ok}장: {d.relative_to(ROOT)} — 'python tools/anim.py pick {sid} {act} <번호>'")


# ---------------- 받은 동작 시트 가져오기(여러 줄 × 여러 프레임) ----------------
def _is_bg(p, tol):
    return p[0] > 255 - tol and p[1] > 255 - tol and p[2] > 255 - tol


def _runs(flags, min_len=2):
    out, st = [], None
    for i, f in enumerate(list(flags) + [False]):
        if f and st is None:
            st = i
        if not f and st is not None:
            if i - st >= min_len:
                out.append([st, i])
            st = None
    return out


def _merge_to(runs, n):
    runs = [list(r) for r in runs]
    while len(runs) > n:
        gaps = [runs[i + 1][0] - runs[i][1] for i in range(len(runs) - 1)]
        i = gaps.index(min(gaps))
        runs[i] = [runs[i][0], runs[i + 1][1]]
        del runs[i + 1]
    return runs


def _soft_palette(im, pal, thr=40, merge=24):
    """팔레트에 가까운 색(몸·옷)은 팔레트 색으로, 먼 색(보라·하늘·주황 효과)은 원래 색 그대로.
    압축 잡음으로 갈라진 비슷한 바깥 색들은 하나로 합친다."""
    if not pal:
        return im
    im = im.convert("RGBA")
    px = im.load()
    def d2(a, b):
        return (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2
    extra, cache = [], {}
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            r, g, b, a = px[x, y]
            if a < 128:
                px[x, y] = (0, 0, 0, 0)
                continue
            c = (r, g, b)
            if c not in cache:
                near = min(pal, key=lambda q: d2(q, c))
                if d2(near, c) <= thr * thr:
                    cache[c] = near
                else:
                    hit = next((e for e in extra if d2(e, c) <= merge * merge), None)
                    if hit is None:
                        extra.append(c)
                        hit = c
                    cache[c] = hit
            px[x, y] = cache[c] + (255,)
    return im


def _grid_1d(profile, cmin, cmax):
    """경계 세기(이웃 픽셀 차이) 줄에서 픽셀 한 칸 크기·시작 위치 찾기 — 경계가 가장 잘 맞는 (칸, 위상)."""
    import numpy as np
    prof = np.asarray(profile, dtype=np.float64)
    n = len(prof)
    best = (-1, cmin, 0.0)
    for c in np.arange(cmin, cmax, 0.01):
        for ph in np.arange(0, c, 0.25):
            idx = np.round(np.arange(ph, n - 1, c)).astype(int)
            idx = idx[(idx > 0) & (idx < n)]
            if len(idx) < 4:
                continue
            mid = np.round(np.arange(ph + c / 2, n - 1, c)).astype(int)
            mid = mid[(mid > 0) & (mid < n)]
            # 경계에서 세고 칸 한가운데에서 약해야 진짜 격자(경계만 보면 칸을 작게 잡을수록 점수가 올라 틀림)
            sc = prof[idx].mean() - (prof[mid].mean() if len(mid) else 0)
            if sc > best[0]:
                best = (sc, c, ph)
    return best[1], best[2]


def _fixed_downscale(sheet, cell):
    """시트 전체를 '한 배율'로 줄인다(프레임마다 격자를 다시 찾지 않음 → 모든 프레임 크기가 같음).
    반환: 줄인 그림, (칸 x, 칸 y, 시작 x, 시작 y)"""
    import numpy as np
    from PIL import Image
    a = np.asarray(sheet.convert("RGB"), dtype=np.int32)
    g = a.sum(axis=2)
    px = np.abs(np.diff(g, axis=1)).sum(axis=0)   # 세로 경계: 열 사이 차이
    py = np.abs(np.diff(g, axis=0)).sum(axis=1)
    def _whole(prof, length):
        # 그림 전체를 고르게 키운 경우: 격자는 그림 끝에서 시작하고 칸 수가 정수 → 칸 수 N 을 바꿔 가며 경계 대비가 가장 큰 것
        prof = np.asarray(prof, dtype=np.float64)
        best = (-1e18, cell)
        for N in range(int(length / (cell * 1.2)), int(length / (cell * 0.8)) + 1):
            c = length / N
            idx = np.round(np.arange(1, N) * c).astype(int)
            mid = np.clip(np.round((np.arange(N) + 0.5) * c).astype(int), 0, length - 1)
            sc = prof[np.clip(idx, 0, length - 1)].mean() - prof[mid].mean()
            if sc > best[0]:
                best = (sc, c)
        return best[1]
    prx, pry = np.concatenate([[0], px]), np.concatenate([[0], py])
    cx, cy = _whole(prx, g.shape[1]), _whole(pry, g.shape[0])
    phx = phy = 0.0
    h, w = g.shape
    xs = np.arange(phx + cx / 2, w, cx)
    ys = np.arange(phy + cy / 2, h, cy)
    xi = np.clip(np.round(xs).astype(int), 0, w - 1)
    yi = np.clip(np.round(ys).astype(int), 0, h - 1)
    small = a[np.ix_(yi, xi)].astype(np.uint8)       # 칸 가운데 색
    return Image.fromarray(small, "RGB"), (cx, cy, phx, phy)


def cut_grid(im, frames, tol=40):
    """효과(화살·광선)가 캐릭터와 떨어져 날아가는 시트: 캐릭터(키 큰 덩어리) 시작 위치로 칸을 정하고,
    칸 하나(다음 캐릭터 직전까지)를 통째로 한 프레임으로 — 떨어진 효과도 같이 들어간다."""
    rows = cut_sheet(im, frames, tol)
    good = [r for r in rows if len(r) == frames]
    if not good:
        raise SystemExit(f"캐릭터가 {frames}개씩 보이는 줄이 없어요")
    starts = [sorted(r[k][0] for r in good)[len(good) // 2] for k in range(frames)]
    pitch = (starts[-1] - starts[0]) / max(1, frames - 1)
    cuts = [int(st - pitch * 0.08) for st in starts] + [min(im.size[0], int(starts[-1] + pitch * 0.92))]
    return [[(cuts[k], r[0][1], cuts[k + 1], r[0][3]) for k in range(frames)] for r in rows]


def cut_sheet(im, frames, tol=40):
    """흰(밝은) 바탕 시트 → 줄마다 프레임 상자 목록. 왼쪽 글씨(키 작은 덩어리)는 버린다."""
    w, h = im.size
    px = im.load()
    rowflag = [any(not _is_bg(px[x, y], tol) for x in range(w)) for y in range(h)]
    rows = _runs(rowflag, 8)
    out = []
    for y0, y1 in rows:
        colflag = [any(not _is_bg(px[x, y], tol) for y in range(y0, y1)) for x in range(w)]
        runs = _runs(colflag, 2)
        # 덩어리마다 실제 키 → 줄 최대 키의 55% 미만(글씨·부스러기)은 버림
        def hgt(r):
            ys = [y for y in range(y0, y1) if any(not _is_bg(px[x, y], tol) for x in range(r[0], r[1]))]
            return (max(ys) - min(ys) + 1) if ys else 0
        hs = [hgt(r) for r in runs]
        big = max(hs) if hs else 0
        runs = [r for r, hh in zip(runs, hs) if hh >= big * 0.55]
        # 프레임 사이 빈 틈이 작으면 한 프레임의 조각들 → 가까운 것부터 합쳐 frames 개로
        runs = _merge_to(runs, frames) if frames else runs
        out.append([(r[0], y0, r[1], y1) for r in runs])
    # 효과(광선 등)가 옆 프레임까지 이어져 덩어리가 모자란 줄: 시트는 같은 간격 칸 → 맞는 줄들의 칸 시작 위치로 자른다
    if frames:
        good = [r for r in out if len(r) == frames]
        if good and len(good) < len(out):
            starts = [sorted(r[k][0] for r in good)[len(good) // 2] for k in range(frames)]
            ends = sorted(r[-1][2] for r in good)[len(good) // 2]
            for i, r in enumerate(out):
                if len(r) != frames:
                    y0, y1 = r[0][1], r[0][3]
                    right = max(b[2] for b in r)
                    cuts = [st - 8 for st in starts] + [max(right, ends) + 1]
                    out[i] = [(cuts[k], y0, cuts[k + 1], y1) for k in range(frames)]
    return out


def _flat_magenta(crop, tol, hole=0):
    """바깥에서 이어진 흰 바탕만 자홍으로(안쪽 흰 하이라이트는 그대로).
    hole > 0: 활·팔에 둘러싸인 안쪽 빈 곳도 바탕 — 흰 덩어리가 hole 픽셀보다 크면 자홍으로(눈·화살촉처럼 작은 흰색은 그대로)."""
    from collections import deque
    im = crop.convert("RGB").copy()
    px = im.load()
    w, h = im.size
    q = deque((x, y) for x in range(w) for y in (0, h - 1)) + deque((x, y) for y in range(h) for x in (0, w - 1)) if False else None
    q = deque([(x, 0) for x in range(w)] + [(x, h - 1) for x in range(w)] + [(0, y) for y in range(h)] + [(w - 1, y) for y in range(h)])
    seen = set()
    while q:
        x, y = q.popleft()
        if (x, y) in seen or not (0 <= x < w and 0 <= y < h):
            continue
        seen.add((x, y))
        if not _is_bg(px[x, y], tol):
            continue
        px[x, y] = (255, 0, 255)
        q.extend(((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)))
    if hole > 0:
        # 안쪽 빈 곳은 '순수한 흰색'(바탕 그대로)만 — 얼굴·하이라이트처럼 흰색에 가까운 색(예: 241,234,234)은 건드리지 않음
        def _pure(p):
            return p[0] >= 248 and p[1] >= 248 and p[2] >= 248
        done = set()
        for sy in range(h):
            for sx in range(w):
                if (sx, sy) in done or not _pure(px[sx, sy]):
                    continue
                comp, st = [], [(sx, sy)]
                done.add((sx, sy))
                while st:
                    x, y = st.pop()
                    comp.append((x, y))
                    for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                        if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in done and _pure(px[nx, ny]):
                            done.add((nx, ny))
                            st.append((nx, ny))
                if len(comp) > hole:
                    for x, y in comp:
                        px[x, y] = (255, 0, 255)
    return im


def _match_x(base, frame, top=0.45, thr=70.0, dy=4):
    """frame 을 base 위에 놓을 가로 위치(base 왼쪽 기준, 칸) — base 윗부분(투구·어깨)과 색이 가장 많이 겹치는 곳.
    세로는 발 바닥을 맞춘 높이 ±dy 칸 안에서만 찾는다(방패를 머리 위로 든 프레임에서 엉뚱한 곳에 붙는 것 방지)."""
    import numpy as np
    b = np.asarray(base.convert("RGBA"), dtype=np.float32)
    f = np.asarray(frame.convert("RGBA"), dtype=np.float32)
    bh, bw = b.shape[:2]
    fh, fw = f.shape[:2]
    b = b[: max(1, int(bh * top))]
    bh = b.shape[0]
    best, bo = None, 0
    oy0 = base.size[1] - fh   # 발 바닥을 맞추면 frame 위쪽이 base 좌표에서 놓이는 y
    for oy in range(oy0 - dy, oy0 + dy + 1):
        for ox in range(-fw + 1, bw):
            # base 좌표 (x,y) ↔ frame 좌표 (x-ox, y-oy)
            x0, x1 = max(0, ox), min(bw, ox + fw)
            y0, y1 = max(0, oy), min(bh, oy + fh)
            if x1 <= x0 or y1 <= y0:
                continue
            bb_ = b[y0:y1, x0:x1]
            ff = f[y0 - oy:y1 - oy, x0 - ox:x1 - ox]
            both = (bb_[..., 3] > 0) & (ff[..., 3] > 0)
            if not both.any():
                continue
            d = np.sqrt(((bb_[..., :3] - ff[..., :3]) ** 2).sum(-1))
            sc = (both & (d < thr)).sum() - 0.5 * (both & (d >= thr)).sum()
            if best is None or sc > best:
                best, bo = sc, ox
    return bo


def cmd_import(sid, path, names, frames, keep_ends=True, tol=40, fps=10, denoise=True, colors=10, fill_holes=False, grid=False, fixed=False):
    """사람이 준 시트(줄마다 한 동작, 왼쪽 글씨 허용)를 게임 동작 시트로.
    한 칸 크기 = 첫 줄 첫 프레임 키 ÷ 게임 그림 키 (첫 프레임이 지금 게임 그림이라는 가정 — 시트가 그렇게 생김).
    keep_ends: 줄의 처음·끝 프레임은 게임 그림 원본으로 바꿔 넣는다(서 있는 자세 = 지금 그림)."""
    import art
    from PIL import Image
    from pixel_snapper import PixelSnapperConfig, process_file_cli
    src = Path(path)
    raw_im = Image.open(src)
    if raw_im.mode in ("RGBA", "LA", "P"):   # 투명 바탕 시트 → 흰 바탕으로(그냥 RGB 로 바꾸면 투명이 검정이 됨)
        rgba = raw_im.convert("RGBA")
        sheet = Image.new("RGB", rgba.size, (255, 255, 255))
        sheet.paste(rgba, (0, 0), rgba)
    else:
        sheet = raw_im.convert("RGB")
    base = Image.open(SPRITES / f"{sid}.png").convert("RGBA")
    bb = base.getbbox()
    h0 = bb[3] - bb[1]
    boxes = cut_grid(sheet, frames, tol) if grid else cut_sheet(sheet, frames, tol)
    if len(boxes) < len(names):
        raise SystemExit(f"줄을 {len(names)}개 찾지 못했어요({len(boxes)}개)")
    stage("프레임 나누기", "ok", f"{len(boxes)}줄 × {[len(b) for b in boxes]}프레임")
    # 한 칸 크기: 첫 프레임의 실제 키
    x0, y0, x1, y1 = boxes[0][0]
    m = _flat_magenta(sheet.crop((x0, y0, x1, y1)), tol)
    fb = art.remove_bg(m).getbbox()
    cell = (fb[3] - fb[1]) / h0
    stage("픽셀 변환", "run", f"한 칸 {cell:.2f}px (첫 프레임 키 {fb[3] - fb[1]}px ÷ 게임 그림 {h0}칸)")
    hole = int(cell * cell * 4) if fill_holes else 0   # 안쪽 빈 곳: 4칸보다 큰 흰 덩어리는 바탕
    if fixed:
        # 기계적으로 키운 픽셀 그림(칸마다 같은 자리): 시트 전체를 고정 격자 하나로 줄인다 — 모든 프레임 배율이 정확히 같음
        small, (gcx, gcy, gphx, gphy) = _fixed_downscale(sheet, cell)
        print(f"  고정 격자: 한 칸 {gcx:.2f}x{gcy:.2f}px, 시작 ({gphx:.2f}, {gphy:.2f})")
        cell = (gcx + gcy) / 2
    pal = art.load_palette()
    raw_dir = ART / "raw"
    work = OUT / "import_work" / sid
    work.mkdir(parents=True, exist_ok=True)
    data = load_anims()
    data.setdefault(sid, {})
    for name, row in zip(names, boxes):
        # 프레임마다 (그림, 원본에서의 왼쪽 x, 원본에서의 바닥 y) — 원본 칸 안의 위치를 그대로 옮기려고
        frames_im = []
        for i, (a, b, c, d) in enumerate(row, 1):
            crop = sheet.crop((a, b, c, d))
            if keep_ends and i in (1, len(row)):
                fb2 = art.remove_bg(_flat_magenta(crop, tol, hole)).getbbox()
                frames_im.append((base.crop(bb), a + fb2[0], b + fb2[3]))
                continue
            if fixed:
                import math as _m
                sx0 = max(0, int(_m.floor((a - gphx) / gcx)))
                sx1 = min(small.size[0], int(_m.ceil((c - gphx) / gcx)))
                sy0 = max(0, int(_m.floor((b - gphy) / gcy)))
                sy1 = min(small.size[1], int(_m.ceil((d - gphy) / gcy)))
                sn = art.remove_bg(_flat_magenta(small.crop((sx0, sy0, sx1, sy1)), tol, 4 if hole else 0))
                sb = sn.getbbox() or (0, 0) + sn.size
                frames_im.append((sn.crop(sb), gphx + (sx0 + sb[0]) * gcx, gphy + (sy0 + sb[3]) * gcy))
                continue
            if denoise:
                from PIL import ImageFilter
                crop = crop.filter(ImageFilter.MedianFilter(3))   # JPG 얼룩·점 노이즈 제거
            m = _flat_magenta(crop, tol, hole)
            ob = art.remove_bg(m).getbbox()   # 원본에서의 내용 상자
            pad = max(8, int(cell * 3))
            flat = Image.new("RGB", (m.size[0] + pad * 2, m.size[1] + pad * 2), (255, 0, 255))
            flat.paste(m, (pad, pad))
            pre = work / f"{name}{i}.pre.png"
            flat.save(pre)
            # 스내퍼는 '한 칸 크기' 지시를 참고만 하고 프레임마다 격자를 다시 찾는다 → 프레임마다 배율이 달라 캐릭터가 커졌다 작아짐.
            # 지시값을 조금씩 바꿔 돌려 보고, 실제 배율(원본 내용 px ÷ 결과 칸)이 cell 에 가장 가까운 결과를 쓴다.
            best = None
            for f_ in (1.0, 0.95, 1.05, 0.9, 1.1, 0.85, 1.15, 0.8, 1.2):
                snap = work / f"{name}{i}.snap.png"
                process_file_cli(str(pre), str(snap), PixelSnapperConfig(k_colors=colors, pixel_size_override=float(cell * f_)))
                sn = art.remove_bg(Image.open(snap))
                sb = sn.getbbox() or (0, 0) + sn.size
                ex = (ob[2] - ob[0]) / max(1, sb[2] - sb[0])
                ey = (ob[3] - ob[1]) / max(1, sb[3] - sb[1])
                err = abs(ex / cell - 1) + abs(ey / cell - 1)
                if best is None or err < best[0]:
                    best = (err, sn.crop(sb), f_, ex, ey)
                if err < 0.04:
                    break
            if best[0] > 0.08:
                print(f"  주의: {name}{i} 배율 차이 {best[0]:.2f} (실제 {best[3]:.2f}x{best[4]:.2f}, 목표 {cell:.2f})")
            frames_im.append((best[1], a + ob[0], b + ob[3]))
        if grid:
            # 칸 단위 시트(기계처럼 칸마다 캐릭터가 같은 자리): 칸 안 위치를 그대로 쓰고, 첫 프레임으로 한 번만 맞춘다
            # (발 바닥 = 첫 프레임 바닥, 몸 가운데 = 게임 그림과 겹치는 가로 자리). 효과가 발 아래로 가도 캐릭터는 안 뜬다.
            pos = []
            for (f, fl, fbm), (a, b, c, d) in zip(frames_im, row):
                pos.append(((fl - a) / cell, (fbm - b) / cell - f.size[1]))   # 칸 안 왼쪽·위(칸)
            bimg = base.crop(bb)
            ox0 = _match_x(bimg, frames_im[0][0])
            half_base = base.size[0] / 2 - bb[0]
            cx = pos[0][0] - ox0 + half_base
            foot = pos[0][1] + frames_im[0][0].size[1]
            rel = [int(round(x - cx)) for x, _ in pos]
            top = [int(round(y - foot)) for _, y in pos]
            half = max(max(-r, r + f.size[0]) for r, (f, _, _) in zip(rel, frames_im))
            W = 2 * half + 4
            W += W % 2
            mb = base.size[1] - bb[3]
            H = max(-t for t in top) + mb + 1
            out = []
            for (f, _, _), r, t in zip(frames_im, rel, top):
                cv = Image.new("RGBA", (W, H), (0, 0, 0, 0))
                cv.paste(f, (W // 2 + r, H - mb + t), f)   # 발 아래로 넘친 효과는 잘림
                out.append((_soft_palette(cv, pal) if fixed else art.to_palette(cv, pal)) if pal else cv)
            print(f"  {name}: 칸 안 위치 그대로(칸) x {rel} / 위 {top}")
        # 정렬: 원본 시트는 같은 간격 칸에 그려져 있다 → 칸 기준 위치를 그대로(제자리 동작은 제자리, 돌진은 앞으로)
        # 칸 간격은 처음·끝 프레임(같은 서 있는 그림)으로 잰다
        else:
            n = len(row)
            c_first = (row[0][0] + row[0][2]) / 2
            c_last = (row[-1][0] + row[-1][2]) / 2
            pitch = (c_last - c_first) / max(1, n - 1)
            ref_bottom = frames_im[0][2]
            gx = [(fl - (c_first + k * pitch)) / cell for k, (_, fl, _) in enumerate(frames_im)]
            gy = [int(round((fbm - ref_bottom) / cell)) for (_, _, fbm) in frames_im]
            if keep_ends:
                gx[0] = gx[-1] = gx[0]
            # 가로 위치: 원본 칸 위치는 그린 사람이 프레임마다 캐릭터를 조금씩 다른 자리에 그려서 믿을 수 없다(와리가리).
            # 대신 프레임마다 '서 있는 그림의 윗부분(투구·몸통)'이 가장 잘 겹치는 자리를 찾아 몸을 제자리에 둔다.
            bimg = base.crop(bb)
            if keep_ends:
                for k in range(1, n - 1):
                    gx[k] = gx[0] + _match_x(bimg, frames_im[k][0])
                A = gx[0]
            else:
                # 처음·끝도 변환한 프레임(시트 첫 프레임이 서 있는 자세가 아님): 모든 프레임을 게임 그림에 맞춘다
                gx = [_match_x(bimg, f) for (f, _, _) in frames_im]
                A = 0
            half_base = base.size[0] / 2 - bb[0]           # 서 있는 그림: 가운데에서 몸 왼쪽까지
            rel = [int(round(g - A - half_base)) for g in gx]  # 가운데 기준 왼쪽 끝
            half = max(max(-r, r + f.size[0]) for r, (f, _, _) in zip(rel, frames_im))
            W = 2 * half + 4
            W += W % 2
            mb = base.size[1] - bb[3]                        # 발 아래 여백(게임은 캔버스 바닥 기준으로 그림)
            H = max(f.size[1] - y for (f, _, _), y in zip(frames_im, gy)) + mb + 1
            out = []
            for (f, _, _), r, y in zip(frames_im, rel, gy):
                cv = Image.new("RGBA", (W, H), (0, 0, 0, 0))
                cv.alpha_composite(f, (W // 2 + r, H - mb - f.size[1] + y)) if H - mb - f.size[1] + y + f.size[1] <= H else \
                    cv.paste(f, (W // 2 + r, H - mb - f.size[1] + y), f)
                out.append(art.to_palette(cv, pal) if pal else cv)
            print(f"  {name}: 원본 칸 기준 위치(칸) x {[round(g - A, 1) for g in gx]} / y {gy}")
        sh = to_sheet(out)
        dst = SPRITES / f"{sid}_{name}.png"
        sh.save(dst)
        preview(sh, len(out), raw_dir / f"{sid}_{name}.preview.png", scale=4)
        gif(out, "attack" if name == "attack" else name, OUT / "import_work" / sid / f"{name}.gif", scale=4)
        data[sid][name] = {"frames": len(out), "fps": FPS.get(name) or fps, "w": W, "h": H, "source": "import"}
        ledger.add(dst, "user", license="사용자가 준 동작 시트에서 변환(Pixel Snapper)",
                   note=f"원본 {src.as_posix()} 의 '{name}' 줄 — 생성 도구·출처는 사용자 확인 필요(스팀 AI 고지)")
        output(raw_dir / f"{sid}_{name}.preview.png")
        print(f"{sid} {name}: {len(out)}프레임 {W}x{H} → {dst.relative_to(ROOT)}")
    save_anims(data)
    stage("게임에 넣기", "ok", "data/anims.lua")


def cmd_resplit(sid, act):
    """이미 받은 AI 원본으로 나누기·정렬만 다시(사용량 0) — 처리 코드를 고친 뒤 쓴다"""
    from PIL import Image
    d = CAND / f"{sid}_{act}"
    info = json.loads((d / "info.json").read_text(encoding="utf-8"))
    base = Image.open(SPRITES / f"{sid}.png").convert("RGBA")
    raws = sorted(d.glob("c*.raw.png"))
    tools_by_k = {c["k"]: c.get("tool", "") for c in info["candidates"]}
    info["candidates"] = []
    for raw in raws:
        k = int(raw.name[1:].split(".")[0])
        work = d / f"work{k}"
        work.mkdir(exist_ok=True)
        try:
            frames, notes = process_sheet(raw, sid, info["frames"], work)
        except Exception as e:
            print(f"후보 {k}: {e}")
            continue
        sheet = to_sheet(frames)
        sheet.save(d / f"c{k}.png")
        preview(sheet, info["frames"], d / f"c{k}.preview.png", scale=4)
        gif(frames, act, d / f"c{k}.gif", scale=4)
        sim = similarity(frames, base)
        info["candidates"].append({"k": k, "tool": tools_by_k.get(k) or "codex", "sim": round(sim, 2), "notes": notes, "problems": [],
                                   "w": sheet.size[0] // info["frames"], "h": sheet.size[1]})
        print(f"후보 {k}: {'; '.join(notes)} / 색 비슷함 {sim:.2f}")
    (d / "info.json").write_text(json.dumps(info, ensure_ascii=False, indent=1), encoding="utf-8")


def cmd_pick(sid, act, k):
    d = CAND / f"{sid}_{act}"
    info = json.loads((d / "info.json").read_text(encoding="utf-8"))
    c = next((c for c in info["candidates"] if c["k"] == k), None)
    if not c:
        raise SystemExit(f"후보 {k}번이 없어요")
    out = SPRITES / f"{sid}_{act}.png"
    shutil.copyfile(d / f"c{k}.png", out)
    shutil.copyfile(d / f"c{k}.preview.png", ART / "raw" / f"{sid}_{act}.preview.png")
    shutil.copyfile(d / f"c{k}.raw.png", ART / "raw" / f"{sid}_{act}.raw.png")
    data = load_anims()
    data.setdefault(sid, {})[act] = {"frames": info["frames"], "fps": FPS[act], "w": c["w"], "h": c["h"], "source": "ai"}
    save_anims(data)
    ledger.add(out, "ai:" + c["tool"], license="AI 생성 시트 후 픽셀 변환(Pixel Snapper)", prompt=info["prompt"],
               note=f"tools/anim.py gen — 후보 {k}번")
    shutil.rmtree(d, ignore_errors=True)
    stage("게임에 넣기", "ok", out.relative_to(ROOT).as_posix())
    print(f"후보 {k}번을 넣었어요: {out.relative_to(ROOT)}")


def cmd_remove(sid, act=None):
    data = load_anims()
    acts = [act] if act else list(data.get(sid, {}))
    for a in acts:
        (SPRITES / f"{sid}_{a}.png").unlink(missing_ok=True)
        (ART / "raw" / f"{sid}_{a}.preview.png").unlink(missing_ok=True)
        data.get(sid, {}).pop(a, None)
    if sid in data and not data[sid]:
        data.pop(sid)
    save_anims(data)
    print(f"{sid} {'/'.join(acts)} 프레임을 뺐어요(한 장 그림 + 코드 동작으로 돌아감)")


def main():
    ap = argparse.ArgumentParser(description="프레임 애니메이션 시트")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("proc"); p.add_argument("id"); p.add_argument("--actions", default="idle,walk,attack,hit")
    p = sub.add_parser("remove"); p.add_argument("id"); p.add_argument("action", nargs="?")
    sub.add_parser("list")
    p = sub.add_parser("gen"); p.add_argument("id"); p.add_argument("action", choices=ACTIONS)
    p.add_argument("--frames", type=int, default=4); p.add_argument("--count", type=int, default=3)
    p.add_argument("--backend", choices=["auto", "agy", "codex"], default="auto")
    p = sub.add_parser("pick"); p.add_argument("id"); p.add_argument("action", choices=ACTIONS); p.add_argument("k", type=int)
    p = sub.add_parser("discard"); p.add_argument("id"); p.add_argument("action", choices=ACTIONS)
    p = sub.add_parser("import", help="사람이 준 시트(줄마다 한 동작) 가져오기")
    p.add_argument("id"); p.add_argument("file")
    p.add_argument("--rows", required=True, help="줄 순서대로 동작 이름, 쉼표로 (예: attack,slam,dash,guard)")
    p.add_argument("--frames", type=int, default=0, help="줄마다 프레임 수(0=자동)")
    p.add_argument("--convert-ends", action="store_true", help="처음·끝 프레임도 변환(기본: 게임 그림 원본으로)")
    p.add_argument("--fixed", action="store_true", help="기계적으로 키운 픽셀 그림: 시트 전체를 고정 격자 하나로 줄이기(프레임 배율 정확히 같음)")
    p.add_argument("--grid", action="store_true", help="효과가 떨어져 날아가는 시트: 캐릭터 위치로 칸을 나눠 칸 통째로 자르기")
    p.add_argument("--fill-holes", action="store_true", help="활·팔에 둘러싸인 안쪽 흰 빈 곳도 바탕으로(4칸보다 큰 흰 덩어리)")
    p.add_argument("--no-denoise", action="store_true", help="얼룩 제거 끄기(고화질 원본일 때)")
    p.add_argument("--colors", type=int, default=10, help="프레임마다 색 수(픽셀 스내퍼)")
    p = sub.add_parser("resplit"); p.add_argument("id"); p.add_argument("action", choices=ACTIONS)
    a = ap.parse_args()
    record_activity("art", "anim.py " + a.cmd + (" " + a.id if getattr(a, "id", None) else ""))
    if a.cmd == "proc":
        acts = [x.strip() for x in a.actions.split(",") if x.strip()]
        bad = [x for x in acts if x not in ACTIONS]
        if bad:
            raise SystemExit(f"모르는 동작: {bad} (가능: {', '.join(ACTIONS)})")
        cmd_proc(a.id, acts)
    elif a.cmd == "gen":
        cmd_gen(a.id, a.action, max(2, min(8, a.frames)), max(1, min(4, a.count)), a.backend)
    elif a.cmd == "pick":
        cmd_pick(a.id, a.action, a.k)
    elif a.cmd == "discard":
        shutil.rmtree(CAND / f"{a.id}_{a.action}", ignore_errors=True)
        print(f"{a.id} {a.action} 후보를 지웠어요")
    elif a.cmd == "import":
        names = [x.strip() for x in a.rows.split(",") if x.strip()]
        bad = [x for x in names if not re.match(r"^[a-z][a-z0-9_]*$", x)]
        if bad:
            raise SystemExit(f"동작 이름은 영어 소문자: {bad}")
        cmd_import(a.id, a.file, names, a.frames, keep_ends=not a.convert_ends, denoise=not a.no_denoise, colors=a.colors, fill_holes=a.fill_holes, grid=a.grid, fixed=a.fixed)
    elif a.cmd == "resplit":
        cmd_resplit(a.id, a.action)
    elif a.cmd == "remove":
        cmd_remove(a.id, a.action)
    else:
        for sid, acts in sorted(load_anims().items()):
            print(sid, ", ".join(f"{k}({v['frames']}, {v.get('source', '')})" for k, v in acts.items()))


if __name__ == "__main__":
    main()
