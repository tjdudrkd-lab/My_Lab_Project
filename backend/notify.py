"""안내문 발송: send_notification(note) -> {"ok": bool, "detail": str, ...}

A(재서)의 AI 운영 매니저가 운영자 승인 때 이 함수를 불러요 (ai_reader/backend_bridge.py 의 sender()).
결과는 A가 notifications 문서에 기록해요: ok=True → sent=True, send_status="보냄" / ok=False → "실패".

지금 발송 방식: 앱 알림함
  - 받을 사람을 정해서 notifications 문서가 앱 화면에 보이게 하는 것.
    앱(C)은 send_status 가 "보냄"(또는 없는 것: 탑승알림·변경안내)만 보여 줌.
  - 어르신(senior): 예약한 어르신 본인
  - 보호자(guardian): 그 어르신과 연결이 '활성'인 보호자 전원. 없으면 실패
    → 운영센터가 전화로 안내해야 한다는 뜻 (운영자 화면에 '실패'로 보임)
  - 기사(driver): 그 어르신의 가는 편 차량을 맡은 기사 계정. 없으면 실패

휴대폰 푸시(FCM)·문자는 아직 없음. 붙일 때는 이 함수 안에서 recipients 에게 보내면 됨
(앱이 users/{uid}.fcm_tokens 를 저장하도록 C와 맞춘 뒤).
"""
from store import get_store


def _guardians(store, elder_id):
    return [l["guardian_id"] for l in store.find("links", elder_id=elder_id) if l.get("status") == "active"]


def _vehicle_of(store, date, reservation_id):
    plan = store.get("plans", date) or {}
    for t in plan.get("trips", []):
        if t.get("direction") != "가는편":
            continue
        for s in t.get("stops", []):
            if any(rd.get("reservation_id") == reservation_id for rd in s.get("riders", [])):
                return t.get("vehicle")
    return None


def _drivers(store, vehicle):
    if not vehicle:
        return []
    return [u["uid"] for u in store.find("users", vehicle=vehicle)
            if (u.get("roles") or {}).get("driver") == "approved"]


def send_notification(note: dict) -> dict:
    store = get_store()
    target = note.get("target")
    elder_id = note.get("target_user_id")
    if not note.get("message"):
        return {"ok": False, "channel": "app", "recipients": [], "detail": "보낼 문구가 비어 있어요"}

    if target == "senior":
        recipients = [elder_id] if elder_id else []
        why_none = "어르신 정보가 없어요"
    elif target == "guardian":
        recipients = _guardians(store, elder_id)
        why_none = "연결된 보호자가 없어요 (운영센터에서 전화로 안내해 주세요)"
    elif target == "driver":
        vehicle = _vehicle_of(store, note.get("date"), note.get("reservation_id"))
        recipients = _drivers(store, vehicle)
        why_none = f"{vehicle or '배정된 차량'} 기사 계정이 없어요 (운행표로 전달해 주세요)"
    else:
        return {"ok": False, "channel": "app", "recipients": [], "detail": f"알 수 없는 대상: {target}"}

    if not recipients:
        return {"ok": False, "channel": "app", "recipients": [], "detail": why_none}
    return {"ok": True, "channel": "app", "recipients": recipients,
            "detail": f"앱 알림함 {len(recipients)}명"}
