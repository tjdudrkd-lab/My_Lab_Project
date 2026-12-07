"""운영자 도구 (C 작성): 운행별 선택 승인 · 안내문 고치기 · 운영자 메모.

- 선택 승인: 운행(차·편)마다 따로 승인. 다 승인되면 기존 '계획 승인'(service.approve_plan)과 같아짐.
  승인 기록은 계획 문서를 건드리지 않고 trip_approvals/{날짜} 에 따로 둠 (B·D 형식 그대로)
  새로 승인된 운행의 탑승자에게만 안내문을 만듦 (이미 있는 안내문은 그대로 = 운영자가 고친 글 보존)
- 안내문 고치기: notifications/{날짜}_{예약}_{대상} 글을 운영자가 고침. 처음 글은 original_message 에 남김.
  이미 보낸 안내문(send_status 보냄)은 못 고침
- 운영자 메모: 운영자끼리만 보는 메모 (어르신·보호자에게 안 감). operator_memos/{날짜}_{예약}
- 안내문 보내기: 승인한 운행 탑승자의 '전날안내'를 운영자가 [보내기]로 보냄 (D notify.send_notification).
  보내기 전에는 어르신·보호자·기사 앱 알림함에 안 보임. 변경안내·탑승알림은 지금처럼 바로 보임.
  보낸 결과: send_status "보냄" / "못 보냄"(보호자 연결 없음 등 → send_detail 에 이유, 전화로 안내)
- 고른 안내문만 보내기 (앱 체크 칸) · 못 보낸 것 다시 · 이미 보낸 것도 resend=True 로 한 번 더 (send_count 기록)
- 안 보낸 안내문 목록: 오늘 이후 날짜에서 승인했는데 아직 안 보낸 전날안내 → 운영자 알림
- 접수된 예약 보기: 그날 들어온 예약 전부(확정·확인 필요·취소) + 어르신 이름. 계획 짜기 전 확인·짠 뒤 다시 확인용
- 승인 가능 시점: 운행 D-3부터 (그 전에는 예약이 더 들어올 수 있어서). 12/7 팀 결정
- 승인 취소: 안내문(전날안내)을 아직 안 보낸 운행만. 보낸 운행은 그대로 둠
- 예약 취소 (어르신·보호자·운영자): 배차된 예약이면 B 재계획('취소')으로 그 사람만 뺌. 다른 어르신 시각·차량은 그대로
- 예약 고치기 (어르신·보호자): 날짜·시간을 바꾸면 원래 운행에서 빼고 '확인 필요'로 → 운영자가 보고 확정
  진료 D-3 이내 예약(또는 D-3 이내 날짜로 옮기기)은 앱에서 못 고침 → 운영센터 전화 → 운영자가 고침
- 예약 확정·고친 뒤 계획 다시 만들기: 그 예약이 걸린 날짜의 계획을 새로 만들고 승인을 풀어 다시 승인하게 함.
  안 보낸 전날안내는 지우고(다시 승인할 때 새 시각으로 만듦), 이미 보낸 사람 중 시각·차가 바뀐 사람만 변경안내
- 운영자 알림 기록: 접수·수정·취소·탑승 기록을 모아 최신순 (처리해도 안 사라짐)

AI 운영 매니저 계획(plan["manager"])은 매니저 승인(/manager/{날짜}/approve)으로 한 번에 승인함.
"""
import re
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

import access
import auth
import service
from auth_routes import current_user
from store import get_store, now_iso

try:  # D: 앱 알림함 + 휴대폰 푸시 발송
    import notify
except Exception:  # noqa: BLE001  (시험용 등에서 없으면 보내기만 막힘)
    notify = None

router = APIRouter(tags=["운영자 도구"])

APPROVALS = "trip_approvals"
MEMOS = "operator_memos"
TARGETS = ("senior", "guardian", "driver")


def _operator(user):
    try:
        auth.require(user, "operator")
    except auth.AuthError as e:
        raise HTTPException(e.status, e.message)


def _plan(date):
    plan = service.get_plan(date)
    if plan is None:
        raise HTTPException(404, "그 날짜의 운행 계획이 없어요.")
    return plan


# ---------- 운행별 선택 승인 ----------
class TripsIn(BaseModel):
    trip_ids: list[str]


def approved_trips(date, plan=None):
    """승인된 운행 id (지금 계획에 남아 있는 것만). 계획 전체가 승인됐으면 모든 운행"""
    plan = plan or service.get_plan(date) or {}
    ids = [t.get("trip_id") for t in plan.get("trips", [])]
    if plan.get("status") == "승인됨":
        return ids
    doc = get_store().get(APPROVALS, date) or {}
    done = doc.get("trips", {})
    return [i for i in ids if i in done]


@router.get("/plans/{date}/approvals", summary="운행별 승인 현황 [로그인한 사람]")
def get_approvals(date: str, user=Depends(current_user)):
    try:
        access.need_login(user)
    except auth.AuthError as e:
        raise HTTPException(e.status, e.message)
    plan = _plan(date)
    return {"date": date, "status": plan.get("status"), "approved_trips": approved_trips(date, plan)}


def _has_guide(date):
    return {n.get("reservation_id") for n in service.list_notifications(date=date)
            if n.get("type") != "탑승알림"}


APPROVE_FROM_DAYS = 3   # 운행 D-3부터 승인 가능


def _kst_today():
    return datetime.now(timezone(timedelta(hours=9))).date()


def days_left(date, today=None):
    """오늘부터 그 날짜까지 며칠 (오늘 0, 지난 날은 음수)"""
    return (datetime.strptime(date, "%Y-%m-%d").date() - (today or _kst_today())).days


def check_approve_window(date, today=None):
    """D-4 이전이면 승인 못 함 (확정 운행 계획에 지장 없게)"""
    if days_left(date, today) > APPROVE_FROM_DAYS:
        start = datetime.strptime(date, "%Y-%m-%d").date() - timedelta(days=APPROVE_FROM_DAYS)
        raise ValueError(f"운행 {APPROVE_FROM_DAYS}일 전(D-{APPROVE_FROM_DAYS})부터 승인할 수 있어요. "
                         f"{start.month}월 {start.day}일부터 승인돼요.")


def approve_trips(date, trip_ids, operator_id, today=None):
    """고른 운행 승인 → 새로 승인된 탑승자 안내문 만들기 → 다 승인되면 계획 승인"""
    plan = service.get_plan(date)
    if plan is None:
        raise LookupError("그 날짜의 운행 계획이 없어요.")
    check_approve_window(date, today)
    if plan.get("manager"):
        raise ValueError("AI 매니저 계획은 한 번에 승인해요.")
    trips = {t.get("trip_id"): t for t in plan.get("trips", [])}
    unknown = [i for i in trip_ids if i not in trips]
    if unknown:
        raise LookupError(f"계획에 없는 운행이에요: {', '.join(unknown)}")
    if not trip_ids:
        raise ValueError("승인할 운행을 골라 주세요.")

    store = get_store()
    doc = store.get(APPROVALS, date) or {"date": date, "trips": {}}
    at = now_iso()
    for i in trip_ids:
        doc["trips"].setdefault(i, {"by": operator_id, "at": at})
    store.put(APPROVALS, date, doc)

    riders = {r.get("reservation_id") for i in trip_ids
              for s in trips[i].get("stops", []) for r in s.get("riders", [])}
    need = riders - _has_guide(date)
    made = service.make_guides(date, only=need) if need else []

    all_done = all(i in doc["trips"] for i in trips)
    if all_done and plan.get("status") != "승인됨":
        service.approve_plan(date, operator_id)
    return {"approved_trips": approved_trips(date), "all_approved": all_done, "guides_made": len(made)}


@router.post("/plans/{date}/approve-trips", summary="운영자: 고른 운행만 승인 (다 고르면 계획 전체 승인)")
def post_approve_trips(date: str, body: TripsIn, user=Depends(current_user)):
    _operator(user)
    try:
        return approve_trips(date, body.trip_ids, user["uid"])
    except LookupError as e:
        raise HTTPException(404, str(e))
    except ValueError as e:
        raise HTTPException(400, str(e))


# ---------- 승인 취소 (안내문 보내기 전만) ----------
def sent_reservations(date):
    """전날안내를 이미 보낸 예약 번호"""
    return {n.get("reservation_id") for n in service.list_notifications(date=date)
            if (n.get("type") or "전날안내") == "전날안내"
            and (n.get("send_status") == "보냄" or n.get("sent") is True)}


def unapprove_trips(date, trip_ids, operator_id):
    """승인 취소. trip_ids 가 비면 승인된 운행 전부. 안내문을 보낸 운행은 그대로 둠(kept)"""
    plan = service.get_plan(date)
    if plan is None:
        raise LookupError("그 날짜의 운행 계획이 없어요.")
    if plan.get("manager"):
        raise ValueError("AI 매니저 계획은 승인하면서 안내문을 보내서 승인 취소를 할 수 없어요.")
    trips = {t.get("trip_id"): t for t in plan.get("trips", [])}
    approved = approved_trips(date, plan)
    ids = [i for i in (trip_ids or approved) if i in approved]
    if not ids:
        raise ValueError("승인된 운행이 없어요.")
    sent = sent_reservations(date)
    kept = [i for i in ids
            if any(rd.get("reservation_id") in sent for s in trips[i].get("stops", []) for rd in s.get("riders", []))]
    undo = [i for i in ids if i not in kept]
    if not undo:
        raise ValueError("안내문을 이미 보낸 운행이라 승인 취소할 수 없어요.")

    store = get_store()
    doc = store.get(APPROVALS, date) or {"date": date, "trips": {}}
    if plan.get("status") == "승인됨":
        # 계획 전체 승인 → 운행별 기록으로 풀어서 나머지 운행은 승인 유지
        at = plan.get("approved_at") or now_iso()
        for i in trips:
            doc["trips"].setdefault(i, {"by": plan.get("approved_by") or operator_id, "at": at})
    for i in undo:
        doc["trips"].pop(i, None)
    store.put(APPROVALS, date, doc)
    history = plan.get("history", []) + [{"at": now_iso(), "message": f"승인 취소 {', '.join(undo)} ({operator_id})"}]
    store.update("plans", date, {"status": "승인 대기", "history": history})
    return {"unapproved": undo, "kept": kept, "approved_trips": approved_trips(date)}


@router.post("/plans/{date}/unapprove-trips", summary="운영자: 승인 취소 (안내문 보내기 전 운행만. 비우면 전부)")
def post_unapprove_trips(date: str, body: TripsIn, user=Depends(current_user)):
    _operator(user)
    try:
        return unapprove_trips(date, body.trip_ids, user["uid"])
    except LookupError as e:
        raise HTTPException(404, str(e))
    except ValueError as e:
        raise HTTPException(400, str(e))


# ---------- 안내문 고치기 ----------
class GuideEditIn(BaseModel):
    message: str


def edit_guide(date, reservation_id, target, message, operator_id):
    if target not in TARGETS:
        raise ValueError("대상은 senior / guardian / driver 중 하나예요.")
    message = message.strip()
    if not message:
        raise ValueError("안내문 내용이 비어 있어요.")
    store = get_store()
    doc_id = f"{date}_{reservation_id}_{target}"
    doc = store.get("notifications", doc_id)
    if doc is None:
        raise LookupError("그 안내문이 없어요. 먼저 안내문을 만들어 주세요.")
    if doc.get("send_status") == "보냄" or doc.get("sent") is True:
        raise PermissionError("이미 보낸 안내문은 고칠 수 없어요.")
    fields = {"message": message, "edited": True, "edited_by": operator_id, "edited_at": now_iso()}
    if "original_message" not in doc:
        fields["original_message"] = doc.get("message", "")
    store.update("notifications", doc_id, fields)
    return store.get("notifications", doc_id)


@router.post("/guides/{date}/{reservation_id}/{target}/edit", summary="운영자: 안내문 글 고치기 (보내기 전만)")
def post_edit_guide(date: str, reservation_id: str, target: str, body: GuideEditIn,
                    user=Depends(current_user)):
    _operator(user)
    try:
        return edit_guide(date, reservation_id, target, body.message, user["uid"])
    except LookupError as e:
        raise HTTPException(404, str(e))
    except PermissionError as e:
        raise HTTPException(409, str(e))
    except ValueError as e:
        raise HTTPException(400, str(e))


# ---------- 운영자 메모 ----------
class MemoIn(BaseModel):
    memo: str


def set_memo(date, reservation_id, memo, operator_id):
    doc = {"date": date, "reservation_id": reservation_id, "memo": memo.strip()[:500],
           "updated_by": operator_id, "updated_at": now_iso()}
    get_store().put(MEMOS, f"{date}_{reservation_id}", doc)
    return doc


def memos(date):
    return {m["reservation_id"]: m for m in get_store().find(MEMOS, date=date) if m.get("memo")}


@router.get("/guides/{date}/memos", summary="운영자: 그날 운영자 메모 (예약별)")
def get_memos(date: str, user=Depends(current_user)):
    _operator(user)
    return memos(date)


@router.post("/guides/{date}/{reservation_id}/memo", summary="운영자: 메모 저장 (빈 글이면 지움)")
def post_memo(date: str, reservation_id: str, body: MemoIn, user=Depends(current_user)):
    _operator(user)
    return set_memo(date, reservation_id, body.memo, user["uid"])


# ---------- 안내문 보내기 ----------
FIRST = "전날안내"       # 운영자가 [보내기]를 눌러야 가는 안내문
SENDABLE = ("", "실패", "승인됨-발송 기능 없음")   # 아직 안 보냄 (AI 매니저 '실패'는 다시 보내기)
KST = timezone(timedelta(hours=9))


class SendIn(BaseModel):
    reservation_ids: list[str] = []   # 비우면 보낼 수 있는 것 전부
    items: list[dict] = []            # 고른 안내문만 [{"reservation_id": .., "target": "senior"}] (앱 체크 칸)
    resend: bool = False              # 고른 것 중 이미 보낸 안내문도 다시 보냄


def _riders(plan, trip_ids):
    ids = set(trip_ids)
    return {r.get("reservation_id") for t in plan.get("trips", []) if t.get("trip_id") in ids
            for s in t.get("stops", []) for r in s.get("riders", [])}


def _waiting(n):
    """운영자가 보내야 하는데 아직 안 보낸 안내문인지"""
    return (n.get("type", FIRST) == FIRST and n.get("sent") is not True
            and (n.get("send_status") or "") in SENDABLE)


def unsent(date, plan=None):
    """그날 승인한 운행 탑승자의 안 보낸 전날안내"""
    plan = plan or service.get_plan(date)
    if not plan:
        return []
    riders = _riders(plan, approved_trips(date, plan))
    return [n for n in service.list_notifications(date=date)
            if n.get("reservation_id") in riders and _waiting(n)]


def _picked(date, plan, items, resend):
    """앱에서 체크한 안내문: 승인한 운행 탑승자의 전날안내 중 안 보낸 것 · 못 보낸 것 (+resend 면 보낸 것)"""
    want = {(i.get("reservation_id"), i.get("target")) for i in items}
    riders = _riders(plan, approved_trips(date, plan))
    out = []
    for n in service.list_notifications(date=date):
        if (n.get("reservation_id"), n.get("target")) not in want or n.get("reservation_id") not in riders:
            continue
        if n.get("type", FIRST) != FIRST:
            continue
        st = n.get("send_status") or ""
        if _waiting(n) or st == "못 보냄" or (resend and (st == "보냄" or n.get("sent") is True)):
            out.append(n)
    return out


def send_guides(date, operator_id, reservation_ids=None, items=None, resend=False):
    """[보내기]: 안 보낸 전날안내를 보내고 결과를 기록. 보낸 뒤에는 고칠 수 없음 (edit_guide 가 막음).
    items 를 주면 고른 것만 (못 보낸 것 다시 보내기, resend=True 면 보낸 것도 한 번 더)"""
    plan = service.get_plan(date)
    if plan is None:
        raise LookupError("그 날짜의 운행 계획이 없어요.")
    if items:
        notes = _picked(date, plan, items, resend)
    else:
        notes = unsent(date, plan)
        if reservation_ids:
            notes = [n for n in notes if n.get("reservation_id") in set(reservation_ids)]
    if not notes:
        raise ValueError("보낼 안내문이 없어요. 승인한 운행의 안내문만 보낼 수 있어요.")
    if notify is None:
        raise ValueError("서버에 발송 기능(notify.py)이 없어요.")
    store, at = get_store(), now_iso()
    sent, failed = 0, []
    for n in notes:
        doc_id = f"{date}_{n['reservation_id']}_{n['target']}"
        try:
            res = notify.send_notification(n)
        except Exception as e:  # noqa: BLE001  한 건이 고장 나도 나머지는 보냄
            res = {"ok": False, "detail": f"보내다가 오류: {e}"}
        fields = {"sent_at": at, "sent_by": operator_id, "send_detail": res.get("detail", ""),
                  "send_count": int(n.get("send_count") or 0) + 1}
        if res.get("ok"):
            store.update("notifications", doc_id, {**fields, "sent": True, "send_status": "보냄",
                                                   "channel": res.get("channel", "app")})
            sent += 1
        else:
            store.update("notifications", doc_id, {**fields, "send_status": "못 보냄"})
            failed.append({"reservation_id": n["reservation_id"], "target": n["target"],
                           "detail": res.get("detail", "")})
    return {"sent": sent, "failed": failed}


@router.post("/guides/{date}/send", summary="운영자: 승인한 운행의 안내문 보내기 (보낸 뒤에는 못 고침)")
def post_send_guides(date: str, body: SendIn, user=Depends(current_user)):
    _operator(user)
    try:
        return send_guides(date, user["uid"], body.reservation_ids, body.items, body.resend)
    except LookupError as e:
        raise HTTPException(404, str(e))
    except ValueError as e:
        raise HTTPException(400, str(e))


def unsent_list(today=None):
    """오늘 이후 날짜마다 승인했는데 안 보낸 안내문 수 → 운영자 알림"""
    today = today or datetime.now(KST).strftime("%Y-%m-%d")
    out = []
    for plan in get_store().find("plans"):
        date = plan.get("date", "")
        if date < today:
            continue
        notes = unsent(date, plan)
        if notes:
            out.append({"date": date, "count": len(notes),
                        "people": len({n.get("reservation_id") for n in notes})})
    return sorted(out, key=lambda x: x["date"])


@router.get("/guides/unsent", summary="운영자: 승인했는데 아직 안 보낸 안내문 (날짜별)")
def get_unsent(user=Depends(current_user)):
    _operator(user)
    return unsent_list()


# ---------- 접수된 예약 (계획 짜기 전·후 확인용) ----------
def received(date):
    """그날 접수된 예약 전부 + 어르신 이름(name). 진료 시각 순. 취소도 포함 (앱에서 회색)"""
    store = get_store()
    names = {}
    out = []
    for r in service.list_reservations(date=date):
        uid = r.get("user_id", "")
        if uid not in names:
            names[uid] = (store.get("users", uid) or {}).get("name", "") if uid else ""
        out.append({**r, "name": names[uid]})
    out.sort(key=lambda r: (r.get("time") or "", r.get("name") or ""))
    return out


@router.get("/reservations/{date}/received", summary="운영자: 그날 접수된 예약 (이름 포함, 취소 포함)")
def get_received(date: str, user=Depends(current_user)):
    _operator(user)
    try:
        import labels  # D: 확인 필요 이유를 읽기 쉬운 글로
        return labels.readable(received(date))
    except ImportError:
        return received(date)


# ---------- 예약 취소 · 고치기 (어르신·보호자·운영자) ----------
def _drop_from_plan(r):
    """배차된 예약이면 B 재계획('취소')으로 그 사람만 뺌 → 다른 어르신 시각·차량은 그대로 (B 규칙).
    바뀐 사람(빠진 본인·기사)에게는 D service 가 변경안내를 만듦. 배차 전이면 None"""
    date = r.get("date")
    plan = service.get_plan(date) if date else None
    if not plan:
        return None
    rid = r.get("reservation_id")
    riding = any(rd.get("reservation_id") == rid
                 for t in plan.get("trips", []) for s in t.get("stops", []) for rd in s.get("riders", []))
    if not riding:
        return None
    try:
        return service.apply_event(date, {"type": "취소", "reservation_id": rid})
    except (ValueError, LookupError, KeyError):
        return None


def cancel_reservation(reservation_id, user_id):
    store = get_store()
    r = store.get("reservations", reservation_id)
    if r is None:
        raise LookupError("없는 예약이에요.")
    if r.get("status") == "취소":
        return {"ok": True, "status": "취소", "replanned": False, "message": "이미 취소된 예약이에요"}
    re_ = _drop_from_plan(r)
    service.set_reservation_status(reservation_id, "취소", user_id)
    return {"ok": True, "status": "취소", "replanned": bool(re_),
            "message": (re_ or {}).get("message", "")}


class ChangeIn(BaseModel):
    date: str | None = None   # "2026-12-10"
    time: str | None = None   # "10:30"


def change_reservation(reservation_id, fields, user_id, today=None):
    """어르신·보호자가 날짜·시간 고치기 → 원래 운행에서 빼고 '확인 필요' (운영자가 서류와 비교 후 확정)"""
    store = get_store()
    r = store.get("reservations", reservation_id)
    if r is None:
        raise LookupError("없는 예약이에요.")
    if r.get("status") == "취소":
        raise ValueError("취소된 예약은 고칠 수 없어요.")
    changes = {k: str(v).strip() for k, v in (fields or {}).items() if k in ("date", "time") and v}
    if "date" in changes and not re.fullmatch(r"\d{4}-\d{2}-\d{2}", changes["date"]):
        raise ValueError(f"날짜 모양이 틀려요: {changes['date']} (예: 2026-12-10)")
    if "time" in changes and not re.fullmatch(r"\d{2}:\d{2}", changes["time"]):
        raise ValueError(f"시각 모양이 틀려요: {changes['time']} (예: 10:30)")
    changes = {k: v for k, v in changes.items() if v != r.get(k)}
    if not changes:
        raise ValueError("바뀐 날짜·시간이 없어요.")
    if days_left(changes.get("date", r.get("date")), today) < 0:
        raise ValueError("지난 날짜로는 바꿀 수 없어요.")
    # D-3 부터는 운행이 확정되는 구간 → 앱에서 못 고침 (운영센터 전화 → 운영자가 고침)
    if days_left(r.get("date"), today) <= APPROVE_FROM_DAYS or \
            days_left(changes.get("date", r.get("date")), today) <= APPROVE_FROM_DAYS:
        raise ValueError(f"진료 {APPROVE_FROM_DAYS}일 전부터는 앱에서 고칠 수 없어요. 운영센터에 전화 주세요.")

    re_ = _drop_from_plan(r)   # 원래 날짜 운행에서 빼기
    new = {**r, **changes}
    reasons = [f"어르신·보호자가 고쳤어요 (전: {r.get('date', '')} {r.get('time', '')})"]
    try:
        reasons += service._backend_checks(new, store)   # D: 거점·중복·확정 후 접수
    except Exception:  # noqa: BLE001
        pass
    new.update(status="확인 필요", check_reasons=reasons, edited_fields=sorted(changes),
               edited_by=user_id, edited_at=now_iso())
    store.put("reservations", reservation_id, new)
    return {**new, "replanned": bool(re_)}


def _family_reservation(user, reservation_id):
    try:
        return access.need_reservation(user, reservation_id)
    except auth.AuthError as e:
        raise HTTPException(e.status, e.message)


@router.post("/reservations/{reservation_id}/cancel",
             summary="예약 취소 [본인·가족·운영자] (배차된 예약이면 그 사람만 빼고 다시 배차)")
def post_cancel(reservation_id: str, user=Depends(current_user)):
    _family_reservation(user, reservation_id)
    try:
        return cancel_reservation(reservation_id, user["uid"])
    except LookupError as e:
        raise HTTPException(404, str(e))


@router.post("/reservations/{reservation_id}/change",
             summary="예약 날짜·시간 고치기 [본인·가족] → 확인 필요 (운영자 확정)")
def post_change(reservation_id: str, body: ChangeIn, user=Depends(current_user)):
    _family_reservation(user, reservation_id)
    try:
        return change_reservation(reservation_id, body.model_dump(), user["uid"])
    except LookupError as e:
        raise HTTPException(404, str(e))
    except ValueError as e:
        raise HTTPException(400, str(e))


# ---------- 예약 확정·고친 뒤 계획 다시 만들기 (승인 해제) ----------
def _pickups(plan):
    """예약번호 → (차, 타는 시각) 가는 편"""
    return {rd.get("reservation_id"): (t.get("vehicle"), s.get("time"))
            for t in plan.get("trips", []) if t.get("direction") == "가는편"
            for s in t.get("stops", []) for rd in s.get("riders", [])}


def refresh_plan(date, operator_id):
    """그날 계획을 지금 예약으로 다시 만들고 승인을 풀어 둠 → 운영자가 다시 승인.
    안 보낸 전날안내는 지움 (다시 승인할 때 새 시각으로 만들어짐).
    안내문을 이미 받은 사람 중 차·시각이 바뀐 사람에게만 변경안내."""
    old = service.get_plan(date)
    if old is None:
        return None
    store = get_store()
    was_approved = old.get("status") == "승인됨" or bool((store.get(APPROVALS, date) or {}).get("trips"))
    sent = sent_reservations(date)
    before = _pickups(old)

    new = service.create_plan(date)   # D: 승인 대기로 새로 저장
    history = old.get("history", []) + [{"at": now_iso(), "message": f"예약 변경으로 계획 다시 만듦 · 승인 해제 ({operator_id})"}]
    store.update("plans", date, {"history": history})
    if store.get(APPROVALS, date) is not None:
        store.delete(APPROVALS, date)

    # 아직 안 보낸 전날안내 지우기 (가족에게 안 보인 초안)
    for n in service.list_notifications(date=date):
        if (n.get("type") or "전날안내") == "전날안내" and (n.get("send_status") or "") in SENDABLE \
                and not n.get("sent"):
            store.delete("notifications", f"{date}_{n.get('reservation_id')}_{n.get('target')}")

    after = _pickups(new)
    moved = sorted(rid for rid in sent if rid in after and before.get(rid) != after.get(rid))
    guides = service.make_guides(date, only=set(moved), kind="변경안내") if moved else []
    return {"date": date, "approval_reset": was_approved, "changed": moved, "guides": len(guides)}


def replan_for_reservation(reservation_id, operator_id):
    """예약 확정·고침 뒤: 그 예약 날짜 + 그 예약이 들어 있던 다른 날짜 계획을 다시 만듦"""
    store = get_store()
    r = store.get("reservations", reservation_id)
    if r is None:
        raise LookupError("없는 예약이에요.")
    dates = {r.get("date")} if r.get("date") else set()
    for p in store.find("plans"):
        if reservation_id in _pickups(p) or any(x.get("reservation_id") == reservation_id
                                                for x in p.get("reservations", [])):
            dates.add(p.get("date"))
    out = [res for d in sorted(x for x in dates if x) if (res := refresh_plan(d, operator_id))]
    return {"plans": out, "approval_reset": any(x["approval_reset"] for x in out)}


@router.post("/reservations/{reservation_id}/replan",
             summary="운영자: 예약 확정·고친 뒤 그 날짜 계획 다시 만들기 (승인 해제 → 다시 승인)")
def post_replan(reservation_id: str, user=Depends(current_user)):
    _operator(user)
    try:
        return replan_for_reservation(reservation_id, user["uid"])
    except LookupError as e:
        raise HTTPException(404, str(e))


# ---------- 운영자 알림 기록 (처리해도 안 사라짐) ----------
def _car(v):
    """"V1" → "1호차" """
    v = v or ""
    return f"{v[1:]}호차" if v[:1] == "V" and v[1:].isdigit() else v


def operator_feed(days=14, limit=60, today=None):
    """최근 접수·수정·취소·탑승 기록 → [{kind, time(UTC ISO), title, body, date, reservation_id}] 최신순"""
    store = get_store()
    since = ((today or _kst_today()) - timedelta(days=days)).isoformat()
    names = {}

    def who(uid):
        if uid not in names:
            names[uid] = (store.get("users", uid) or {}).get("name", "") if uid else ""
        return f"{names[uid]} 어르신" if names[uid] else "어르신"

    def when(r):
        d = r.get("date") or ""
        try:
            dt = datetime.strptime(d, "%Y-%m-%d")
            d = f"{dt.month}/{dt.day}"
        except ValueError:
            pass
        return f"{d} {r.get('time') or ''}".strip()

    items = []
    rides = {}
    for r in store.find("reservations"):
        rid, uid = r.get("reservation_id"), r.get("user_id")
        rides[rid] = uid
        base = {"date": r.get("date", ""), "reservation_id": rid}
        if (r.get("created_at") or "")[:10] >= since:
            items.append({**base, "kind": "접수", "time": r["created_at"],
                          "title": f"예약 접수 · {who(uid)}",
                          "body": f"{when(r)} 진료 · {r.get('status') or ''}".strip(" ·")})
        if (r.get("edited_at") or "")[:10] >= since and r.get("edited_by"):
            items.append({**base, "kind": "수정", "time": r["edited_at"],
                          "title": f"예약 수정 · {who(uid)}", "body": f"{when(r)} 로 고침"})
        if r.get("status") == "취소" and (r.get("checked_at") or "")[:10] >= since:
            items.append({**base, "kind": "취소", "time": r["checked_at"],
                          "title": f"예약 취소 · {who(uid)}", "body": f"{when(r)} 진료"})
    for log in store.find("trip_logs"):
        t = log.get("time") or ""
        ev = log.get("event") or ""
        if t[:10] < since or ev not in ("승차", "하차", "미탑승"):
            continue
        uid = rides.get(log.get("reservation_id")) or log.get("user_id")
        word = {"승차": "탔어요", "하차": "내렸어요", "미탑승": "안 나오셨어요"}[ev]
        items.append({"kind": "탑승", "time": t, "date": log.get("date", ""),
                      "reservation_id": log.get("reservation_id"),
                      "title": f"{_car(log.get('vehicle'))} · {who(uid)} {word}".strip(" ·"),
                      "body": " · ".join(x for x in (log.get("place") or "",
                                                      "귀가 편" if log.get("leg") == "오는편" else "가는 편") if x)})
    items.sort(key=lambda x: x["time"], reverse=True)
    return items[:limit]


@router.get("/operator/feed", summary="운영자: 알림 기록 (접수·수정·취소·탑승, 처리해도 안 사라짐)")
def get_feed(days: int = 14, user=Depends(current_user)):
    _operator(user)
    return operator_feed(days=min(max(days, 1), 60))

