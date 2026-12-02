"""남용 방지 ③: 영수증의 병원·날짜가 예약과 반복해서 안 맞으면 표시

계획서: "영수증 병원·날짜가 반복해서 안 맞으면 이용 제한"

A가 하는 일 (여기)
  - after_visit()이 영수증을 확인할 때 "안 맞음"을 users/{uid}.receipt_checks 에 기록
  - 최근 ABUSE_WINDOW_DAYS일 안에 ABUSE_LIMIT번이 되면 users/{uid}.receipt_flag 를 붙임
      {"status": "이용 제한 검토", "count", "since", "reasons", "at"}
  - abuse_status(uid): 운영자 화면용 조회, clear_flag(uid): 운영자가 확인 후 풀기
D가 하는 일 (A는 D 파일을 고치지 않음 → docs/for_D_server.md)
  - receipt_flag가 있는 어르신의 새 예약은 "확인 필요"로 받기 (운영자가 보고 확정)

"안 맞음"으로 세는 것 (영수증은 또렷하게 읽혔는데 내용이 다를 때만)
  - 영수증 병원이 등록 병원이 아님 (다른 병원 진료에 셔틀을 쓴 경우)
  - 영수증 진료일·병원이 예약과 다름
  - 그날 예약이 없음
세지 않는 것 (어르신 잘못이 아닐 수 있음)
  - 사진이 흐려 진료일을 못 읽음, 신뢰도 낮음, 진료일이 미래(잘못 읽었을 가능성)

어르신의 병원 이용을 자동으로 막지는 않아요. 표시만 하고 마지막 판단은 운영자가 해요.
"""

from __future__ import annotations

from datetime import date, datetime, timedelta

from . import backend_bridge as bridge
from . import config

KEEP_CHECKS = 20  # users 문서에 남기는 최근 기록 수
FLAG_STATUS = "이용 제한 검토"


def mismatch_reason(receipt: dict, reservation: dict | None) -> str | None:
    """영수증과 예약이 '안 맞음'이면 이유, 아니면(또는 판단 불가면) None"""
    unreadable = ("진료일을 찾지 못함", "신뢰도 낮음", "진료일이 미래", "병원 이름을 찾지 못함")
    if not receipt.get("visit_date") or any(i.startswith(unreadable) for i in receipt.get("issues", [])
                                            if not i.startswith("등록 병원이 아님")):
        return None
    if not receipt.get("hospital_registered"):
        return f"등록 안 된 병원 영수증: {receipt.get('hospital')}"
    if reservation is None:
        return f"그날({receipt['visit_date']}) 예약 없음"
    if reservation.get("date") != receipt["visit_date"]:
        return f"진료일 다름: 예약 {reservation.get('date')} / 영수증 {receipt['visit_date']}"
    if reservation.get("hospital") != receipt.get("hospital"):
        return f"병원 다름: 예약 {reservation.get('hospital')} / 영수증 {receipt.get('hospital')}"
    return None


def record(user_id: str, reason: str, receipt: dict, reservation_id: str | None,
           today: date | None = None) -> dict:
    """안 맞음 1건 기록 → 기준을 넘으면 표시. 돌려주는 값: abuse_status()"""
    st = bridge.store()
    user = st.get("users", user_id)
    if user is None:  # 가입 정보가 없으면 기록할 곳이 없음
        return {"user_id": user_id, "count": 0, "limit": config.ABUSE_LIMIT, "flagged": False,
                "note": "users 문서가 없어 기록하지 못함"}
    today = today or date.today()
    checks = list(user.get("receipt_checks") or [])
    checks.append({"at": today.isoformat(), "reason": reason, "reservation_id": reservation_id,
                   "receipt_date": receipt.get("visit_date"), "receipt_hospital": receipt.get("hospital")})
    fields = {"receipt_checks": checks[-KEEP_CHECKS:]}
    recent = _recent(checks, today)
    if len(recent) >= config.ABUSE_LIMIT and not user.get("receipt_flag"):
        fields["receipt_flag"] = {"status": FLAG_STATUS, "count": len(recent), "since": recent[0]["at"],
                                  "reasons": [c["reason"] for c in recent][-5:],
                                  "at": datetime.now().isoformat(timespec="seconds")}
    st.update("users", user_id, fields)
    return abuse_status(user_id, today)


def _recent(checks: list, today: date) -> list:
    since = (today - timedelta(days=config.ABUSE_WINDOW_DAYS)).isoformat()
    return [c for c in checks if c.get("at", "") >= since]


def abuse_status(user_id: str, today: date | None = None) -> dict:
    """운영자 화면용: {"user_id", "count", "limit", "window_days", "flagged", "flag", "recent"}"""
    user = bridge.store().get("users", user_id) or {}
    recent = _recent(user.get("receipt_checks") or [], today or date.today())
    return {"user_id": user_id, "count": len(recent), "limit": config.ABUSE_LIMIT,
            "window_days": config.ABUSE_WINDOW_DAYS, "flagged": bool(user.get("receipt_flag")),
            "flag": user.get("receipt_flag"), "recent": recent}


def clear_flag(user_id: str, operator: str = "operator", note: str = "") -> dict:
    """운영자가 사정을 확인하고 표시를 풀기 (기록은 남기고, 세는 기준일을 오늘로)"""
    st = bridge.store()
    user = st.get("users", user_id)
    if user is None:
        raise LookupError(f"없는 사용자: {user_id}")
    history = list(user.get("receipt_flag_history") or [])
    if user.get("receipt_flag"):
        history.append({**user["receipt_flag"], "cleared_by": operator, "note": note,
                        "cleared_at": datetime.now().isoformat(timespec="seconds")})
    st.update("users", user_id, {"receipt_flag": None, "receipt_checks": [],
                                 "receipt_flag_history": history[-10:]})
    return abuse_status(user_id)
