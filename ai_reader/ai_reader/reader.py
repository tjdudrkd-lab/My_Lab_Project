"""판독: 예약 문자(글자) → 스키마 JSON.

입구 함수
  read_text(text) -> dict        글자를 LLM으로 해석 (키가 없으면 규칙 기반으로 대체) + 규칙 검증
  read_document(image_bytes)     임시: 고정된 가짜 JSON. 나중에 사진→글자(OCR) 후 read_text 호출로 교체

출력 스키마는 docs/ai_reader.md 참고.
"""

from __future__ import annotations

import re
from datetime import date, datetime, timedelta
from pathlib import Path

from . import config, llm

STATUS_OK = "정상"
STATUS_CHECK = "확인 필요"
WEEKDAYS = "월화수목금토일"
PROMPT_DIR = Path(__file__).parent / "prompts"

DEPARTMENTS = sorted([
    "소화기내과", "순환기내과", "심장내과", "호흡기내과", "내분비내과", "신장내과", "혈액종양내과",
    "류마티스내과", "감염내과", "내과", "가정의학과", "정형외과", "신경외과", "흉부외과", "외과",
    "안과", "이비인후과", "비뇨의학과", "비뇨기과", "피부과", "신경과", "재활의학과", "산부인과",
    "치과", "영상의학과", "정신건강의학과", "응급의학과", "통증의학과",
], key=len, reverse=True)

# 구체적인 것부터
PURPOSES = [
    "수면내시경", "대장내시경", "위내시경", "내시경", "백내장 수술", "수술 전 검사", "수술",
    "항암치료", "항암", "투석", "MRI", "CT", "초음파", "산동검사", "혈액검사", "피검사", "채혈",
    "물리치료", "재활치료", "주사", "건강검진", "정기 진료", "정기진료", "재진", "초진", "진료",
]

# ---------------------------------------------------------------- 임시 함수 (D 연결용)

_FAKE_RESULT = {
    "status": STATUS_OK,
    "confidence": 0.95,
    "issues": [],
    "notes": ["임시 함수가 돌려준 가짜 결과"],
    "hospital": "원주세브란스기독병원",
    "hospital_registered": True,
    "department": "소화기내과",
    "purpose": "수면내시경",
    "visit_date": "2026-11-20",
    "visit_time": "10:30",
    "need_companion": True,
    "need_fasting": True,
    "prep": ["전날 밤 9시 이후 금식"],
    "stay_hours": 3.0,
    "source": "stub",
    "source_text": "11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식",
}


def read_document(image_bytes: bytes, today: date | None = None, stub: bool = False) -> dict:
    """예약 문자 화면·예약 안내지 사진 → 판독 JSON (read_text와 같은 형식)

    사진 속 글자를 이미지 입력 LLM이 옮겨 적고(ocr.image_to_text), 그 글자를 read_text()로 판독해요.
    LLM 키가 없거나 사진을 못 읽으면 ocr.PhotoReadingUnavailable (메시지는 화면에 그대로 보여 줘도 됨).
    stub=True: 예전처럼 고정된 가짜 결과 (연결 시험용)
    """
    if stub:
        r = dict(_FAKE_RESULT)
        r["issues"], r["notes"], r["prep"] = [], list(r["notes"]), list(r["prep"])
        return r
    from .ocr import image_to_text  # ocr → llm만 씀, 순환 없음
    r = read_text(image_to_text(image_bytes), today=today)
    r["source"] = f"photo+{r['source']}"
    r["notes"].insert(0, "사진에서 옮겨 적은 글자로 판독 (source_text가 옮겨 적은 글자)")
    return r


# ---------------------------------------------------------------- 메인

def read_text(text: str, today: date | None = None, use_llm: bool = True) -> dict:
    """예약 문자 → 스키마 JSON.

    today: 기준 날짜 ("내일", 연도 없는 날짜 계산용). 테스트에서는 고정값을 넣어요.
    use_llm: False면 규칙 기반만 (비교 실험용)
    """
    today = today or date.today()
    text = text.strip()
    notes: list[str] = []
    result = None
    if use_llm and llm.available():
        try:
            result = _llm_parse(text, today)
        except llm.LLMUnavailable as e:
            notes.append(f"LLM 사용 못 함({e}) → 규칙 기반으로 판독")
    clean = normalize_text(text)  # 사진 판독 잡음 정리 (규칙 판독·검증용, 원문은 그대로 남김)
    if result is None:
        result = rule_parse(clean, today)
    result["notes"] = notes + result.get("notes", [])
    out = validate_rules(result, clean, today)
    out["source_text"] = text
    return out


# ---------------------------------------------------------------- LLM 판독

def _llm_parse(text: str, today: date) -> dict:
    prompt = (PROMPT_DIR / "read_text.md").read_text(encoding="utf-8").format(
        today=today.isoformat(),
        today_weekday=WEEKDAYS[today.weekday()] + "요일",
        hospitals=", ".join(config.HOSPITALS),
    )
    j = llm.call_llm_json(prompt, text)
    return {
        "hospital": j.get("hospital"),
        "department": j.get("department"),
        "purpose": j.get("purpose"),
        "visit_date": j.get("visit_date"),
        "visit_time": j.get("visit_time"),
        "need_companion": bool(j.get("need_companion")),
        "need_fasting": bool(j.get("need_fasting")),
        "prep": [str(p) for p in j.get("prep") or []],
        "stay_hours": j.get("stay_hours"),
        "confidence": float(j.get("confidence") or 0),
        "notes": [f"LLM: {u}" for u in j.get("uncertain") or []],
        "source": "llm",
    }


# ---------------------------------------------------------------- 규칙 기반 판독 (LLM 없을 때)

_WD_AFTER = re.compile(r"\s*(?:\(\s*([월화수목금토일])(?:요일)?\s*\)|([월화수목금토일])요일)")
_FULLWIDTH = str.maketrans("０１２３４５６７８９：／．－", "0123456789:/.-")


def normalize_text(text: str) -> str:
    """사진 판독에서 자주 생기는 잡음 정리: 전각 숫자, "10 : 30", 숫자 사이 알파벳 O(→0)"""
    t = text.translate(_FULLWIDTH)
    t = re.sub(r"(?<=\d)[Oo](?=[\d:])|(?<=[\d:])[Oo](?=\d)|(?<![A-Za-z])[Oo](?=\d:)", "0", t)
    t = re.sub(r"(?<=\d)\s*:\s*(?=\d)", ":", t)
    return t


# 날짜·시각 바로 앞 항목 이름 (가까운 것이 이김)
_LABEL_SKIP = r"출력|발행|인쇄|발급|생년월일|생년|출생|작성|등록일|접수일|조회"
# "예약증", "예약 안내", "예약번호"는 서류 제목·번호라 날짜 이름이 아님
_LABEL_WANT = r"예약(?!\s*(?:증|안내|번호|센터|문의|확인서|되었|하였))|진료일|진료\s*일자|내원|방문|검사일|수술일|외래일"
_LABEL_ANY = re.compile(f"(?P<skip>{_LABEL_SKIP})|(?P<want>{_LABEL_WANT})")


def label_before(text: str, pos: int, back: int = 24) -> str | None:
    """pos 앞(같은 줄, back 글자 안)의 가장 가까운 항목 이름: "skip"(출력일 등) / "want"(예약일 등) / None"""
    start = max(text.rfind("\n", 0, pos) + 1, pos - back)
    last = None
    for m in _LABEL_ANY.finditer(text, start, pos):
        last = "skip" if m.group("skip") else "want"
    return last


_P_YMD = re.compile(r"(20\d{2})\s*[.\-/년]\s*(\d{1,2})\s*[.\-/월]\s*(\d{1,2})\s*일?")
_P_YMD2 = re.compile(r"(?<![\d.])(\d{2})\.\s?(\d{1,2})\.\s?(\d{1,2})(?![\d])")  # 26.12.10
_P_MD_KO = re.compile(r"(\d{1,2})\s*월\s*(\d{1,2})\s*일")
_P_MD_SLASH = re.compile(r"(?<![\d/:])(\d{1,2})\s*/\s*(\d{1,2})(?![\d/:])")
_P_REL = re.compile(r"오늘|내일|모레|모래|글피|(이번\s*주|다음\s*주|담주)\s*([월화수목금토일])요일")

_P_TIME_KO = re.compile(
    r"(오전|오후|아침|낮|저녁|밤|새벽|AM|PM|am|pm|A\.M\.|P\.M\.)?\s*(\d{1,2})\s*시(?!간)\s*(?:(\d{1,2})\s*분|(반))?")
_P_TIME_COLON = re.compile(r"(오전|오후|아침|낮|저녁|밤|새벽|AM|PM|am|pm|A\.M\.|P\.M\.)?\s*(\d{1,2}):(\d{2})")
_KO_HOURS = {"한": 1, "두": 2, "세": 3, "네": 4, "다섯": 5, "여섯": 6, "일곱": 7, "여덟": 8,
             "아홉": 9, "열": 10, "열한": 11, "열두": 12}
_P_TIME_WORD = re.compile(
    r"(오전|오후|아침|낮|저녁|밤|새벽|AM|PM|am|pm|A\.M\.|P\.M\.)?\s*(열한|열두|다섯|여섯|일곱|여덟|아홉|열|한|두|세|네)\s*시(?!간)\s*(반)?")

_PREP_HINT = re.compile(r"금식|이후|부터|전까지|까지|굶|복용|전에")
_RANGE_AFTER = re.compile(r"\s*[~∼〜]")
_RANGE_BEFORE = re.compile(r"[~∼〜]\s*(?:오전|오후|AM|PM)?\s*$")
# 시각 바로 뒤에 이 말이 붙으면 진료 시각이 아니라 준비사항의 시각
_AFTER_PREP = re.compile(r"\s*(이후|이전|부터|까지|전까지|전에|전부터)")
_PREP_KW = re.compile(
    r"금식|굶|공복|지참|가져|가지고|챙기|복용|중단|끊|도착|오세요|오십시오|오시기|내원|준비|신분증|"
    r"약\s*봉투|장정결|관장|제거|운전하지|권장|주의|어지러")
# 표 제목줄 (낱말이 모두 항목 이름)
_TABLE_HEADER = re.compile(r"(?:(?:순서|내원장소|주요내용|진료 전 준비사항|시행예정일|비고|진료과|주치의|진료장소|진료일정"
                           r"|진료 준비사항|준비사항)\s*)+")
_COMP_POS = re.compile(
    r"보호자[^.\n]{0,10}?(동반|동행|필수|함께|같이)|혼자\s*(오시면|귀가)[^.\n]{0,6}(안|불가)")
_COMP_NEG = re.compile(r"보호자\s*(동반|동행)?\s*(불필요|필요\s*없|없이)")
_COMP_RISK = re.compile(r"수면|마취|진정|산동|수술|항암")
_FAST = re.compile(r"금식|굶|공복")
_CHANGE = re.compile(r"변경|→|->|바뀌")


def find_dates(text: str, today: date) -> list[dict]:
    """글 속 날짜를 모두 찾음. 각 항목: {date, start, weekday, error}"""
    found, taken = [], []

    def overlaps(s, e):
        return any(s < te and ts < e for ts, te in taken)

    def weekday_after(end):
        m = _WD_AFTER.match(text, end)
        return (m.group(1) or m.group(2)) if m else None

    for pat, has_year in ((_P_YMD, True), (_P_YMD2, True), (_P_MD_KO, False), (_P_MD_SLASH, False)):
        for m in pat.finditer(text):
            if overlaps(m.start(), m.end()):
                continue
            taken.append((m.start(), m.end()))
            y, mo, d = (int(m.group(1)), int(m.group(2)), int(m.group(3))) if has_year else \
                (today.year, int(m.group(1)), int(m.group(2)))
            if has_year and y < 100:  # 26.12.10 → 2026
                y += 2000
            item = {"start": m.start(), "raw": m.group(0), "weekday": weekday_after(m.end()),
                    "date": None, "error": None}
            try:
                dt = date(y, mo, d)
                if not has_year and dt < today - timedelta(days=60):
                    dt = date(y + 1, mo, d)  # 12월에 받은 "1월 5일" 같은 경우
                item["date"] = dt
            except ValueError:
                item["error"] = f"존재하지 않는 날짜: {m.group(0)}"
            found.append(item)

    for m in _P_REL.finditer(text):
        word = m.group(0)
        if word.startswith("오늘"):
            dt = today
        elif word.startswith("내일"):
            dt = today + timedelta(days=1)
        elif word.startswith(("모레", "모래")):  # 모래: 자주 나오는 오타
            dt = today + timedelta(days=2)
        elif word.startswith("글피"):
            dt = today + timedelta(days=3)
        else:
            monday = today - timedelta(days=today.weekday())
            if not m.group(1).startswith("이번"):
                monday += timedelta(days=7)
            dt = monday + timedelta(days=WEEKDAYS.index(m.group(2)))
        found.append({"start": m.start(), "raw": word, "weekday": None, "date": dt, "error": None})

    return sorted(found, key=lambda x: x["start"])


def _segments(text: str) -> list[tuple[int, str]]:
    """문장 단위로 자르기 (시작 위치, 문장)"""
    out, start = [], 0
    for m in re.finditer(r"\n|[!?※]|[.,](?=\s|$)|(?<![\d(])\.(?![\d)])|$", text):
        seg = text[start:m.start()]
        if seg.strip():
            out.append((start, seg))
        start = m.end()
    return out


def _segment_at(segs, pos):
    for s, seg in segs:
        if s <= pos < s + len(seg):
            return seg
    return ""


def find_times(text: str, skip_prep: bool = True) -> list[dict]:
    """예약 시각 후보 (skip_prep=True면 금식 시작 시각처럼 준비사항 문장에 붙은 시각은 제외)"""
    segs = _segments(text)
    out, taken = [], []
    for pat in (_P_TIME_COLON, _P_TIME_KO, _P_TIME_WORD):
        for m in pat.finditer(text):
            if any(m.start() < te and ts < m.end() for ts, te in taken):
                continue
            taken.append((m.start(), m.end()))
            if skip_prep and _AFTER_PREP.match(text, m.end()):  # "9시 이후 금식", "8시 30분까지 오세요"
                continue
            if _RANGE_AFTER.match(text, m.end()) or _RANGE_BEFORE.search(text, 0, m.start()):
                continue  # "평일 07:00~17:50" 같은 운영시간
            ap = m.group(1)
            if ap and ap.replace(".", "").upper() in ("AM", "PM"):
                ap = "오전" if ap.upper().startswith("A") else "오후"
            if pat is _P_TIME_WORD:  # "열시", "두시 반" 같은 한글 숫자
                h, mi = _KO_HOURS[m.group(2)], 30 if m.group(3) else 0
            elif pat is _P_TIME_COLON:
                h, mi = int(m.group(2)), int(m.group(3))
            else:
                h = int(m.group(2))
                mi = 30 if m.group(4) else int(m.group(3) or 0)
            note = None
            if ap in ("오후", "저녁", "밤") and h < 12:
                h += 12
            elif ap == "낮" and h <= 6:
                h += 12
            elif ap is None and 1 <= h <= 6:
                h += 12
                note = f"오전/오후 표기 없음 → '{m.group(0).strip()}'을 오후로 가정"
            if not (0 <= h <= 23 and 0 <= mi <= 59):
                continue
            out.append({"start": m.start(), "time": f"{h:02d}:{mi:02d}", "note": note})
    return sorted(out, key=lambda x: x["start"])


def match_hospital(text: str) -> tuple[str | None, bool, int]:
    """(병원 이름, 등록 병원 여부, 위치)"""
    aliases = sorted(((a, name) for name, al in config.HOSPITALS.items() for a in al),
                     key=lambda x: -len(x[0]))
    for alias, name in aliases:
        i = text.find(alias)
        if i >= 0:
            return name, True, i
    m = re.search(r"[가-힣]{2,}(?:대학교병원|대학병원|병원|의료원|의원)", text)
    if m:
        return m.group(0), False, m.start()
    return None, False, -1


def normalize_hospital(name: str | None) -> str | None:
    """등록 병원이면 정식 이름, 아니면 None"""
    if not name:
        return None
    compact = name.replace(" ", "")
    for canon, aliases in config.HOSPITALS.items():
        if compact == canon or any(compact == a.replace(" ", "") for a in aliases):
            return canon
    return None


def estimate_stay_hours(text: str) -> float:
    for kw, hours in config.STAY_HOURS:
        if kw in text:
            return hours
    return config.DEFAULT_STAY_HOURS


def rule_parse(text: str, today: date) -> dict:
    notes = ["규칙 기반 판독 (LLM 미사용)"]
    all_dates = [d for d in find_dates(text, today) if d["date"]]
    dates = [d for d in all_dates if label_before(text, d["start"]) != "skip"]
    if len(dates) < len(all_dates):
        notes.append("출력일·생년월일 같은 날짜는 예약일에서 뺌")
    wanted = [d for d in dates if label_before(text, d["start"]) == "want"]
    times = [x for x in find_times(text) if label_before(text, x["start"], back=34) != "skip"]

    # 항목 이름 없는 서로 다른 날짜가 여러 개면 (예: 인쇄 시각 + 예약일) 어느 것인지 추측하지 않고 사람에게
    ambiguous = (not wanted and not _CHANGE.search(text)
                 and len({d["date"] for d in dates}) > 1)
    if ambiguous:
        notes.append("항목 이름 없는 날짜가 여러 개라 예약일을 확실히 모름")

    chosen = None
    if dates:
        pool = wanted or dates
        chosen = pool[-1] if (_CHANGE.search(text) and len(pool) > 1) else pool[0]
        if chosen is pool[-1] and len(pool) > 1:
            notes.append("예약 변경 문자로 보고 마지막 날짜 사용")
    t = None
    if times:
        after = [x for x in times if chosen and x["start"] > chosen["start"]]
        t = (after or times)[0]
        if t["note"]:
            notes.append(t["note"])

    hospital, _, _ = match_hospital(text)
    dept = next((d for d in DEPARTMENTS if d in text), None)
    purpose = next((p for p in PURPOSES if p in text), None)
    if purpose in ("진료", "정기진료"):
        purpose = "정기 진료" if "정기" in text else "외래 진료"
    if purpose is None and dept:
        purpose = "외래 진료"

    if _COMP_NEG.search(text):
        need_comp = False
    elif _COMP_POS.search(text):
        need_comp = True
    elif m := next((x for x in _COMP_RISK.finditer(text)
                    if not re.match(r"[가-힣]*(센터|실|병동|층)", text[x.end():x.end() + 8])), None):
        need_comp = True
        notes.append(f"'{m.group(0)}' 때문에 동행 필요로 판단")
    else:
        need_comp = False

    prep = []
    for _, seg in _segments(text):
        s = re.sub(r"\s*\|\s*", " ", seg).strip(" ※-·•\t[]")  # 표 칸 기호 정리
        if not s or s.startswith(("▶", "■")) or _TABLE_HEADER.fullmatch(s):
            continue
        if _PREP_KW.search(s) and not _P_MD_KO.search(s):
            prep.append(s)

    conf = 0.85
    conf -= 0.2 * sum(x is None for x in (chosen, t, hospital))
    conf -= 0.05 * (len(notes) - 1)
    if ambiguous:
        conf = min(conf, 0.5)

    return {
        "hospital": hospital,
        "department": dept,
        "purpose": purpose,
        "visit_date": chosen["date"].isoformat() if chosen else None,
        "visit_time": t["time"] if t else None,
        "need_companion": need_comp,
        "need_fasting": bool(_FAST.search(text)),
        "prep": prep,
        "stay_hours": estimate_stay_hours(text),
        "confidence": round(max(conf, 0.0), 2),
        "notes": notes,
        "source": "rule",
    }


# ---------------------------------------------------------------- 규칙 검증 (LLM·규칙 공통)

_AFTER_VISIT_DOC = re.compile(r"진료\s*후\s*안내|진료비\s*(계산서|영수증)|처\s*방\s*전\s*\n|수납\s*영수증|약제비")


def validate_rules(r: dict, text: str, today: date) -> dict:
    issues: list[str] = []
    if _AFTER_VISIT_DOC.search(text[:120]):  # 서류 제목이 맨 위에 있음
        issues.append("예약 안내가 아니라 진료 후 서류(안내문·영수증·처방전) → 영수증 판독으로 보내 주세요")

    # 1) 등록 병원
    canon = normalize_hospital(r.get("hospital"))
    if canon:
        r["hospital"], r["hospital_registered"] = canon, True
    else:
        r["hospital_registered"] = False
        issues.append(f"등록 병원이 아님: {r['hospital']}" if r.get("hospital")
                      else "병원 이름을 찾지 못함")

    # 2) 날짜
    text_dates = find_dates(text, today)
    for d in text_dates:
        if d["error"]:
            issues.append(d["error"])
    vd = None
    if r.get("visit_date"):
        try:
            vd = date.fromisoformat(str(r["visit_date"]))
        except ValueError:
            issues.append(f"날짜 형식 오류: {r['visit_date']}")
            r["visit_date"] = None
    if vd:
        if vd < today:
            issues.append(f"지난 날짜: {vd.isoformat()}")
        elif vd > today + timedelta(days=31 * config.MAX_MONTHS_AHEAD):
            issues.append(f"너무 먼 날짜: {vd.isoformat()}")
        for d in text_dates:
            if d["date"] == vd and d["weekday"] and WEEKDAYS[vd.weekday()] != d["weekday"]:
                issues.append(f"요일 불일치: {d['raw']}({d['weekday']})인데 실제는 "
                              f"{WEEKDAYS[vd.weekday()]}요일")
        closed = config.closed_day(vd)
        if closed:
            issues.append(f"병원 쉬는 날: {vd.isoformat()} {closed}")
    elif not any(d["error"] for d in text_dates):
        issues.append("예약 날짜를 찾지 못함")

    # 3) 시각
    vt = r.get("visit_time")
    if vt:
        if not re.fullmatch(r"\d{2}:\d{2}", str(vt)):
            issues.append(f"시각 형식 오류: {vt}")
            r["visit_time"] = None
        elif not (config.CLINIC_OPEN <= vt <= config.CLINIC_CLOSE):
            issues.append(f"외래 시간 밖의 시각: {vt}")
    else:
        issues.append("예약 시각을 찾지 못함")

    # 4) 체류 시간 보정
    try:
        r["stay_hours"] = float(r.get("stay_hours"))
        if not 0.5 <= r["stay_hours"] <= 12:
            raise ValueError
    except (TypeError, ValueError):
        r["stay_hours"] = estimate_stay_hours(text)

    # 5) 신뢰도
    conf = float(r.get("confidence") or 0)
    if conf < config.MIN_CONFIDENCE:
        issues.append(f"신뢰도 낮음 ({conf:.2f})")

    r["confidence"] = round(conf, 2)
    r["issues"] = issues
    r["status"] = STATUS_CHECK if issues else STATUS_OK
    r["source_text"] = text
    r.setdefault("notes", [])
    r.setdefault("prep", [])

    order = ["status", "confidence", "issues", "notes", "hospital", "hospital_registered",
             "department", "purpose", "visit_date", "visit_time", "need_companion",
             "need_fasting", "prep", "stay_hours", "source", "source_text"]
    return {k: r.get(k) for k in order}
