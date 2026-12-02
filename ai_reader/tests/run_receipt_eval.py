"""영수증·처방전 테스트 10개를 판독하고 정답과 비교해요.

  python tests/run_receipt_eval.py           # LLM 키가 있으면 LLM, 없으면 규칙 기반
  python tests/run_receipt_eval.py --rule    # 규칙 기반만

결과: tests/results_receipt_<방식>.md, .json
"""

from __future__ import annotations

import argparse
import json
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from ai_reader import llm  # noqa: E402
from ai_reader.receipt import read_receipt  # noqa: E402

FIELDS = ["hospital", "visit_date", "done_time", "next_visit_date", "next_visit_time", "status"]
HERE = Path(__file__).parent



def _suffix(file: str) -> str:
    """기본 파일이면 예전 이름 그대로, 아니면 파일 이름을 붙여서 (예: results_holdout_sentences_rule.md)"""
    stem = Path(file).stem
    return "" if stem in ("sentences", "receipts") else f"_{stem}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rule", action="store_true")
    ap.add_argument("--file", default="receipts.json", help="테스트 파일 (tests 폴더 안). 예: holdout_receipts.json")
    args = ap.parse_args()
    use_llm = not args.rule and llm.available()
    mode = "llm" if use_llm else "rule"

    data = json.loads((HERE / args.file).read_text(encoding="utf-8"))
    today = date.fromisoformat(data["today"])
    hit = {f: [0, 0] for f in FIELDS}
    rows, outputs = [], []
    for c in data["cases"]:
        r = read_receipt(c["text"], today=today, use_llm=use_llm)
        outputs.append({"id": c["id"], "text": c["text"], "result": r})
        marks = {}
        for f in FIELDS:
            if f not in c["expect"]:
                marks[f] = "–"
                continue
            ok = r[f] == c["expect"][f]
            hit[f][0] += ok
            hit[f][1] += 1
            marks[f] = "O" if ok else f"X ({r[f]})"
        rows.append((c, r, marks))

    tn, td = sum(v[0] for v in hit.values()), sum(v[1] for v in hit.values())
    lines = [f"# 영수증·처방전 판독 결과 ({'LLM ' + llm.config.LLM_MODEL if use_llm else '규칙 기반, LLM 미사용'})",
             "", f"기준일 {data['today']} · 문서 {len(rows)}개", "", "| 항목 | 맞음 | 정확도 |", "|---|---|---|"]
    lines += [f"| {f} | {n}/{d} | {n / d:.0%} |" for f, (n, d) in hit.items()]
    lines += ["", f"**전체 {tn}/{td} ({tn / td:.0%})**", "",
              "| ID | 유형 | 병원 | 진료일 | 수납 시각 | 다음 예약일 | 다음 시각 | 상태 | 확인 필요 사유 |",
              "|---|---|---|---|---|---|---|---|---|"]
    for c, r, m in rows:
        lines.append(f"| {c['id']} | {c['kind']} | {m['hospital']} | {m['visit_date']} | {m['done_time']} | {m['next_visit_date']} | "
                     f"{m['next_visit_time']} | {m['status']} | {'; '.join(r['issues'])} |")
    (HERE / f"results_receipt{_suffix(args.file)}_{mode}.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    (HERE / f"results_receipt{_suffix(args.file)}_{mode}.json").write_text(json.dumps(outputs, ensure_ascii=False, indent=2),
                                                      encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
