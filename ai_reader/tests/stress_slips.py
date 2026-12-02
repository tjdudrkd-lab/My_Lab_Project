"""세브란스 예약증 변형 시험: 양식·표기를 바꿔 가며 수백 장을 만들어 read_text가 다 읽는지 봐요.

실제 예약증 양식을 그대로 베낀 게 아니라, 예약증에 흔히 들어가는 요소를 조합한 가상 문서예요.
(환자번호·생년월일·출력일시 같은 방해 숫자, 다양한 날짜·시각 표기, 한 줄/여러 줄/표 양식)

  python tests/stress_slips.py            # 300장, 결과 → tests/results_stress_slips.md
  python tests/stress_slips.py -n 1000 --seed 7

채점
  - 맞음: 날짜·시각을 맞게 읽고 "정상"
  - 안전한 실패: 못 읽었지만 "확인 필요"로 넘김 (운영자가 확인)
  - 위험한 실패: 틀린 날짜·시각인데 "정상"  ← 0이어야 함
  ("이름 없는 인쇄 시각"처럼 사람도 헷갈릴 만한 건 "확인 필요"로 넘기면 안전한 실패로 셈)
"""

from __future__ import annotations

import argparse
import random
import sys
from collections import Counter, defaultdict
from datetime import date, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from ai_reader import read_text  # noqa: E402
from ai_reader.config import closed_day  # noqa: E402

TODAY = date(2026, 12, 2)
WD = "월화수목금토일"
WD_EN = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

HOSPITALS = {
    "정식": "원주세브란스기독병원",
    "대학 포함": "연세대학교 원주세브란스기독병원",
    "줄임": "원주세브란스",
    "띄어쓰기": "원주 세브란스 기독병원",
    "영문 병기": "연세대학교 원주세브란스기독병원 Wonju Severance Christian Hospital",
}
DEPTS = ["소화기내과", "순환기내과", "내분비내과", "신경과", "정형외과", "안과", "비뇨의학과", "재활의학과", "이비인후과"]


def fmt_date(d: date, style: str) -> str:
    return {
        "2026.12.10": f"{d.year}.{d.month:02d}.{d.day:02d}",
        "2026.12.10.": f"{d.year}. {d.month}. {d.day}.",
        "2026-12-10": d.isoformat(),
        "2026/12/10": f"{d.year}/{d.month:02d}/{d.day:02d}",
        "2026년 12월 10일": f"{d.year}년 {d.month}월 {d.day}일",
        "12월 10일": f"{d.month}월 {d.day}일",
        "12/10": f"{d.month}/{d.day}",
        "26.12.10": f"{d.year % 100:02d}.{d.month:02d}.{d.day:02d}",
    }[style]


def fmt_weekday(d: date, style: str) -> str:
    return {"없음": "", "(수)": f"({WD[d.weekday()]})", " 수요일": f" {WD[d.weekday()]}요일",
            "(WED)": f"({WD_EN[d.weekday()]})"}[style]


def fmt_time(h: int, m: int, style: str) -> str:
    h12 = h if h <= 12 else h - 12
    ap = "오전" if h < 12 else "오후"
    mm = f" {m}분" if m else ""
    return {
        "10:30": f"{h:02d}:{m:02d}",
        "오전 10:30": f"{ap} {h12}:{m:02d}",
        "오전 10시 30분": f"{ap} {h12}시{mm}",
        "10시30분": f"{h}시{m:02d}분" if m else f"{h}시",
        "AM 10:30": f"{'AM' if h < 12 else 'PM'} {h12:02d}:{m:02d}",
    }[style]


def noise(text: str, style: str, rng: random.Random) -> str:
    if style == "없음":
        return text
    if style == "콜론 띄어 씀":       # 사진 판독에서 흔함: 10 : 30
        return text.replace(":", " : ")
    if style == "O를 0 대신":         # 숫자 0을 알파벳 O로 잘못 읽음
        return text.replace("0:", "O:", 1)
    if style == "줄 사이 빈 줄":
        return text.replace("\n", "\n\n")
    return text


def make_slip(rng: random.Random) -> tuple[str, dict, dict]:
    # 정답: 오늘 이후 평일, 외래 시간
    while True:
        d = TODAY + timedelta(days=rng.randint(1, 120))
        if not closed_day(d):
            break
    h, m = rng.randint(8, 16), rng.choice([0, 10, 20, 30, 40, 50])
    dims = {
        "양식": rng.choice(["예약증 여러 줄", "예약증 한 줄", "표(|)", "문자"]),
        "병원": rng.choice(list(HOSPITALS)),
        "날짜": rng.choice(["2026.12.10", "2026.12.10.", "2026-12-10", "2026/12/10", "2026년 12월 10일",
                           "12월 10일", "12/10", "26.12.10"]),
        "요일": rng.choice(["없음", "(수)", " 수요일", "(WED)"]),
        "시각": rng.choice(["10:30", "오전 10:30", "오전 10시 30분", "10시30분", "AM 10:30"]),
        "항목 이름": rng.choice(["예약일시", "진료예약일", "날짜·시간 따로", "내원일시"]),
        "방해 숫자": rng.choice(["없음", "환자번호", "생년월일", "출력일시", "모두", "이름 없는 인쇄 시각"]),
        "잡음": rng.choice(["없음", "없음", "콜론 띄어 씀", "O를 0 대신", "줄 사이 빈 줄"]),
    }
    hosp, dept = HOSPITALS[dims["병원"]], rng.choice(DEPTS)
    ds = fmt_date(d, dims["날짜"]) + fmt_weekday(d, dims["요일"])
    ts = fmt_time(h, m, dims["시각"])

    if dims["항목 이름"] == "날짜·시간 따로":
        when = [f"예약일자: {ds}", f"예약시간: {ts}"]
    else:
        when = [f"{dims['항목 이름']}: {ds} {ts}"]

    extra = []
    if dims["방해 숫자"] in ("환자번호", "모두"):
        extra.append(f"환자번호: {rng.randint(10000000, 99999999)}")
    if dims["방해 숫자"] in ("생년월일", "모두"):
        extra.append(f"생년월일: {rng.randint(1935, 1958)}.{rng.randint(1, 12):02d}.{rng.randint(1, 28):02d}")
    if dims["방해 숫자"] in ("출력일시", "모두"):
        extra.append(f"출력일시: {TODAY.isoformat()} {rng.randint(9, 16):02d}:{rng.randint(0, 59):02d}")

    if dims["방해 숫자"] == "이름 없는 인쇄 시각":  # 맨 위에 항목 이름 없이 찍힌 인쇄 시각 (실제 예약증에 흔함)
        extra.append(f"{TODAY.isoformat()} {rng.randint(9, 16):02d}:{rng.randint(0, 59):02d}:{rng.randint(0, 59):02d}")
    body = [f"성명: 김*자", *extra, f"진료과: {dept}", f"진료의: 이*수 교수", *when,
            "접수: 본관 1층 외래 접수처", "예약 시간 30분 전까지 오세요", "문의 033-000-0000"]
    style = dims["양식"]
    if style == "예약증 여러 줄":
        text = f"{hosp}\n진료 예약증\n" + "\n".join(body)
    elif style == "예약증 한 줄":
        text = f"{hosp} 진료 예약증 " + " ".join(body)
    elif style == "표(|)":
        text = f"{hosp} 진료 예약증\n" + "\n".join("| " + b.replace(": ", " | ") + " |" for b in body)
    else:
        text = f"[Web발신] [{hosp}] 김*자님 " + " ".join(w.split(": ", 1)[1] for w in when) + \
               f" {dept} 진료 예약되었습니다. 예약 시간 30분 전까지 오세요."
    text = noise(text, dims["잡음"], rng)
    return text, {"visit_date": d.isoformat(), "visit_time": f"{h:02d}:{m:02d}"}, dims


def judge(r: dict, truth: dict) -> str:
    right = r["visit_date"] == truth["visit_date"] and r["visit_time"] == truth["visit_time"] \
        and r["hospital_registered"]
    if r["status"] == "정상":
        return "맞음" if right else "위험한 실패"
    return "안전한 실패"


def run(n: int, seed: int):
    rng = random.Random(seed)
    rows = []
    for i in range(n):
        text, truth, dims = make_slip(rng)
        r = read_text(text, today=TODAY, use_llm=False)
        rows.append({"id": i, "text": text, "truth": truth, "dims": dims, "result": judge(r, truth),
                     "got": {k: r[k] for k in ("visit_date", "visit_time", "hospital", "status")},
                     "issues": r["issues"]})
    return rows


def report(rows: list) -> str:
    total = Counter(r["result"] for r in rows)
    n = len(rows)
    out = [f"# 세브란스 예약증 변형 시험 (규칙 기반, {n}장)", "",
           f"맞음 {total['맞음']} ({total['맞음'] / n:.0%}) · 안전한 실패(확인 필요) {total['안전한 실패']} "
           f"({total['안전한 실패'] / n:.0%}) · **위험한 실패 {total['위험한 실패']}**", "",
           "## 요소별 맞음 비율 (낮은 것부터 보면 약한 곳이 보여요)", "",
           "| 요소 | 값 | 장수 | 맞음 | 위험한 실패 |", "|---|---|---|---|---|"]
    by = defaultdict(lambda: Counter())
    for r in rows:
        for k, v in r["dims"].items():
            by[(k, v)][r["result"]] += 1
            by[(k, v)]["n"] += 1
    for (k, v), c in sorted(by.items(), key=lambda x: (x[0][0], x[1]["맞음"] / x[1]["n"])):
        out.append(f"| {k} | {v} | {c['n']} | {c['맞음'] / c['n']:.0%} | {c['위험한 실패'] or ''} |")
    bad = [r for r in rows if r["result"] != "맞음"]
    out += ["", f"## 틀린 예시 (최대 15개 / 전체 {len(bad)}개)", ""]
    for r in bad[:15]:
        out += [f"**#{r['id']} {r['result']}** 정답 {r['truth']['visit_date']} {r['truth']['visit_time']} · "
                f"읽음 {r['got']['visit_date']} {r['got']['visit_time']} {r['got']['hospital']} · "
                f"{'; '.join(r['issues'])}", "", "```", r["text"], "```", ""]
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-n", type=int, default=300)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out", default=str(Path(__file__).parent / "results_stress_slips.md"))
    a = ap.parse_args()
    rows = run(a.n, a.seed)
    md = report(rows)
    Path(a.out).write_text(md + "\n", encoding="utf-8")
    print("\n".join(md.splitlines()[:3]))
    print("저장:", a.out)


if __name__ == "__main__":
    main()
