"""테스트 문장 20개를 판독하고 정답과 비교해서 결과 표를 만들어요.

  python tests/run_eval.py            # LLM 키가 있으면 LLM, 없으면 규칙 기반
  python tests/run_eval.py --rule     # 규칙 기반만 (LLM과 비교용)

결과: tests/results_<방식>.md, tests/results_<방식>.json
"""

from __future__ import annotations

import argparse
import json
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from ai_reader import llm, read_text  # noqa: E402

FIELDS = ["hospital", "visit_date", "visit_time", "need_companion", "status"]
HERE = Path(__file__).parent



def _suffix(file: str) -> str:
    """기본 파일이면 예전 이름 그대로, 아니면 파일 이름을 붙여서 (예: results_holdout_sentences_rule.md)"""
    stem = Path(file).stem
    return "" if stem in ("sentences", "receipts") else f"_{stem}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rule", action="store_true", help="LLM 없이 규칙 기반만")
    ap.add_argument("--file", default="sentences.json", help="테스트 파일 (tests 폴더 안). 예: holdout_sentences.json")
    args = ap.parse_args()
    use_llm = not args.rule and llm.available()
    mode = "llm" if use_llm else "rule"

    data = json.loads((HERE / args.file).read_text(encoding="utf-8"))
    today = date.fromisoformat(data["today"])

    rows, outputs = [], []
    hit = {f: [0, 0] for f in FIELDS}
    for case in data["cases"]:
        r = read_text(case["text"], today=today, use_llm=use_llm)
        outputs.append({"id": case["id"], "text": case["text"], "result": r})
        marks = {}
        for f in FIELDS:
            if f not in case["expect"]:
                marks[f] = "–"
                continue
            ok = r[f] == case["expect"][f]
            hit[f][0] += ok
            hit[f][1] += 1
            marks[f] = "O" if ok else f"X ({r[f]})"
        rows.append((case, r, marks))

    lines = [f"# 판독 테스트 결과 ({'LLM ' + llm.config.LLM_MODEL if use_llm else '규칙 기반, LLM 미사용'})",
             "", f"기준일 {data['today']} · 문장 {len(rows)}개", "", "## 항목별 정확도", "",
             "| 항목 | 맞음 | 정확도 |", "|---|---|---|"]
    for f in FIELDS:
        n, d = hit[f]
        lines.append(f"| {f} | {n}/{d} | {n / d:.0%} |")
    total_n = sum(v[0] for v in hit.values())
    total_d = sum(v[1] for v in hit.values())
    lines += ["", f"**전체 {total_n}/{total_d} ({total_n / total_d:.0%})**", "",
              "## 문장별 결과 (O 맞음 · X 틀림(실제 출력) · – 채점 안 함)", "",
              "| ID | 유형 | 병원 | 날짜 | 시각 | 동행 | 상태 | 확인 필요 사유 |",
              "|---|---|---|---|---|---|---|---|"]
    for case, r, m in rows:
        why = "; ".join(r["issues"]) if r["issues"] else ""
        lines.append(f"| {case['id']} | {case['kind']} | {m['hospital']} | {m['visit_date']} | "
                     f"{m['visit_time']} | {m['need_companion']} | {m['status']} | {why} |")
    lines += ["", "## 문장 원문", ""] + [f"- **{c['id']}** {c['text'].replace(chr(10), ' / ')}"
                                          for c, _, _ in rows]

    (HERE / f"results{_suffix(args.file)}_{mode}.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    (HERE / f"results{_suffix(args.file)}_{mode}.json").write_text(json.dumps(outputs, ensure_ascii=False, indent=2),
                                              encoding="utf-8")
    print("\n".join(lines[:14 + len(FIELDS)]))
    print(f"\n저장: tests/results{_suffix(args.file)}_{mode}.md")


if __name__ == "__main__":
    main()
