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

+ 휴대폰 푸시(FCM): 받는 사람이 앱에서 알림을 허락해 기기 토큰을 등록했으면(push_tokens) 같이 보냄.
  - 앱(C)이 로그인 뒤 POST /push-tokens {"token": "...", "platform": "web|android|ios"} 로 등록
  - Firebase 열쇠(serviceAccountKey.json)로 켰을 때만 실제 발송. 연습 모드(로컬 파일)는 건너뜀
  - 푸시가 안 가도 앱 알림함 발송은 성공으로 침 (푸시는 덤)
  - 없어진 토큰(앱 삭제 등)은 FCM 이 알려 주면 바로 지움
문자(SMS)는 아직 없음.
"""
import hashlib

from store import get_store, now_iso

COL = "push_tokens"


# ---------- 휴대폰 푸시 (FCM) ----------
def _token_id(token):
    return hashlib.sha256(token.encode()).hexdigest()[:24]


def register_token(user, token, platform="web"):
    token = (token or "").strip()
    if len(token) < 20:
        raise ValueError("기기 토큰이 비어 있거나 너무 짧아요")
    get_store().put(COL, _token_id(token), {"uid": user["uid"], "token": token,
                                            "platform": platform or "web", "updated_at": now_iso()})
    return {"ok": True}


def unregister_token(user, token):
    tid = _token_id((token or "").strip())
    doc = get_store().get(COL, tid)
    if doc and doc.get("uid") == user["uid"]:
        get_store().delete(COL, tid)
    return {"ok": True}


def _fcm_send(tokens, title, body, data):
    """진짜 FCM 발송 → 토큰마다 (성공 여부, 지워야 하는 토큰인지). 시험에서는 이 함수를 바꿔 끼움."""
    from firebase_admin import messaging

    msg = messaging.MulticastMessage(tokens=tokens, notification=messaging.Notification(title=title, body=body),
                                     data={k: str(v) for k, v in (data or {}).items()})
    res = messaging.send_each_for_multicast(msg)
    gone = (messaging.UnregisteredError, messaging.SenderIdMismatchError)
    return [(r.success, isinstance(r.exception, gone)) for r in res.responses]


def push(uids, body, title="한걸음", data=None):
    """uids 의 기기로 푸시. → (보낸 기기 수, 설명). 실패해도 예외를 내지 않음."""
    store = get_store()
    docs = [d for uid in dict.fromkeys(uids) for d in store.find(COL, uid=uid)]
    if not docs:
        return 0, "푸시 등록 기기 없음"
    if getattr(store, "kind", "") != "firestore" and _fcm_send is _REAL_SEND:
        return 0, "연습 모드라 푸시는 건너뜀"
    try:
        results = _fcm_send([d["token"] for d in docs], title, body, data)
    except Exception as e:  # 인터넷·열쇠 문제 등
        return 0, f"푸시 실패: {e}"
    sent = 0
    for d, (ok, gone) in zip(docs, results):
        sent += bool(ok)
        if gone:
            store.delete(COL, _token_id(d["token"]))
    return sent, f"휴대폰 푸시 {sent}대"


_REAL_SEND = _fcm_send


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
    pushed, push_detail = push(recipients, note["message"],
                               data={"reservation_id": note.get("reservation_id", ""), "type": note.get("type", "")})
    return {"ok": True, "channel": "app+push" if pushed else "app", "recipients": recipients,
            "pushed": pushed, "detail": f"앱 알림함 {len(recipients)}명 · {push_detail}"}
