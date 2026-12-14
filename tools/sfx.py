"""효과음 파이프라인 (김민 대표 방식: ElevenLabs 효과음 + 산 에셋 + 음악은 사람 작곡)

  # ElevenLabs 로 효과음 생성 → ffmpeg 로 ogg 변환 → game/assets/sfx/<이름>.ogg → 장부 기록
  python tools/sfx.py gen spin "short mechanical slot machine reel spin, retro arcade" --dur 1.2
  python tools/sfx.py gen line "bright coin jingle win chime, 8-bit" --dur 0.8

  # 산 에셋이나 받은 음악 넣기(형식 변환 + 장부 기록)
  python tools/sfx.py add 받은파일.wav fight --source "asset-pack:Retro SFX Pack" --license "상업 사용 가능"
  python tools/sfx.py add 곡.mp3 stage1 --music --source "human:작곡가이름" --license "무상 사용 허락(메일 보관)"

게임 코드가 쓰는 효과음 이름: spin, line, fight, win, lose (game/main.lua 참고)
.env 에 ELEVENLABS_API_KEY 필요.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import MUSIC, ROOT, SFX, load_env  # noqa: E402
import ledger  # noqa: E402

RAW = ROOT / "art" / "raw_sfx"


def to_ogg(src, dst):
    ff = shutil.which("ffmpeg")
    dst.parent.mkdir(parents=True, exist_ok=True)
    if not ff:
        # ffmpeg 가 없으면 원본 형식 그대로(LÖVE 는 mp3/wav/ogg 모두 재생 가능)
        dst = dst.with_suffix(Path(src).suffix)
        shutil.copyfile(src, dst)
        return dst
    subprocess.run([ff, "-y", "-loglevel", "error", "-i", str(src), "-c:a", "libvorbis", "-q:a", "5", str(dst)], check=True)
    return dst


def gen_elevenlabs(prompt, out_mp3, dur=None, influence=0.4):
    load_env()
    key = os.environ.get("ELEVENLABS_API_KEY")
    if not key:
        raise SystemExit(".env 에 ELEVENLABS_API_KEY 가 없어요 (.env.example 참고).")
    body = {"text": prompt, "prompt_influence": influence}
    if dur:
        body["duration_seconds"] = dur
    req = urllib.request.Request("https://api.elevenlabs.io/v1/sound-generation?output_format=mp3_44100_128",
                                 data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json", "xi-api-key": key})
    try:
        with urllib.request.urlopen(req, timeout=120) as r:
            data = r.read()
    except urllib.error.HTTPError as e:
        raise SystemExit(f"ElevenLabs 오류 {e.code}: {e.read().decode(errors='replace')[:600]}")
    out_mp3.parent.mkdir(parents=True, exist_ok=True)
    out_mp3.write_bytes(data)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("gen"); p.add_argument("name"); p.add_argument("prompt")
    p.add_argument("--dur", type=float); p.add_argument("--influence", type=float, default=0.4)
    p = sub.add_parser("add"); p.add_argument("src"); p.add_argument("name")
    p.add_argument("--music", action="store_true"); p.add_argument("--source", required=True)
    p.add_argument("--license", default="")
    a = ap.parse_args()

    def stage(n, s, d=""):
        print(f"@@STAGE {n}|{s}|{d}", flush=True)

    if a.cmd == "gen":
        raw = RAW / f"{a.name}.mp3"
        stage("생성", "run", "ElevenLabs")
        try:
            gen_elevenlabs(a.prompt, raw, a.dur, a.influence)
        except SystemExit as e:
            stage("생성", "fail", str(e)[:120])
            raise
        stage("생성", "ok", "ElevenLabs")
        stage("형식 변환", "run", "ogg")
        out = to_ogg(raw, SFX / f"{a.name}.ogg")
        stage("형식 변환", "ok", out.suffix)
        stage("게임에 넣기", "ok", out.relative_to(ROOT).as_posix())
        ledger.add(out, "ai:ElevenLabs Sound Effects", license="ElevenLabs 약관(유료 플랜 상업 사용) 확인", prompt=a.prompt)
        stage("장부", "ok", "assets_ledger.json")
        print(f"@@OUTPUT {out.relative_to(ROOT).as_posix()}", flush=True)
        print(f"완료: {out.relative_to(ROOT)}  (원본 {raw.relative_to(ROOT)})")
    elif a.cmd == "add":
        folder = MUSIC if a.music else SFX
        stage("형식 변환", "run", "ogg")
        out = to_ogg(Path(a.src), folder / f"{a.name}.ogg")
        stage("형식 변환", "ok", out.suffix)
        stage("게임에 넣기", "ok", out.relative_to(ROOT).as_posix())
        ledger.add(out, a.source, license=a.license, note=f"원본 {Path(a.src).name}")
        stage("장부", "ok", "assets_ledger.json")
        print(f"@@OUTPUT {out.relative_to(ROOT).as_posix()}", flush=True)
        print(f"완료: {out.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
