"""A의 read_text()가 완성되기 전까지 쓰는 임시 판독기.

LLM 없이 간단한 규칙(글자 찾기)으로만 읽는다. 결과 모양은 shared/schema.json 과 같다.
A의 진짜 함수가 완성되면 service.py 의 READ_TEXT 한 줄만 바꾸면 된다.

진료과와 서류 원문은 돌려주지 않는다 (계획서: 민감정보 저장 안 함).
"""
import re
from datetime import date as _date

# 병원 이름 (B의 dispatch/data/hospitals.json 과 같은 이름) 과 줄임말
HOSPITAL_ALIASES = {
    "강릉아산병원": ["강릉아산", "아산병원"],
    "원주세브란스기독병원": ["원주세브란스", "세브란스"],
    "한림대학교춘천성심병원": ["춘천성심", "한림대", "성심병원"],
    "강원대학교병원": ["강원대병원", "강원대학교병원", "강원대"],
}

PREP_KEYWORDS = ["금식", "채혈", "보호자", "운전 금지", "운전금지", "지참", "물 마시"]


def _find_hospital(text):
    for name, aliases in HOSPITAL_ALIASES.items():
        if name in text or any(a in text for a in aliases):
            return name
    return None


def _find_date(text, today):
    m = re.search(r"(20\d\d)[-./](\d{1,2})[-./](\d{1,2})", text)
    if m:
        y, mo, d = map(int, m.groups())
    else:
        m = re.search(r"(\d{1,2})\s*월\s*(\d{1,2})\s*일", text) or re.search(r"\b(\d{1,2})/(\d{1,2})\b", text)
        if not m:
            return None
        mo, d = map(int, m.groups())
        y = today.year
        try:
            if _date(y, mo, d) < today:  # 이미 지난 날짜면 내년으로 본다
                y += 1
        except ValueError:
            return None
    try:
        return _date(y, mo, d).isoformat()
    except ValueError:
        return None


def _find_time(text):
    m = re.search(r"(\d{1,2}):(\d{2})", text)
    if m:
        h, mi = int(m.group(1)), int(m.group(2))
    else:
        m = re.search(r"(오전|오후)?\s*(\d{1,2})\s*시\s*(반|(\d{1,2})\s*분)?", text)
        if not m:
            return None
        h = int(m.group(2))
        mi = 30 if m.group(3) == "반" else int(m.group(4) or 0)
        if m.group(1) == "오후" and h < 12:
            h += 12
        elif m.group(1) is None and 1 <= h <= 6:  # "2시" 처럼 오전/오후가 없으면 오후로 본다
            h += 12
    if not (0 <= h <= 23 and 0 <= mi <= 59):
        return None
    return f"{h:02d}:{mi:02d}"


def _find_prep(text):
    sentences = re.split(r"[.\n,·]", text)
    return [s.strip() for s in sentences if any(k in s for k in PREP_KEYWORDS) and s.strip()]


def _stay_hours(text):
    if "수면" in text or "내시경" in text:
        return 3.0
    if "채혈" in text:
        return 2.5
    if "CT" in text.upper() or "MRI" in text.upper():
        return 2.0
    if "처방" in text:
        return 1.0
    return 1.5


def read_text(text: str, today=None) -> dict:
    today = today or _date.today()
    hospital = _find_hospital(text)
    date = _find_date(text, today)
    time = _find_time(text)

    found = sum(x is not None for x in (hospital, date, time))
    confidence = round(0.95 - 0.3 * (3 - found), 2)

    return {
        "hospital": hospital,
        "date": date,
        "time": time,
        "doc_type": "검사 안내문" if "안내" in text or "검사" in text else "예약증",
        "prep": _find_prep(text),
        "need_companion": "보호자" in text or "수면" in text,
        "stay_hours": _stay_hours(text),
        "confidence": max(confidence, 0.0),
    }
