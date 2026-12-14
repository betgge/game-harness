"""에셋 출처 장부. 모든 그림·소리·음악의 출처와 라이선스, AI 사용 여부를 기록한다.
→ ASSETS.md(출처 목록)와 docs/steam_ai_disclosure.md(스팀 AI 고지 초안)를 자동으로 만든다.

  python tools/ledger.py add game/assets/music/stage1.ogg --source "human:작곡가이름" --license "무상 사용 허락(메일 보관)"
  python tools/ledger.py add game/assets/sprites/coin.png --source "asset-pack:Tiny Icons" --license "상업 사용 가능"
  python tools/ledger.py report
  python tools/ledger.py check      # 장부에 없는 에셋 파일 찾기

source 형식: ai:<도구>  /  asset-pack:<팩 이름>  /  human:<사람 이름>  /  self (직접 제작)
"""
import argparse
import datetime
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import GAME, ROOT  # noqa: E402

LEDGER = ROOT / "assets_ledger.json"
ASSET_EXT = {".png", ".ogg", ".wav", ".mp3", ".ttf", ".otf"}


def load():
    if LEDGER.exists():
        return json.loads(LEDGER.read_text(encoding="utf-8"))
    return {"entries": []}


def save(data):
    LEDGER.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")


def add(path, source, license="", prompt="", note="", tool_detail=""):
    data = load()
    rel = Path(path).resolve().relative_to(ROOT).as_posix()
    data["entries"] = [e for e in data["entries"] if e["path"] != rel]
    data["entries"].append({
        "path": rel,
        "source": source,
        "license": license,
        "prompt": prompt,
        "tool_detail": tool_detail,
        "note": note,
        "date": datetime.date.today().isoformat(),
    })
    data["entries"].sort(key=lambda e: e["path"])
    save(data)
    report(quiet=True)


def kind(path):
    p = path.lower()
    if "/sprites/" in p or p.endswith(".png"):
        return "그림"
    if "/music/" in p:
        return "음악"
    return "효과음"


def report(quiet=False):
    data = load()
    rows = ["# 에셋 출처 목록 (자동 생성 — 직접 고치지 말고 tools/ledger.py 사용)", "",
            "| 파일 | 종류 | 출처 | 라이선스 | 날짜 |", "|---|---|---|---|---|"]
    ai_kinds = {}
    for e in data["entries"]:
        rows.append(f"| {e['path']} | {kind(e['path'])} | {e['source']} | {e['license']} | {e['date']} |")
        if e["source"].startswith("ai:"):
            ai_kinds.setdefault(kind(e["path"]), set()).add(e["source"][3:])
    (ROOT / "ASSETS.md").write_text("\n".join(rows) + "\n", encoding="utf-8")

    ko = ["- 코드: 개발 과정에서 AI 코딩 도구(Claude Code 등)의 도움을 받았고, 모든 코드는 개발자가 직접 검토·테스트했습니다."]
    en = ["- Code: AI coding assistants were used during development; all code was reviewed and tested by the developer."]
    names = {"그림": ("일부 그림(스프라이트·배경·효과)", "Some visual assets (sprites, backgrounds, effects)"),
             "효과음": ("일부 효과음", "Some sound effects"),
             "음악": ("일부 음악", "Some music")}
    for k, tools in sorted(ai_kinds.items()):
        t = ", ".join(sorted(tools))
        ko.append(f"- {names[k][0]}: 생성형 AI({t})로 초안을 만든 뒤 개발자가 직접 수정·검토했습니다.")
        en.append(f"- {names[k][1]}: drafted with generative AI ({t}) and then edited and reviewed by the developer.")
    doc = ["# 스팀 AI 사용 고지 초안 (자동 생성)", "",
           "스팀 상점 페이지의 'AI 생성 콘텐츠 공개' 칸에 붙여 넣기 전에 직접 읽고 다듬으세요.", "",
           "## 한국어", *ko, "- 게임 실행 중에 실시간으로 AI 콘텐츠를 생성하지 않습니다.", "",
           "## English", *en, "- The game does not generate any AI content at runtime.", ""]
    (ROOT / "docs").mkdir(exist_ok=True)
    (ROOT / "docs" / "steam_ai_disclosure.md").write_text("\n".join(doc), encoding="utf-8")
    if not quiet:
        print(f"장부 {len(data['entries'])}건 → ASSETS.md, docs/steam_ai_disclosure.md 갱신")


def check():
    data = load()
    known = {e["path"] for e in data["entries"]}
    missing = []
    for p in (GAME / "assets").rglob("*"):
        if p.is_file() and p.suffix.lower() in ASSET_EXT:
            rel = p.relative_to(ROOT).as_posix()
            if rel not in known:
                missing.append(rel)
    if missing:
        print("장부에 없는 에셋(출처를 기록하세요):")
        for m in missing:
            print("  - " + m)
        return 1
    print("모든 에셋이 장부에 있음")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("add")
    p.add_argument("path"); p.add_argument("--source", required=True)
    p.add_argument("--license", default=""); p.add_argument("--note", default="")
    sub.add_parser("report")
    sub.add_parser("check")
    a = ap.parse_args()
    if a.cmd == "add":
        add(a.path, a.source, a.license, note=a.note)
        print(f"기록함: {a.path}")
    elif a.cmd == "report":
        report()
    elif a.cmd == "check":
        sys.exit(check())


if __name__ == "__main__":
    main()
