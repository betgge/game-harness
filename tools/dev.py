"""개발 명령 모음. 사용법: python tools/dev.py <명령>

  test [--filter 글자]        자동 테스트
  sim [-n 1000] [--seed 1]   밸런스 시뮬레이터 → out/sim.json
  shot [장면|all] [--update]  스크린샷 → out/shots/*.png, 기준 화면과 픽셀 비교
  check [--quick]            완료 전 전체 점검 (test + sim + shot)
  run                        게임 직접 실행
  logs                       최근 튕김 로그 보기
  build                      윈도우 실행 파일 만들기 → dist/
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import GAME, GOLDEN, OUT, ROOT, find_love, record_activity  # noqa: E402

SCENES = ["start", "slot", "fight", "sandbox", "motion"]  # sandbox = 테스트 맵, motion = 모션 보기
# 시뮬레이터 경고 기준: 이 범위를 벗어나면 check 에서 경고(실패 아님)
WIN_RATE_RANGE = (0.15, 0.85)


def love_run(*args, timeout=300):
    exe = find_love()
    p = subprocess.run([str(exe), str(GAME), *args], capture_output=True, text=True,
                       encoding="utf-8", errors="replace", timeout=timeout)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def cmd_test(a):
    extra = ["--filter", a.filter] if getattr(a, "filter", None) else []
    code, out = love_run("--test", *extra)
    print(out.strip())
    return code


# 무한 모드 목표: '제자리 + 카드 무작위' 봇 기준 동메달(10라운드) 도달률. 사람은 이보다 멀리 간다.
ENDLESS_BRONZE_RANGE = (0.50, 0.80)


def cmd_sim_endless(a):
    OUT.mkdir(exist_ok=True)
    out_json = OUT / "sim_endless.json"
    code, out = love_run("--sim", str(a.n), "--seed", str(a.seed), "--endless", "--out", str(out_json), timeout=600)
    print(out.strip())
    if code == 0 and out_json.exists():
        res = json.loads(out_json.read_text(encoding="utf-8"))
        lo, hi = ENDLESS_BRONZE_RANGE
        b = res["reach"].get("bronze", 0)
        if not (lo <= b <= hi):
            print(f"경고: 무한 모드 동메달 도달률 {b*100:.1f}% 가 목표 {lo*100:.0f}~{hi*100:.0f}% 밖이에요.")
        if res.get("timeouts"):
            print(f"경고: 최대 라운드 안전장치에 걸린 판 {res['timeouts']}개 — 성장이 폭주하고 있어요.")
            return 1
    return code


def cmd_sim(a):
    if getattr(a, "endless", False):
        return cmd_sim_endless(a)
    OUT.mkdir(exist_ok=True)
    out_json = OUT / "sim.json"
    code, out = love_run("--sim", str(a.n), "--seed", str(a.seed), "--out", str(out_json))
    print(out.strip())
    if code == 0 and out_json.exists():
        res = json.loads(out_json.read_text(encoding="utf-8"))
        lo, hi = WIN_RATE_RANGE
        if not (lo <= res["win_rate"] <= hi):
            print(f"경고: 승률 {res['win_rate']*100:.1f}% 가 목표 범위 {lo*100:.0f}~{hi*100:.0f}% 밖이에요.")
        if res.get("timeouts"):
            print(f"경고: 끝나지 않은 전투 {res['timeouts']}판 — 버그일 가능성이 높아요.")
            return 1
    return code


def compare(a_path, b_path, diff_path, tol=0.002):
    from PIL import Image, ImageChops
    a = Image.open(a_path).convert("RGB")
    b = Image.open(b_path).convert("RGB")
    if a.size != b.size:
        return False, f"크기가 달라요 {a.size} vs {b.size}"
    d = ImageChops.difference(a, b)
    mask = d.convert("L").point(lambda v: 255 if v > 8 else 0)
    changed = mask.histogram()[255]
    ratio = changed / (a.size[0] * a.size[1])
    if changed:
        vis = a.copy()
        red = Image.new("RGB", a.size, (255, 0, 64))
        vis.paste(red, mask=mask)
        vis.save(diff_path)
    return ratio <= tol, f"바뀐 픽셀 {changed}개 ({ratio*100:.3f}%)"


# 화면 배치(game/data/layouts.lua 와 같은 id). 통제 UI 게임 탭의 선택지가 된다.
VARIANTS = {
    "field": ("기본", "왼쪽 슬롯, 오른쪽 필드. 한눈에 전체 전투가 보임"),
    "zoom": ("확대 카메라", "필드를 2배로 키우고 카메라가 영웅을 따라감. 스프라이트 확인용"),
    "dungeon": ("던전", "어두운 돌바닥과 가장자리 그늘, 슬롯은 오른쪽"),
}
# 통제 UI '테스트 맵' 탭용 웹 빌드: 켜자마자 테스트 맵으로 시작(이름 → 화면 배치)
TEST_BUILDS = {"test": "field", "test_zoom": "zoom"}


def cmd_variants(a):
    """배치마다 전투 장면 미리보기를 찍어 out/variants/<id>.png, 목록은 out/variants.json"""
    d = OUT / "variants"
    d.mkdir(parents=True, exist_ok=True)
    stage("미리보기", "run", f"{len(VARIANTS)}개")
    bad = 0
    for v in VARIANTS:
        png = d / f"{v}.png"
        code, out = love_run("--shot", "fight", "--variant", v, "--out", str(png), timeout=60)
        if code != 0 or not png.exists():
            print(f"[{v}] 미리보기 실패 (코드 {code})\n{out}")
            bad += 1
            continue
        print(f"@@OUTPUT {png.relative_to(ROOT).as_posix()}", flush=True)
        print(f"[{v}] {VARIANTS[v][0]} → {png.relative_to(ROOT)}")
    (OUT / "variants.json").write_text(json.dumps(
        [{"id": k, "name": n, "desc": t} for k, (n, t) in VARIANTS.items()], ensure_ascii=False, indent=2), encoding="utf-8")
    stage("미리보기", "fail" if bad else "ok", f"{len(VARIANTS) - bad}/{len(VARIANTS)}")
    return 1 if bad else 0


def cmd_shot(a):
    shots = OUT / "shots"
    shots.mkdir(parents=True, exist_ok=True)
    GOLDEN.mkdir(parents=True, exist_ok=True)
    scenes = SCENES if a.scene in (None, "all") else [a.scene]
    bad = 0
    for s in scenes:
        png = shots / f"{s}.png"
        if png.exists():
            png.unlink()
        code, out = love_run("--shot", s, "--out", str(png), timeout=60)
        if code != 0 or not png.exists():
            print(f"[{s}] 스크린샷 실패 (코드 {code})\n{out}")
            bad += 1
            continue
        print(f"@@OUTPUT {png.relative_to(ROOT).as_posix()}", flush=True)
        gold = GOLDEN / f"{s}.png"
        if a.update or not gold.exists():
            shutil.copyfile(png, gold)
            print(f"[{s}] 기준 화면 저장: {gold.relative_to(ROOT)}")
            continue
        ok, msg = compare(png, gold, shots / f"{s}.diff.png")
        print(f"[{s}] {'같음' if ok else '달라짐'} — {msg}  → {png.relative_to(ROOT)}")
        if not ok:
            print(f"@@OUTPUT {(shots / f'{s}.diff.png').relative_to(ROOT).as_posix()}", flush=True)
            print(f"      빨간 표시: {(shots / f'{s}.diff.png').relative_to(ROOT)}  "
                  "(의도한 변경이면 직접 눈으로 확인한 뒤 --update)")
            bad += 1
    return 1 if bad else 0


def cmd_replay(a):
    """자동 플레이를 몇 초 녹화해 out/replay.gif 로. 통제 UI 게임 탭에 바로 뜬다."""
    from PIL import Image
    stage("녹화", "run", f"{a.seconds}초 자동 플레이")
    frames_dir = OUT / "replay_frames"
    if frames_dir.exists():
        shutil.rmtree(frames_dir)
    frames_dir.mkdir(parents=True)
    code, out = love_run("--record", str(a.seconds), "--variant", getattr(a, "variant", "field") or "field",
                         "--out", str(frames_dir), timeout=120 + a.seconds * 10)
    files = sorted(frames_dir.glob("f*.png"))
    if code != 0 or not files:
        stage("녹화", "fail", f"코드 {code}")
        print(f"녹화 실패 (코드 {code})\n{out}")
        return 1
    stage("녹화", "ok", f"프레임 {len(files)}장")
    stage("GIF 만들기", "run")
    ims = [Image.open(f).convert("RGB") for f in files]
    # 팔레트 하나로 묶어 GIF 크기를 줄임
    pal = ims[len(ims) // 2].quantize(colors=128, method=Image.Quantize.MEDIANCUT)
    gif = [im.quantize(palette=pal, dither=Image.Dither.NONE) for im in ims]
    dst = OUT / "replay.gif"
    gif[0].save(dst, save_all=True, append_images=gif[1:], duration=66, loop=0, optimize=False)
    shutil.copyfile(files[-1], OUT / "replay_last.png")
    stage("GIF 만들기", "ok", f"{dst.stat().st_size // 1024}KB")
    print(f"@@OUTPUT {dst.relative_to(ROOT).as_posix()}", flush=True)
    print(f"녹화 완료: {dst.relative_to(ROOT)} ({len(files)}프레임, 마지막 장면 out/replay_last.png)")
    return 0


def stage(name, status, detail=""):
    print(f"@@STAGE {name}|{status}|{detail}", flush=True)


def cmd_check(a):
    print("== 1/4 테스트 ==")
    stage("테스트", "run")
    t = cmd_test(argparse.Namespace(filter=None))
    stage("테스트", "ok" if t == 0 else "fail")
    print("\n== 2/4 시뮬레이터 ==")
    stage("시뮬레이터", "run")
    s = cmd_sim(argparse.Namespace(n=200 if a.quick else 1000, seed=1))
    s = cmd_sim_endless(argparse.Namespace(n=200 if a.quick else 1000, seed=1)) or s
    stage("시뮬레이터", "ok" if s == 0 else "fail")
    print("\n== 3/4 스크린샷 비교 ==")
    stage("스크린샷", "run")
    sh = cmd_shot(argparse.Namespace(scene="all", update=False))
    stage("스크린샷", "ok" if sh == 0 else "fail")
    print("\n== 4/4 자동 플레이 녹화 (UI 게임 탭에 표시) ==")
    rp = cmd_replay(argparse.Namespace(seconds=8 if a.quick else 15, variant="field"))
    cmd_variants(a)  # 배치별 미리보기 갱신(UI 게임 탭 선택지)
    ok = t == 0 and s == 0 and sh == 0 and rp == 0
    print("\n" + ("점검 통과" if ok else "점검 실패: 위 내용을 고치기 전에는 '완료'라고 하지 말 것"))
    if ok:
        OUT.mkdir(exist_ok=True)
        (OUT / ".last_check").write_text(source_fingerprint(), encoding="utf-8")
    return 0 if ok else 1


def source_fingerprint():
    """게임 코드·데이터의 변경 여부를 알기 위한 지문(파일 경로+크기+수정 시각)."""
    parts = []
    for p in sorted(GAME.rglob("*")):
        if p.is_file() and p.suffix in (".lua", ".png", ".ogg", ".wav", ".mp3"):
            st = p.stat()
            parts.append(f"{p.relative_to(GAME)}:{st.st_size}:{int(st.st_mtime)}")
    import hashlib
    return hashlib.sha1("\n".join(parts).encode()).hexdigest()


def cmd_run(a):
    extra = ["--sandbox", a.sandbox] if getattr(a, "sandbox", None) is not None else []
    subprocess.Popen([str(find_love(console=False)), str(GAME), *extra])
    print("게임 창을 열었어요" + (f" (테스트 맵, {a.sandbox or '첫 캐릭터'})" if extra else ""))
    return 0


def save_dir():
    from common import love_save_dir
    return love_save_dir("game-harness")


def cmd_logs(a):
    logs = save_dir() / "logs"
    files = sorted(logs.glob("crash-*.txt"), key=lambda p: p.stat().st_mtime, reverse=True) if logs.exists() else []
    if not files:
        print(f"튕김 로그 없음 ({logs})")
        return 0
    print(f"최근 튕김 로그 {len(files)}개 중 최신: {files[0]}\n")
    print(files[0].read_text(encoding="utf-8", errors="replace"))
    return 0


def cmd_build(a):
    exe_dir = find_love(console=False).parent
    dist = ROOT / "dist"
    name = a.name
    target = dist / name
    if target.exists():
        shutil.rmtree(target)
    target.mkdir(parents=True)
    love_file = dist / f"{name}.love"
    with zipfile.ZipFile(love_file, "w", zipfile.ZIP_DEFLATED) as z:
        for p in GAME.rglob("*"):
            rel = p.relative_to(GAME)
            if p.is_file() and rel.parts[0] != "tests":
                z.write(p, rel.as_posix())
    if sys.platform == "darwin":
        # 맥: love.app 을 복사하고 Resources 에 .love 를 넣으면 단독 앱이 된다
        app_src = find_love(console=False).parents[1].parent      # .../love.app
        app = target / f"{name}.app"
        shutil.copytree(app_src, app, symlinks=True)
        shutil.copy2(love_file, app / "Contents" / "Resources" / f"{name}.love")
        print(f"빌드 완료: {app}  (맥 앱. 배포하려면 서명·공증이 필요할 수 있어요)")
        return 0
    if sys.platform != "win32":
        print(f"빌드 완료: {love_file}  (리눅스는 love {love_file.name} 로 실행)")
        return 0
    # love.exe 뒤에 .love 를 붙이면 단독 실행 파일이 된다
    with open(target / f"{name}.exe", "wb") as f:
        f.write((exe_dir / "love.exe").read_bytes())
        f.write(love_file.read_bytes())
    for dll in exe_dir.glob("*.dll"):
        shutil.copy2(dll, target)
    if (exe_dir / "license.txt").exists():
        shutil.copy2(exe_dir / "license.txt", target / "LOVE-license.txt")
    print(f"빌드 완료: {target}  (이 폴더 통째로 스팀에 올리면 됩니다)")
    return 0


def cmd_web(a):
    """브라우저용 빌드(love.js 호환 모드) → out/web/  통제 UI 의 '게임' 탭이 이걸 띄운다."""
    stage("웹 빌드", "run")
    lovejs = ROOT / "tools" / "web" / "node_modules" / "love.js" / "index.js"
    if not lovejs.exists():
        stage("웹 빌드", "fail", "love.js 없음")
        print("love.js 가 없어요: cd tools/web && npm install")
        return 1
    OUT.mkdir(exist_ok=True)
    web_root = OUT / "web"
    want = getattr(a, "variant", None)
    clear = web_root / want if want else web_root  # 하나만 빌드하면 나머지 빌드는 남겨 둔다
    if clear.exists():
        shutil.rmtree(clear)
    web_root.mkdir(exist_ok=True)
    names = [want] if want else list(VARIANTS) + list(TEST_BUILDS)
    for v in names:
        layout = TEST_BUILDS.get(v, v)
        stage("웹 빌드", "run", f"{VARIANTS[layout][0]} ({v})")
        love_file = OUT / f"game_{v}.love"
        with zipfile.ZipFile(love_file, "w", zipfile.ZIP_DEFLATED) as z:
            for p in GAME.rglob("*"):
                rel = p.relative_to(GAME)
                if p.is_file() and rel.parts[0] != "tests" and rel.as_posix() != "conf.lua":
                    z.write(p, rel.as_posix())
            # 웹 엔진(love.js)은 11.4 라서, 버전 경고 창이 뜨지 않게 웹 빌드에서만 11.4 로 적는다
            conf = (GAME / "conf.lua").read_text(encoding="utf-8").replace('"11.5"', '"11.4"')
            z.writestr("conf.lua", conf)
            z.writestr("variant.lua", f'return "{layout}"\n')
            if v in TEST_BUILDS:
                z.writestr("start.lua", 'return { sandbox = "" }\n')  # 켜자마자 테스트 맵
        web = web_root / v
        r = subprocess.run(["node", str(lovejs), str(love_file), str(web), "-c", "-t", "Game", "-m", "67108864"],
                           capture_output=True, text=True, encoding="utf-8", errors="replace")
        if r.returncode != 0 or not (web / "index.html").exists():
            stage("웹 빌드", "fail", f"{v}: love.js 실패")
            print(r.stdout[-2000:], r.stderr[-2000:])
            return 1
        # 기본 페이지의 제목·여백·안내 문구를 지우고 게임 화면만 꽉 차게(픽셀 그대로 확대)
        idx = web / "index.html"
        html = idx.read_text(encoding="utf-8")
        html = html.replace("</head>", """<style>
html,body{margin:0;height:100%;background:#000;overflow:hidden}
body>*:not(center):not(script){display:none!important}
center,center>div{height:100%}
center h1{display:none}
#canvas,#loadingCanvas{width:100vw!important;height:100vh!important;object-fit:contain;image-rendering:pixelated;display:block;margin:0}
</style></head>""", 1)
        idx.write_text(html, encoding="utf-8")
        print(f"[{v}] {VARIANTS[layout][0]}{' · 테스트 맵' if v in TEST_BUILDS else ''} → out/web/{v}/")
    stage("웹 빌드", "ok", "out/web")
    print("웹 빌드 완료: out/web  (통제 UI 의 '게임' 탭에서 플레이)")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("test"); p.add_argument("--filter"); p.set_defaults(f=cmd_test)
    p = sub.add_parser("sim"); p.add_argument("-n", type=int, default=1000); p.add_argument("--seed", type=int, default=1); p.add_argument("--endless", action="store_true", help="무한 모드 시뮬"); p.set_defaults(f=cmd_sim)
    p = sub.add_parser("shot"); p.add_argument("scene", nargs="?"); p.add_argument("--update", action="store_true"); p.set_defaults(f=cmd_shot)
    p = sub.add_parser("check"); p.add_argument("--quick", action="store_true"); p.set_defaults(f=cmd_check)
    p = sub.add_parser("replay"); p.add_argument("--seconds", type=int, default=15); p.add_argument("--variant", default="field", choices=list(VARIANTS)); p.set_defaults(f=cmd_replay)
    p = sub.add_parser("run"); p.set_defaults(f=cmd_run)
    p.add_argument("--sandbox", nargs="?", const="", help="바로 테스트 맵으로(캐릭터 id 를 주면 그걸 골라 둠)")
    p = sub.add_parser("logs"); p.set_defaults(f=cmd_logs)
    p = sub.add_parser("web"); p.add_argument("--variant", choices=list(VARIANTS) + list(TEST_BUILDS)); p.set_defaults(f=cmd_web)
    p = sub.add_parser("variants"); p.set_defaults(f=cmd_variants)
    p = sub.add_parser("build"); p.add_argument("--name", default="MyGame"); p.set_defaults(f=cmd_build)
    a = ap.parse_args()
    record_activity("build" if a.cmd in ("build", "run", "logs", "web") else "check", "dev.py " + a.cmd)
    sys.exit(a.f(a))


if __name__ == "__main__":
    main()
