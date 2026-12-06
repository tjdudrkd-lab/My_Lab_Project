"""사진 판독 시험 (API 없이, 무료 OCR Tesseract).

정답이 있는 A의 시험 서류(예약 문장·영수증)를 종이 사진처럼 그림으로 만들고,
휴대폰으로 찍은 것처럼 기울이고·흐리고·그림자·잡음을 넣은 뒤
  사진 → local_ocr.ocr_image → read_text / read_receipt(규칙 기반)
으로 읽어서 정답과 비교해요.

  python tests/run_photo_eval.py              # 깨끗한 사진 + 휴대폰 사진, 시험 파일 전부
  python tests/run_photo_eval.py --keep       # 만든 사진을 tests/photo_cases/ 에 남기기
  python tests/run_photo_eval.py --llm --photos tests/photo_cases
      # 클로드(LLM)가 사진 글자를 옮겨 적고 같은 규칙으로 판독 (ANTHROPIC_API_KEY 필요, tesseract·playwright 필요 없음)
      # --photos: 미리 만든 사진(<id>_clean.png, <id>_phone.jpg)을 그대로 씀 → 무료 OCR과 같은 사진으로 비교

필요한 것: tesseract (한국어 kor), opencv-python, playwright(종이 그림 만들 때).
결과: tests/results_photo_ocr.md, .json  (--llm 이면 tests/results_photo_llm.md, .json)
"""

from __future__ import annotations

import argparse
import html
import json
import random
import sys
import tempfile
import zlib
from datetime import date
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from ai_reader import read_receipt, read_text  # noqa: E402
from ai_reader import config, llm, ocr  # noqa: E402
from ai_reader.local_ocr import ocr_available, ocr_image_detail  # noqa: E402

HERE = Path(__file__).parent
SETS = [  # (파일, 판독 함수 이름)
    ("sentences.json", "read_text"),
    ("holdout_sentences.json", "read_text"),
    ("receipts.json", "read_receipt"),
    ("holdout_receipts.json", "read_receipt"),
]
FIELDS = {
    "read_text": ["hospital", "visit_date", "visit_time", "need_companion", "status"],
    "read_receipt": ["hospital", "visit_date", "done_time", "next_visit_date", "next_visit_time", "status"],
}
PAPER = """<!doctype html><html><head><meta charset="utf-8"><style>
body{{margin:0;background:#fff}}
.p{{width:{w}px;padding:44px 48px;background:#fbfaf5;font-family:"Noto Sans CJK KR","Malgun Gothic",sans-serif;
   font-size:{fs}px;line-height:1.6;color:#1d1d1d;white-space:pre-wrap;word-break:keep-all}}
</style></head><body><div class="p">{text}</div></body></html>"""


def render_papers(cases: list[dict], out_dir: Path) -> None:
    """글자를 종이(문자 캡처·안내지) 그림으로. 줄바꿈 없는 문장은 폭에 맞춰 줄바꿈됨."""
    from playwright.sync_api import sync_playwright

    with sync_playwright() as p:
        b = p.chromium.launch()
        pg = b.new_page(viewport={"width": 900, "height": 600})
        for c in cases:
            rnd = random.Random(c["id"])
            pg.set_content(PAPER.format(w=rnd.choice([620, 700, 780]), fs=rnd.choice([24, 26, 28]),
                                        text=html.escape(c["text"])))
            pg.locator(".p").screenshot(path=str(out_dir / f"{c['id']}_clean.png"))
        b.close()


def phone_photo(img: np.ndarray, seed: str) -> np.ndarray:
    """휴대폰으로 찍은 것처럼: 책상 위에 놓고 비스듬히, 기울기·원근·그림자·흐림·잡음·JPEG."""
    rnd = random.Random(seed)
    h, w = img.shape[:2]
    pad = 60
    desk = np.full((h + 2 * pad, w + 2 * pad, 3), (120, 128, 140), np.uint8)  # 책상
    desk[pad:pad + h, pad:pad + w] = img
    H, W = desk.shape[:2]
    # 원근 (위가 조금 좁게) + 기울기
    d = lambda: rnd.uniform(-0.03, 0.03) * W  # noqa: E731
    src = np.float32([[0, 0], [W, 0], [W, H], [0, H]])
    dst = np.float32([[d() + W * 0.02, d()], [W - W * 0.02 + d(), d()], [W + d(), H + d()], [d(), H + d()]])
    desk = cv2.warpPerspective(desk, cv2.getPerspectiveTransform(src, dst), (W, H), borderValue=(120, 128, 140))
    ang = rnd.uniform(-4, 4)
    m = cv2.getRotationMatrix2D((W / 2, H / 2), ang, 1.0)
    desk = cv2.warpAffine(desk, m, (W, H), borderValue=(120, 128, 140))
    # 그림자 (한쪽이 어두운 조명)
    gx = np.linspace(rnd.uniform(0.62, 0.8), 1.0, W)[None, :, None]
    if rnd.random() < 0.5:
        gx = gx[:, ::-1]
    desk = np.clip(desk * gx, 0, 255).astype(np.uint8)
    # 손떨림 흐림 + 잡음 + 해상도 낮춤 + JPEG
    k = rnd.choice([3, 3, 5])
    desk = cv2.GaussianBlur(desk, (k, k), 0)
    desk = np.clip(desk + np.random.default_rng(zlib.crc32(seed.encode())).normal(0, 6, desk.shape), 0, 255).astype(np.uint8)
    scale = rnd.uniform(0.75, 0.95)
    desk = cv2.resize(desk, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
    ok, buf = cv2.imencode(".jpg", desk, [cv2.IMWRITE_JPEG_QUALITY, rnd.choice([60, 70, 80])])
    return cv2.imdecode(buf, cv2.IMREAD_COLOR)


def judge(func: str, text: str, today: date) -> dict:
    return (read_text if func == "read_text" else read_receipt)(text, today=today, use_llm=False)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--keep", action="store_true", help="만든 사진을 tests/photo_cases/ 에 남기기")
    ap.add_argument("--llm", action="store_true", help="무료 OCR 대신 클로드(LLM)가 사진 글자를 옮겨 적기")
    ap.add_argument("--photos", help="미리 만든 사진 폴더 (<id>_clean.png, <id>_phone.jpg). 주면 새로 만들지 않음")
    args = ap.parse_args()
    if args.llm:
        if not llm.available():
            sys.exit("ANTHROPIC_API_KEY 가 없어요. 터미널에서 $env:ANTHROPIC_API_KEY=\"키\" 를 먼저 입력해 주세요.")
    elif not ocr_available():
        sys.exit("tesseract(한국어 kor)가 없어요. README '사진 판독 (API 없이)' 를 보고 설치해 주세요.")

    def read_image(png_bytes: bytes) -> dict:
        """사진 → {text, unsure}. 서버와 같은 길: 클로드면 ocr.read_photo, 아니면 무료 OCR."""
        if args.llm:
            try:
                return {"text": ocr.read_photo(png_bytes)["text"], "unsure": []}
            except ocr.PhotoReadingUnavailable as e:   # 못 읽으면 빈 글자 → 판독이 '확인 필요'
                print(f"   (사진 못 읽음: {e})")
                return {"text": "", "unsure": []}
        return ocr_image_detail(png_bytes)

    work = Path(args.photos) if args.photos else (HERE / "photo_cases" if args.keep else Path(tempfile.mkdtemp()))
    work.mkdir(exist_ok=True)
    rows, total = [], {"clean": [0, 0], "phone": [0, 0], "base": [0, 0]}
    silent = {"clean": 0, "phone": 0}  # 틀린 값인데 "정상"(바로 확정)으로 나온 서류
    flagged = {"clean": 0, "phone": 0}  # OCR 자신감이 낮아 서버가 '확인 필요'로 돌린 서류
    for fname, func in SETS:
        data = json.loads((HERE / fname).read_text(encoding="utf-8"))
        today = date.fromisoformat(data["today"])
        cases = data["cases"]
        if not args.photos:
            render_papers(cases, work)
        for c in cases:
            fields = [f for f in FIELDS[func] if f in c["expect"]]
            base = judge(func, c["text"], today)  # 글자 그대로 넣었을 때 (사진 없이)
            clean = cv2.imread(str(work / f"{c['id']}_clean.png"))
            ready = work / f"{c['id']}_phone.jpg"
            phone = cv2.imread(str(ready)) if args.photos and ready.exists() else phone_photo(clean, c["id"])
            if args.keep and not args.photos:
                cv2.imwrite(str(work / f"{c['id']}_phone.jpg"), phone)
            row = {"set": fname, "id": c["id"], "kind": c.get("kind", ""), "fields": fields}
            for name, img in (("clean", clean), ("phone", phone)):
                ok_, buf = cv2.imencode(".png" if name == "clean" else ".jpg", img)
                det = read_image(buf.tobytes())
                got = judge(func, det["text"], today)
                if det["unsure"]:  # 서버와 똑같이: 자신 없는 숫자가 있으면 '확인 필요' (운영자가 봄)
                    got = {**got, "status": "확인 필요"}
                    flagged[name] += 1
                miss = {f: got.get(f) for f in fields if got.get(f) != c["expect"][f]}
                row[name] = miss
                # 위험한 것만 셈: '정상'(바로 확정)인데 틀린 값이 들어감 (못 읽어 비어 있는 건 아무것도 안 넣으니 제외)
                if got.get("status") == "정상" and any(f != "status" and v is not None for f, v in miss.items()):
                    silent[name] += 1
                    row[name + "_silent"] = True
                total[name][0] += len(fields) - len(miss)
                total[name][1] += len(fields)
            bmiss = [f for f in fields if base.get(f) != c["expect"][f]]
            total["base"][0] += len(fields) - len(bmiss)
            total["base"][1] += len(fields)
            rows.append(row)
            print(f"{c['id']:>6}  깨끗한 사진 {'O' if not row['clean'] else 'X ' + str(row['clean'])}"
                  f"   휴대폰 사진 {'O' if not row['phone'] else 'X ' + str(row['phone'])}")

    pct = lambda a: f"{a[0]}/{a[1]} ({a[0] / a[1] * 100:.0f}%)"  # noqa: E731
    docs = len(rows)
    ok_docs = {k: sum(1 for r in rows if not r[k]) for k in ("clean", "phone")}
    title = (f"클로드({config.OCR_MODEL})가 글자 옮겨 적기 + 규칙 판독" if args.llm
             else "API 없이: Tesseract OCR + 규칙 판독")
    md = [f"# 사진 판독 시험 ({title})\n",
          f"기준일 {date.today()} · 서류 {docs}장 (A 시험 파일 4개: 예약 문장·영수증, 원래 정답 그대로)\n",
          "| 입력 | 항목 정확도 | 서류 전부 맞음 | 틀린 값으로 바로 확정 | 흐림 → 확인 필요 |", "|---|---|---|---|---|",
          f"| 글자 그대로 (사진 없이, 비교용) | {pct(total['base'])} | – | – | – |",
          f"| 깨끗한 사진 (스캔·캡처) | {pct(total['clean'])} | {ok_docs['clean']}/{docs} | {silent['clean']}건 "
          f"| {flagged['clean']}장 |",
          f"| 휴대폰 사진 (기울기·원근·그림자·흐림·잡음·JPEG) | {pct(total['phone'])} | {ok_docs['phone']}/{docs} "
          f"| {silent['phone']}건 | {flagged['phone']}장 |",
          "", "## 틀린 것 (항목: OCR 뒤 판독값)", "", "| 서류 | 유형 | 깨끗한 사진 | 휴대폰 사진 |", "|---|---|---|---|"]
    for r in rows:
        if r["clean"] or r["phone"]:
            f = lambda m: ", ".join(f"{k}={v}" for k, v in m.items()) or "O"  # noqa: E731
            md.append(f"| {r['id']} | {r['kind']} | {f(r['clean'])} | {f(r['phone'])} |")
    md += ["", "사진은 실제 사진이 아니라 시험 서류 글자로 만든 그림이에요. 실제 휴대폰 사진은 조명·구김에 따라 더 낮을 수 있어요.",
           "틀린 서류는 대부분 '확인 필요'가 되어 운영자가 고쳐요 (잘못된 시각으로 바로 확정되는지가 더 중요)."]
    out = "results_photo_llm" if args.llm else "results_photo_ocr"
    (HERE / f"{out}.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    (HERE / f"{out}.json").write_text(json.dumps({"total": total, "silent": silent, "flagged": flagged, "rows": rows}, ensure_ascii=False,
                                                            indent=1, default=str), encoding="utf-8")
    print("\n" + "\n".join(md[2:7]))


if __name__ == "__main__":
    main()
