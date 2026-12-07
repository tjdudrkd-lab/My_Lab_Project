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

AI 운영 매니저 계획(plan["manager"])은 매니저 승인(/manager/{날짜}/approve)으로 한 번에 승인함.
"""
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


def approve_trips(date, trip_ids, operator_id):
    """고른 운행 승인 → 새로 승인된 탑승자 안내문 만들기 → 다 승인되면 계획 승인"""
    plan = service.get_plan(date)
    if plan is None:
        raise LookupError("그 날짜의 운행 계획이 없어요.")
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
    # D (12/7): 운영 계획 승인 뒤 '접수 목록'용 — 승인 뒤에 들어온 예약 표시 + 어르신이 올린 사진 주소
    import files_link

    approved_at = (store.get("plans", date) or {}).get("approved_at") or ""
    for r in service.list_reservations(date=date):
        uid = r.get("user_id", "")
        if uid not in names:
            names[uid] = (store.get("users", uid) or {}).get("name", "") if uid else ""
        row = {**r, "name": names[uid],
               "after_approval": bool(approved_at and (r.get("created_at") or "") > approved_at)}
        if r.get("has_photo"):
            row["photo_url"] = files_link.sign_photo(r["reservation_id"])
        out.append(row)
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
