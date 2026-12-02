"""안내 문구 생성: make_guide(reservation, plan, target)

reservation: read_text() 결과 + 사람 정보
    {"senior_name": "김순자", "village": "A마을", **read_text(...)}
plan: D파트 배차 결과 (docs/ai_reader.md 참고)
    {"pickup_at": "2026-11-20T08:10", "pickup_place": "A마을 마을회관 앞",
     "return_at": "2026-11-20T14:30", "driver_name": "박기사", "vehicle_no": "12가 3456",
     "driver_phone": "010-...", "guardian_waiting": True, "notes": ["휠체어 사용"]}
target: "senior"(어르신) · "guardian"(보호자) · "driver"(기사)

LLM이 있으면 LLM으로 쓰고, 결과가 검사(시각·장소 포함, 문장 길이 등)를 통과하지 못하면
틀에 맞춘 문구(템플릿)로 대신해요. 어르신에게 틀린 시각이 가는 걸 막기 위해서예요.
"""

from __future__ import annotations

import json
import re
from datetime import date, datetime
from pathlib import Path

from . import config, llm

TARGETS = ("senior", "guardian", "driver")
# 보호자 안내문 위치 문구 (D 위치 기능: 어르신이 탄 차가 운행 중일 때만 보호자 앱에 보임)
LOCATION_NOTE = "어르신이 차에 타시면 한걸음 앱에서 셔틀 위치를 볼 수 있어요."
WEEKDAYS = "월화수목금토일"
PROMPT_DIR = Path(__file__).parent / "prompts"


# ---------------------------------------------------------------- 시각·날짜를 쉬운 말로

def korean_time(hhmm: str | None) -> str | None:
    """'08:10' → '아침 8시 10분', '14:30' → '오후 2시 30분'"""
    if not hhmm:
        return None
    h, m = map(int, hhmm.split(":"))
    part = "새벽" if h < 6 else "아침" if h < 10 else "오전" if h < 12 else \
        "낮" if h == 12 else "오후" if h < 18 else "저녁"
    h12 = h if h <= 12 else h - 12
    return f"{part} {h12}시" + (f" {m}분" if m else "")


def _split_dt(value: str | None) -> tuple[date | None, str | None]:
    if not value:
        return None, None
    dt = datetime.fromisoformat(value)
    return dt.date(), dt.strftime("%H:%M")


def day_word(d: date | None, today: date) -> str | None:
    """오늘·내일·모레, 그 밖에는 '11월 20일 금요일'"""
    if d is None:
        return None
    diff = (d - today).days
    if diff in (0, 1, 2):
        return ("오늘", "내일", "모레")[diff]
    return f"{d.month}월 {d.day}일 {WEEKDAYS[d.weekday()]}요일"


def full_date(d: date | None) -> str | None:
    return f"{d.month}월 {d.day}일({WEEKDAYS[d.weekday()]})" if d else None


def _facts(res: dict, plan: dict, today: date) -> dict:
    visit_d = date.fromisoformat(res["visit_date"]) if res.get("visit_date") else None
    pick_d, pick_t = _split_dt(plan.get("pickup_at"))
    _, ret_t = _split_dt(plan.get("return_at"))
    pick_d = pick_d or visit_d
    text = res.get("source_text") or ""
    return {
        "name": res.get("senior_name", "어르신"),
        "village": res.get("village"),
        "day": day_word(pick_d, today),
        "date": full_date(visit_d),
        "pickup": korean_time(pick_t),
        "pickup_hm": pick_t,
        "place": plan.get("pickup_place"),
        "visit": korean_time(res.get("visit_time")),
        "visit_hm": res.get("visit_time"),
        "hospital": res.get("hospital"),
        "department": res.get("department"),
        "purpose": res.get("purpose") or "진료",
        "purpose_known": bool(res.get("purpose")),  # D는 민감정보라 진료 이름을 저장하지 않음
        "return": korean_time(ret_t),
        "stay_hours": res.get("stay_hours"),
        "prep": list(res.get("prep") or []),
        "need_companion": bool(res.get("need_companion")),
        "need_fasting": bool(res.get("need_fasting")),
        "sedation": bool(re.search(r"수면|마취|진정", text + (res.get("purpose") or ""))),
        "driver": plan.get("driver_name"),
        "vehicle": plan.get("vehicle_no"),
        "driver_phone": plan.get("driver_phone"),
        "guardian_waiting": bool(plan.get("guardian_waiting")),
        "plan_notes": list(plan.get("notes") or []),
        "status": res.get("status"),
        "issues": list(res.get("issues") or []),
        "center_phone": config.CENTER_PHONE,
    }


# ---------------------------------------------------------------- 템플릿 (항상 정확한 기본 문구)

_TIME_PHRASE = re.compile(r"((?:전날|오늘|당일)\s*)?(밤|저녁|아침|오전|오후|새벽)?\s*\d{1,2}\s*시(\s*\d{1,2}\s*분|\s*반)?")


def _easy_prep(p: str, day: str | None = None, prefix: bool = True) -> str:
    """준비사항을 어르신용 짧은 말로 (사실은 바꾸지 않음).
    안내를 받는 날이 진료 전날(day == '내일')이면 '전날'을 '오늘'로 바꿔 말해요."""
    if day == "내일":
        p = p.replace("전날", "오늘")
    if re.search(r"금식|굶|공복", p):
        m = _TIME_PHRASE.search(p)
        if m:
            return f"{m.group(0).strip()}부터는 아무것도 드시지 마세요."
        if "아침" in p:
            return "그날 아침은 드시지 마세요."
        return "병원 가기 전에는 아무것도 드시지 마세요."
    p = re.sub(r"\s*(입니다|합니다|하십시오|바랍니다)\.?$", "", p).rstrip(".")
    return f"꼭 지켜 주세요: {p}." if prefix else f"{p}."


def _template_senior(f: dict) -> str:
    lines = [
        f"{f['name']} 어르신, {f['day']} 병원 가는 날이에요.",
        f"{f['day']} {f['pickup']}에 {f['place']}에서 차를 타세요.",
        f"{f['hospital']}에 {f['purpose']} 받으러 가요.",
    ]
    lines += [_easy_prep(p, f["day"]) for p in f["prep"]]
    if f["need_companion"]:
        lines.append("이번에는 보호자와 함께 가셔야 해요.")
    if f["return"]:
        lines.append(f"집에는 {f['return']}쯤 돌아와요.")
    lines.append(f"궁금하면 {f['center_phone']}번으로 전화하세요.")
    return "\n".join(lines)


def _template_guardian(f: dict) -> str:
    lines = [f"[외래 동행 안내] {f['name']} 님"]
    what = f" ({f['purpose']})" if f["purpose_known"] else ""
    lines.append(f"· 진료: {f['date']} {f['visit']} {f['hospital']} {f['department'] or ''}".rstrip().replace("  ", " ")
                 + what)
    pick = f"· 탑승: {f['date']} {f['pickup']} {f['place']}"  # 문자는 언제 읽을지 몰라 날짜로
    if f["driver"]:
        pick += f" (기사 {f['driver']}" + (f", 차량 {f['vehicle']}" if f["vehicle"] else "") + ")"
    lines.append(pick)
    if f["return"]:
        lines.append(f"· 귀가: {f['return']} 도착 예정 (병원 체류 약 {f['stay_hours']:g}시간)")
    if f["prep"]:
        lines.append("· 준비사항: " + " / ".join(f["prep"]))
    if f["need_companion"]:
        lines.append("· 동행: 필요합니다. 병원 동행 또는 귀가 시 마중이 가능한지 운영센터에 알려 주세요.")
    if f["status"] == "확인 필요":
        lines.append("· 확인 필요: " + "; ".join(f["issues"]) + " → 예약 문자를 다시 확인해 주세요.")
    lines.append(f"· 셔틀 위치: {LOCATION_NOTE}")
    lines.append(f"· 문의: {config.CENTER_NAME} {f['center_phone']}")
    return "\n".join(lines)


def _template_driver(f: dict) -> str:
    """형식: "07:38 거점 이름(마을) → 병원 진료과 10:30 · 특이사항"
    ※ C 앱이 "→" 바로 앞 낱말을 승객 이름으로 읽어요. 바꾸기 전에 C에 알려 주세요.
       (tests/test_c_requests.py DriverGuideFormat이 지켜 줌)"""
    tags = []
    if f["need_companion"]:
        tags.append("동행 필요")
    if f["sedation"]:
        tags.append("수면·마취 후 귀가(거동 주의)")
    if f["guardian_waiting"]:
        tags.append("귀가 시 보호자 대기")
    if f["need_fasting"]:
        tags.append("금식 중")
    tags += f["plan_notes"]
    show_village = f["village"] and f["village"] not in (f["place"] or "")  # 탑승 장소에 이미 있으면 생략
    who = f"{f['name']}" + (f"({f['village']})" if show_village else "")
    head = f"{f['pickup_hm']} {f['place']} {who} → {f['hospital']} {f['department'] or ''} {f['visit_hm']}"
    return re.sub(r"\s+", " ", head).strip() + (" · " + ", ".join(tags) if tags else "")


_TEMPLATES = {"senior": _template_senior, "guardian": _template_guardian, "driver": _template_driver}


# ---------------------------------------------------------------- LLM 문구 + 안전 검사

def _check(target: str, text: str, f: dict) -> list[str]:
    """LLM 문구가 지켜야 할 것. 문제 목록을 돌려줌 (빈 목록이면 통과)."""
    problems = []
    hour = f["pickup"].split(" ")[1] if f["pickup"] else None  # '8시'
    if target in ("senior", "guardian"):
        if hour and hour not in text:
            problems.append(f"탑승 시각({f['pickup']}) 없음")
        if f["place"] and f["place"].split()[0] not in text:
            problems.append("탑승 장소 없음")
        if f["need_fasting"] and not re.search(r"금식|드시지|굶|공복|먹지", text):
            problems.append("금식 안내 없음")
    if target == "senior":
        lines = [l for l in text.splitlines() if l.strip()]
        if len(lines) > 9:
            problems.append("문장이 너무 많음")
        if any(len(l) > 40 for l in lines):
            problems.append("너무 긴 문장")
        if re.search(r"\d{1,2}:\d{2}", text):
            problems.append("08:10 같은 숫자 표기 사용")
    if target == "driver":
        if "\n" in text.strip() or len(text) > 120:
            problems.append("한 줄이 아님")
        if f["need_companion"] and "동행" not in text:
            problems.append("동행 필요 표시 없음")
        if f["pickup_hm"] and not text.startswith(f["pickup_hm"]):
            problems.append("탑승 시각으로 시작하지 않음")
        # C 앱이 "→" 바로 앞 낱말(괄호 뺀 것)을 이름으로 읽어요. 이 형식을 바꾸면 C에 먼저 알리기.
        head = text.split("→")[0].split()
        if "→" not in text or not head or re.sub(r"\(.*\)", "", head[-1]) != f["name"]:
            problems.append("'시각 장소 이름 → 병원' 형식이 아님")
    return problems


def _llm_guide(target: str, f: dict) -> str:
    system = (PROMPT_DIR / f"guide_{target}.md").read_text(encoding="utf-8")
    facts = {k: v for k, v in f.items() if v not in (None, [], "")}
    return llm.call_llm(system, json.dumps(facts, ensure_ascii=False), max_tokens=600).strip()


def make_guide(reservation: dict, plan: dict, target: str, today: date | None = None,
               use_llm: bool = True, return_meta: bool = False):
    """사람별 안내 문구. return_meta=True면 {"text", "source", "problems"} dict를 돌려줌."""
    if target not in TARGETS:
        raise ValueError(f"target은 {TARGETS} 중 하나: {target!r}")
    f = _facts(reservation, plan, today or date.today())
    meta = {"source": "template", "problems": []}
    text = None
    if use_llm and llm.available():
        try:
            cand = _llm_guide(target, f)
            meta["problems"] = _check(target, cand, f)
            if not meta["problems"]:
                text, meta["source"] = cand, "llm"
        except llm.LLMUnavailable as e:
            meta["problems"] = [str(e)]
    if text is None:
        text = _TEMPLATES[target](f)
    return {"text": text, **meta} if return_meta else text
