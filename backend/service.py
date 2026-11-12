"""백엔드가 하는 일 (통로).

1. 예약 통로: 글자 -> A의 read_text() -> 검증 -> reservations 에 저장
2. 운행 계획 통로: 날짜 -> 그날 예약 꺼내기 -> B의 make_plan() -> plans 에 저장

FastAPI 없이도 이 파일만으로 돌릴 수 있다 (test_flow.py 참고).
"""
import sys
import uuid
from datetime import date as _date
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "dispatch"))  # B의 폴더를 불러올 수 있게

from planner import make_plan          # noqa: E402  (B)
from travel import HOSPITAL_BY_NAME, STOPS  # noqa: E402  (B)

import fake_ai_reader                 # noqa: E402
from store import get_store, now_iso  # noqa: E402

# ★ A의 진짜 함수가 완성되면 이 한 줄만 바꾸면 된다.
#   예) sys.path.insert(0, str(ROOT / "ai_reader")); from reader import read_text as READ_TEXT
READ_TEXT = fake_ai_reader.read_text

CONFIDENCE_MIN = 0.8  # 이보다 낮으면 운영자 확인 필요


# ---------- 1. 예약 통로 ----------
def check_reservation(r, store, today=None):
    """문제가 있으면 사유 목록을 돌려준다. 빈 목록이면 '확정'."""
    today = today or _date.today()
    reasons = []
    if r.get("hospital") not in HOSPITAL_BY_NAME:
        reasons.append("등록 병원이 아니거나 병원명을 못 읽음")
    if not r.get("date"):
        reasons.append("날짜를 못 읽음")
    elif r["date"] < today.isoformat():
        reasons.append("이미 지난 날짜")
    if not r.get("time"):
        reasons.append("시간을 못 읽음")
    if r.get("pickup_stop") not in STOPS:
        reasons.append("등록되지 않은 탑승 거점")
    if r.get("confidence", 0) < CONFIDENCE_MIN:
        reasons.append(f"AI 신뢰도 낮음 ({r.get('confidence')})")
    if r.get("date"):
        for old in store.list_reservations(date=r["date"]):
            if (old.get("user_id") == r.get("user_id") and old.get("hospital") == r.get("hospital")
                    and old.get("status") != "취소" and old["reservation_id"] != r["reservation_id"]):
                reasons.append(f"같은 날 같은 병원 중복 예약 ({old['reservation_id']})")
                break
    return reasons


def add_reservation_from_text(text, user_id, pickup_stop, today=None):
    """글자 입력 -> 판독 -> 검증 -> 저장. 저장한 예약을 돌려준다."""
    store = get_store()
    result = READ_TEXT(text)
    r = {
        "reservation_id": "r" + uuid.uuid4().hex[:8],
        "user_id": user_id,
        "pickup_stop": pickup_stop,
        **result,
    }
    reasons = check_reservation(r, store, today)
    r["status"] = "확인 필요" if reasons else "확정"
    r["check_reasons"] = reasons
    r["created_at"] = now_iso()
    store.save_reservation(r)
    return r


def add_reservations(rows):
    """이미 판독된 예약 목록을 그대로 저장 (B의 가짜 데이터 넣을 때)."""
    store = get_store()
    for r in rows:
        store.save_reservation({**r, "created_at": now_iso()})
    return len(rows)


def list_reservations(date=None, status=None):
    return get_store().list_reservations(date=date, status=status)


# ---------- 2. 운행 계획 통로 ----------
def create_plan(date):
    """그날 예약으로 운행 계획을 만들고 plans/{date} 에 '승인 대기'로 저장."""
    store = get_store()
    reservations = store.list_reservations(date=date)
    plan = make_plan(reservations)  # B: '확정'만 배차, 나머지는 excluded
    doc = {
        "date": date,
        "status": "승인 대기",
        "created_at": now_iso(),
        **plan,
    }
    store.save_plan(date, doc)
    return doc


def get_plan(date):
    return get_store().get_plan(date)


def approve_plan(date, operator_id="operator"):
    store = get_store()
    if store.get_plan(date) is None:
        return None
    store.update_plan(date, {"status": "승인됨", "approved_by": operator_id, "approved_at": now_iso()})
    return store.get_plan(date)
