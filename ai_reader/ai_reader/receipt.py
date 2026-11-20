"""영수증·처방전 판독: read_receipt(text) -> dict

1주차 read_text()의 부품(날짜·시각·병원 찾기, LLM 호출, 규칙 검증 방식)을 그대로 응용했어요.
가장 중요한 건 "이번 진료일"과 "다음 예약일"을 구분하는 것이에요.

출력
{
  "status": "정상" | "확인 필요", "confidence", "issues", "notes",
  "doc_type": "영수증" | "처방전" | "예약 안내" | "기타",
  "hospital", "hospital_registered", "department",
  "visit_date",                                       # 이번에 진료받은 날
  "done_time",                                        # 수납·발행 시각 = 진료 끝난 시각 (B confirm_return용)
  "next_visit_date", "next_visit_time",               # 다음 예약 (없으면 null)
  "next_department", "next_purpose",
  "source", "source_text"
}
"""

from __future__ import annotations

import re
from datetime import date

from . import config, llm
from .reader import (DEPARTMENTS, PROMPT_DIR, PURPOSES, STATUS_CHECK, STATUS_OK, WEEKDAYS, _segments,
                     find_dates, find_times, match_hospital, normalize_hospital)

# 날짜 앞에 붙는 말로 어떤 날짜인지 구분
_NEXT_KW = re.compile(r"다음|재진|예약|차기|내원\s*예정|외래\s*예정|오실\s*날|오세요")
_DONE_KW = re.compile(r"수납|발행|출력|발급|영수|계산|진료\s*종료")
_VISIT_KW = re.compile(r"진료\s*일|진료\s*일자|진료\s*기간|수납|발행|처방\s*일|교부|조제|영수\s*일|일\s*자")


def read_receipt(text: str, today: date | None = None, use_llm: bool = True) -> dict:
    today = today or date.today()
    text = text.strip()
    notes, result = [], None
    if use_llm and llm.available():
        try:
            result = _llm_parse(text, today)
        except llm.LLMUnavailable as e:
            notes.append(f"LLM 사용 못 함({e}) → 규칙 기반으로 판독")
    if result is None:
        result = rule_parse_receipt(text, today)
    result["notes"] = notes + result.get("notes", [])
    return validate_receipt(result, text, today)


# ---------------------------------------------------------------- LLM

def _llm_parse(text: str, today: date) -> dict:
    prompt = (PROMPT_DIR / "read_receipt.md").read_text(encoding="utf-8").format(
        today=today.isoformat(), today_weekday=WEEKDAYS[today.weekday()] + "요일",
        hospitals=", ".join(config.HOSPITALS))
    j = llm.call_llm_json(prompt, text)
    keys = ("doc_type", "hospital", "department", "visit_date", "done_time", "next_visit_date", "next_visit_time",
            "next_department", "next_purpose")
    out = {k: j.get(k) for k in keys}
    out.update(confidence=float(j.get("confidence") or 0),
               notes=[f"LLM: {u}" for u in j.get("uncertain") or []], source="llm")
    return out


# ---------------------------------------------------------------- 규칙 기반

def _line_of(text: str, pos: int) -> str:
    start = text.rfind("\n", 0, pos) + 1
    end = text.find("\n", pos)
    return text[start:end if end >= 0 else len(text)]


_CLAUSE_SEP = re.compile(r"\n|[.,!?](?=\s|$)")  # 2026.11.19 같은 날짜 속 점은 문장 끝으로 안 봄


def _clause(text: str, pos: int) -> tuple[int, str]:
    """pos가 들어 있는 문장(줄)의 (시작 위치, 내용)"""
    start = 0
    for m in _CLAUSE_SEP.finditer(text):
        if m.start() >= pos:
            return start, text[start:m.start()]
        start = m.end()
    return start, text[start:]


def classify_dates(text: str, today: date) -> list[dict]:
    """각 날짜에 kind = "visit" | "next" | None 을 붙여 돌려줌.
    날짜 바로 앞(같은 문장 안)의 말을 먼저 보고, 없으면 문장 전체를 봐요."""
    out = []
    for d in find_dates(text, today):
        c_start, clause = _clause(text, d["start"])
        before = text[max(c_start, d["start"] - 14):d["start"]]
        if _NEXT_KW.search(before):
            d["kind"] = "next"
        elif _VISIT_KW.search(before) or d["raw"].startswith("오늘"):
            d["kind"] = "visit"
        elif _NEXT_KW.search(clause):
            d["kind"] = "next"
        elif _VISIT_KW.search(clause):
            d["kind"] = "visit"
        else:
            d["kind"] = None
        out.append(d)
    return out


def rule_parse_receipt(text: str, today: date) -> dict:
    notes = ["규칙 기반 판독 (LLM 미사용)"]
    dates = [d for d in classify_dates(text, today) if d["date"]]

    visit = next((d for d in dates if d["kind"] == "visit"), None)
    nxt = next((d for d in dates if d["kind"] == "next"), None)
    if visit is None:  # 표시가 없으면 오늘 이전의 날짜를 진료일로
        visit = next((d for d in dates if d["kind"] is None and d["date"] <= today), None)
        if visit:
            notes.append(f"'{visit['raw']}'을 진료일로 추정")
    if nxt is None:
        nxt = next((d for d in dates if d["kind"] is None and d is not visit and d["date"] > today), None)
        if nxt:
            notes.append(f"'{nxt['raw']}'을 다음 예약일로 추정")

    next_time, next_line = None, ""
    if nxt:
        next_line = _line_of(text, nxt["start"])
        line_start = text.rfind("\n", 0, nxt["start"]) + 1
        cands = [t for t in find_times(text)
                 if t["start"] > nxt["start"] and t["start"] < line_start + len(next_line) + 40]
        if cands:
            next_time = cands[0]["time"]
            if cands[0]["note"]:
                notes.append(cands[0]["note"])

    # 수납·발행 시각 (다음 예약 줄의 시각은 제외)
    done_time = None
    next_span = (text.rfind("\n", 0, nxt["start"]) + 1, nxt["start"] + len(next_line) + 40) if nxt else (-1, -1)
    visit_line = _line_of(text, visit["start"]) if visit else None
    for t in find_times(text):
        if next_span[0] <= t["start"] < next_span[1]:
            continue
        if _DONE_KW.search(_clause(text, t["start"])[1]) or _line_of(text, t["start"]) == visit_line:
            done_time = t["time"]
            break

    doc_type = "처방전" if "처방전" in text else \
        "영수증" if re.search(r"영수증|계산서|수납", text) else \
        "예약 안내" if re.search(r"예약\s*(안내|증|확인)", text) else "기타"

    hospital, _, _ = match_hospital(text)
    head = text[:nxt["start"]] if nxt else text
    dept = next((d for d in DEPARTMENTS if d in head), None) or next((d for d in DEPARTMENTS if d in text), None)
    next_dept = next((d for d in DEPARTMENTS if d in next_line), None) or dept
    next_purpose = next((p for p in PURPOSES if p in next_line), None)
    if next_purpose in (None, "진료", "재진", "정기진료"):
        next_purpose = "외래 진료" if nxt else None

    conf = 0.85 - 0.2 * sum(x is None for x in (hospital, visit)) - 0.05 * (len(notes) - 1)
    return {
        "doc_type": doc_type, "hospital": hospital, "department": dept,
        "visit_date": visit["date"].isoformat() if visit else None,
        "done_time": done_time,
        "next_visit_date": nxt["date"].isoformat() if nxt else None,
        "next_visit_time": next_time,
        "next_department": next_dept if nxt else None,
        "next_purpose": next_purpose,
        "confidence": round(max(conf, 0.0), 2), "notes": notes, "source": "rule",
    }


# ---------------------------------------------------------------- 규칙 검증

def validate_receipt(r: dict, text: str, today: date) -> dict:
    issues = []

    canon = normalize_hospital(r.get("hospital"))
    if canon:
        r["hospital"], r["hospital_registered"] = canon, True
    else:
        r["hospital_registered"] = False
        issues.append(f"등록 병원이 아님: {r['hospital']}" if r.get("hospital") else "병원 이름을 찾지 못함")

    text_dates = find_dates(text, today)
    issues += [d["error"] for d in text_dates if d["error"]]

    def parse(key):
        try:
            return date.fromisoformat(r[key]) if r.get(key) else None
        except ValueError:
            issues.append(f"{key} 형식 오류: {r[key]}")
            r[key] = None
            return None

    vd, nd = parse("visit_date"), parse("next_visit_date")
    if vd is None:
        issues.append("진료일을 찾지 못함")
    elif vd > today:
        issues.append(f"진료일이 미래: {vd.isoformat()}")

    dt = r.get("done_time")
    if dt and not re.fullmatch(r"\d{2}:\d{2}", str(dt)):
        r["notes"] = r.get("notes", []) + [f"수납 시각 형식 오류로 버림: {dt}"]
        r["done_time"] = None

    if nd:
        if vd and nd <= vd:
            issues.append(f"다음 예약일({nd.isoformat()})이 진료일보다 빠름")
        elif nd < today:
            issues.append(f"다음 예약일이 지난 날짜: {nd.isoformat()}")
        for d in text_dates:
            if d["date"] == nd and d["weekday"] and WEEKDAYS[nd.weekday()] != d["weekday"]:
                issues.append(f"요일 불일치: {d['raw']}({d['weekday']})인데 실제는 {WEEKDAYS[nd.weekday()]}요일")
        t = r.get("next_visit_time")
        if not t:
            issues.append("다음 예약 시각이 없음 (병원에 확인 필요)")
        elif not re.fullmatch(r"\d{2}:\d{2}", str(t)):
            issues.append(f"다음 예약 시각 형식 오류: {t}")
            r["next_visit_time"] = None
        elif not (config.CLINIC_OPEN <= t <= config.CLINIC_CLOSE):
            issues.append(f"외래 시간 밖의 시각: {t}")
    else:
        r["next_visit_time"] = r["next_department"] = r["next_purpose"] = None

    conf = float(r.get("confidence") or 0)
    if conf < config.MIN_CONFIDENCE:
        issues.append(f"신뢰도 낮음 ({conf:.2f})")

    r.update(confidence=round(conf, 2), issues=issues, source_text=text,
             status=STATUS_CHECK if issues else STATUS_OK)
    order = ["status", "confidence", "issues", "notes", "doc_type", "hospital", "hospital_registered",
             "department", "visit_date", "done_time", "next_visit_date", "next_visit_time", "next_department",
             "next_purpose", "source", "source_text"]
    return {k: r.get(k) for k in order}
