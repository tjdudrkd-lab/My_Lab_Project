"""운영자 도구 (C 작성): 운행별 선택 승인 · 안내문 고치기 · 운영자 메모.

- 선택 승인: 운행(차·편)마다 따로 승인. 다 승인되면 기존 '계획 승인'(service.approve_plan)과 같아짐.
  승인 기록은 계획 문서를 건드리지 않고 trip_approvals/{날짜} 에 따로 둠 (B·D 형식 그대로)
  새로 승인된 운행의 탑승자에게만 안내문을 만듦 (이미 있는 안내문은 그대로 = 운영자가 고친 글 보존)
- 안내문 고치기: notifications/{날짜}_{예약}_{대상} 글을 운영자가 고침. 처음 글은 original_message 에 남김.
  이미 보낸 안내문(send_status 보냄)은 못 고침
- 운영자 메모: 운영자끼리만 보는 메모 (어르신·보호자에게 안 감). operator_memos/{날짜}_{예약}

AI 운영 매니저 계획(plan["manager"])은 매니저 승인(/manager/{날짜}/approve)으로 한 번에 승인함.
"""
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

import access
import auth
import service
from auth_routes import current_user
from store import get_store, now_iso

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
