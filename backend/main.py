"""한걸음 백엔드 서버 (FastAPI).

실행 (backend 폴더에서):  py -m uvicorn main:app --reload
테스트 화면:               http://127.0.0.1:8000/docs
"""

from fastapi import Depends, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, Response
from pydantic import BaseModel

import os
import threading
from datetime import datetime, timedelta, timezone

import access
import auth
import files_link
import labels  # 경고 문구 속 번호 → 사람이 읽는 말 (화면으로 보낼 때만)
import reminders
import location
import notify
import service
from ai_reader.abuse import abuse_status, clear_flag  # noqa: E402  (A 남용 방지 ③, service 가 경로를 잡음)
from auth_routes import current_user, router as auth_router
from store import get_store, now_iso

app = FastAPI(title="한걸음 백엔드", description="글자 입력 → AI 판독 → 저장 → 운행 계획 → 안내물")
app.include_router(auth_router)  # 회원가입·로그인 (/auth/...)

# 보호자 셔틀 지도 (C 작성, guardian_map.py): /locations/my-elder/map, /map
#   차 위치 저장·삭제는 아래 D 의 location.py 주소(/vehicles/{차량}/location)를 씀
from guardian_map import router as guardian_map_router  # noqa: E402
app.include_router(guardian_map_router)
# 운영자 도구 (C 작성, operator_tools.py): 운행별 선택 승인, 안내문 고치기, 운영자 메모
from operator_tools import router as operator_tools_router  # noqa: E402
app.include_router(operator_tools_router)

# C의 Flutter 웹 앱이 이 서버를 부를 수 있게 허용 (개발용)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])


# 탑승 이틀 전·하루 전 미리 알림 (reminders.py): 서버에 요청이 오면 30분에 한 번, 한국 09~20시에 뒤에서 확인
@app.middleware("http")
async def _reminder_tick(request, call_next):
    def tick():
        try:
            reminders.run_due()
        except Exception as e:  # 알림이 실패해도 앱 요청은 그대로
            print("미리 알림 오류:", e)

    if reminders.claim():  # 30분에 한 번만 (대부분의 요청은 여기서 바로 지나감)
        threading.Thread(target=tick, daemon=True).start()
    return await call_next(request)

# 탑승권 PDF·음성 파일은 backend/files 폴더에 (Firebase Storage 대신).
# 아무나 못 열게, 권한 확인 뒤 24시간짜리 서명 주소로만 내려줌 (files_link.py)
service.FILES_DIR.mkdir(exist_ok=True)


def _not_found(e):
    raise HTTPException(404, str(e))


def _guard(fn, *args, **kwargs):
    """주소 잠그기(access.py) 확인. 걸리면 401(로그인 필요)·403(권한 없음)·404."""
    try:
        return fn(*args, **kwargs)
    except auth.AuthError as e:
        raise HTTPException(e.status, e.message)


def _pickup_for(uid, given):
    """탑승 거점: 보낸 값 → 그 어르신이 가입할 때 고른 곳 → S1."""
    return given or (get_store().get("users", uid) or {}).get("pickup_stop") or "S1"


# 로그인한 요청은 헤더에 Authorization: Bearer <토큰>. /docs 에서는 오른쪽 위 [Authorize] 에 토큰 넣기
# 누가 무엇을 할 수 있는지는 access.py 맨 위 설명 참고


# ---------- 입력 모양 ----------
class TextIn(BaseModel):
    text: str
    user_id: str | None = None      # 비우면 로그인한 본인. 보호자는 연결된 어르신 id, 운영자는 아무나
    pickup_stop: str | None = None  # 비우면 그 어르신이 가입 때 고른 곳

    model_config = {"json_schema_extra": {"examples": [{
        "text": "11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식",
        "user_id": "u_test",
        "pickup_stop": "S1",
    }]}}


class StatusIn(BaseModel):
    status: str = "확정"
    operator_id: str = "operator"


class EditIn(BaseModel):
    """고칠 칸만 보내면 됨 (안 보낸 칸은 그대로)."""
    date: str | None = None
    time: str | None = None
    prep: list[str] | None = None
    need_companion: bool | None = None
    need_fasting: bool | None = None
    stay_hours: float | None = None
    doc_type: str | None = None
    pickup_stop: str | None = None
    operator_id: str = "operator"

    model_config = {"json_schema_extra": {"examples": [
        {"date": "2026-11-20", "time": "10:30", "need_companion": True, "operator_id": "operator"},
    ]}}


class TripLogIn(BaseModel):
    date: str
    trip_id: str
    reservation_id: str
    event: str = "승차"            # 승차 / 하차 / 미탑승 / 취소(잘못 누른 것 되돌리기)
    driver_id: str | None = None   # 로그인했으면 토큰의 사람으로 채움

    model_config = {"json_schema_extra": {"examples": [
        {"date": "2026-11-20", "trip_id": "2026-11-20_R1_out_0", "reservation_id": "r001", "event": "승차"},
    ]}}


class ReceiptIn(BaseModel):
    reservation_id: str
    done_time: str

    model_config = {"json_schema_extra": {"examples": [{"reservation_id": "r001", "done_time": "13:10"}]}}


class EventIn(BaseModel):
    event: dict

    model_config = {"json_schema_extra": {"examples": [
        {"event": {"type": "진료지연", "minutes": 40}},
        {"event": {"type": "추가검사", "reservation_id": "r004", "test": "CT"}},
        {"event": {"type": "결행", "date": "2026-11-20", "round": "16:00", "route": "R1"}},
    ]}}


@app.get("/", summary="서버 상태 확인")
def home():
    return {"ok": True, "store": get_store().kind}


# ---------- ① 예약 ----------
@app.post("/reservations/text", summary="① 글자로 예약 등록 (A 판독 → 저장) [어르신·보호자·운영자]")
def add_by_text(body: TextIn, user=Depends(current_user)):
    uid = _guard(access.user_id_for_write, user, body.user_id)
    family = not access.is_operator(user)  # 어르신·보호자가 넣은 예약 → 운영자에게 알림 (잘 읽히면 그대로 확정)
    r = service.add_reservation_from_text(body.text, uid, _pickup_for(uid, body.pickup_stop), by_family=family)
    if family:
        _tell_operators(r)
    return labels.readable(r)


def _tell_operators(r):
    """새 예약 접수를 운영자 휴대폰으로 푸시 (등록한 기기가 있을 때만). 앱 '할 일'에는 늘 뜸 (GET /reservations/new)."""
    store = get_store()
    ops = [u["uid"] for u in store.find("users") if (u.get("roles") or {}).get("operator") == "approved"]
    name = (store.get("users", r.get("user_id")) or {}).get("name", "어르신")
    when = f"{r.get('date') or '날짜 모름'} {r.get('time') or ''}".strip()
    head = "새 예약 확인 요청" if r.get("status") == "확인 필요" else "새 예약 접수"
    notify.push(ops, f"{head}: {name} 님 {when}" + (" (사진 있음)" if r.get("has_photo") else ""),
                data={"reservation_id": r.get("reservation_id", ""), "type": "예약확인"})


@app.get("/reservations", summary="예약 목록 (날짜·상태로 거르기) [운영자·기사: 전체 / 어르신·보호자: 내 가족]")
def list_reservations(date: str | None = None, status: str | None = None, user=Depends(current_user)):
    rows = _guard(access.filter_reservations, user, service.list_reservations(date=date, status=status))
    if access.is_operator(user):  # 운영자: 어르신이 올린 예약증 사진 주소 (1시간짜리 서명 주소)
        rows = [{**r, "photo_url": files_link.sign_photo(r["reservation_id"])} if r.get("has_photo") else r
                for r in rows]
    return labels.readable(rows)


@app.post("/reservations/{reservation_id}/status",
          summary="예약 확정/취소 [운영자: 아무 상태 / 어르신·보호자: 내 가족 예약 '취소'만]")
def set_status(reservation_id: str, body: StatusIn, user=Depends(current_user)):
    _guard(access.need_reservation, user, reservation_id)
    if not access.is_operator(user) and body.status != "취소":
        raise HTTPException(403, "예약 확정은 운영자만 할 수 있어요")
    r = service.set_reservation_status(reservation_id, body.status, user["uid"])
    if r is None:
        raise HTTPException(404, "없는 예약이에요.")
    if body.status == "취소":  # 취소한 예약의 예약증 사진은 바로 지움 (민감 정보)
        service.delete_reservation_photo(reservation_id)
        r = {**r, "has_photo": False}
    return labels.readable(r)


@app.post("/reservations/{reservation_id}/edit", summary="운영자: 예약 내용 고친 뒤 확정 (날짜·시각·준비물·동행 등) [운영자]")
def edit_reservation(reservation_id: str, body: EditIn, user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    try:
        r = service.update_reservation(reservation_id, body.model_dump(exclude={"operator_id"}),
                                       user["uid"])
    except ValueError as e:
        raise HTTPException(400, str(e))
    if r is None:
        raise HTTPException(404, "없는 예약이에요.")
    return labels.readable(r)


# ---------- 새로 접수된 예약 (어르신·보호자가 올린 것, 운영자 알림용) ----------
def _with_name_photo(r):
    name = (get_store().get("users", r.get("user_id")) or {}).get("name", "")
    out = {**r, "name": name}
    if r.get("has_photo"):
        out["photo_url"] = files_link.sign_photo(r["reservation_id"])
    return out


@app.get("/reservations/new", summary="운영자: 어르신·보호자가 새로 올린 예약 중 아직 안 본 것 (사진 주소 포함) [운영자]")
def new_reservations(user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    rows = [r for r in get_store().find("reservations", submitted_by="family")
            if r.get("seen") is False and r.get("status") != "취소"]
    rows.sort(key=lambda r: r.get("created_at", ""), reverse=True)
    return labels.readable([_with_name_photo(r) for r in rows])


@app.get("/reservations/log", summary="운영자: 접수 목록 - 들어온 예약을 접수 시각 최신순으로 모아 보기 (이름·올린 사람·사진 주소) [운영자]")
def reservation_log(upcoming: bool = True, limit: int = 300, user=Depends(current_user)):
    """upcoming=True 면 진료일이 오늘 이후인 것만. 취소도 포함 (앱에서 회색)"""
    _guard(access.need_role, user, "operator")
    today = datetime.now(timezone(timedelta(hours=9))).strftime("%Y-%m-%d")
    rows = [r for r in get_store().find("reservations") if not upcoming or (r.get("date") or "") >= today]
    rows.sort(key=lambda r: r.get("created_at") or "", reverse=True)
    return labels.readable([_with_name_photo(r) for r in rows[:max(1, min(limit, 1000))]])


def pending_reservations(today=None):
    """배차가 아직 확정되지 않은 접수: 취소 아님 + 진료일이 오늘 이후 + 승인된 '가는편' 운행에 안 탄 예약.
    각 줄에 이름·올린 사람·사진 주소 + stage: '계획 전' / '승인 전' (계획은 있는데 그 운행이 아직 승인 안 됨) / '배차 빠짐' (승인된 계획에 없음)"""
    from operator_tools import approved_trips  # C 파일: 운행별 승인 (계획 전체 승인이면 모든 운행)

    today = today or datetime.now(timezone(timedelta(hours=9))).strftime("%Y-%m-%d")
    store = get_store()
    by_date = {}
    for r in store.find("reservations"):
        if r.get("status") == "취소" or (r.get("date") or "") < today:
            continue
        by_date.setdefault(r["date"], []).append(r)
    out = []
    for date, rows in by_date.items():
        plan = service.get_plan(date)
        on_plan, on_approved = set(), set()
        if plan:
            ok = set(approved_trips(date, plan))
            for t in plan.get("trips", []):
                if t.get("direction") != "가는편":
                    continue
                ids = {rd["reservation_id"] for s in t.get("stops", []) for rd in s.get("riders", [])}
                on_plan |= ids
                if t.get("trip_id") in ok:
                    on_approved |= ids
        for r in rows:
            rid = r["reservation_id"]
            if rid in on_approved:
                continue
            stage = "계획 전" if not plan else ("승인 전" if rid in on_plan else "배차 빠짐")
            out.append({**_with_name_photo(r), "stage": stage})
    out.sort(key=lambda r: (r.get("date") or "", r.get("time") or "", r.get("name") or ""))
    return out


@app.get("/reservations/pending",
         summary="운영자: 접수 목록 - 배차가 아직 확정되지 않은 예약 (달력용, 날짜·시각순, 이름·사진 주소·stage) [운영자]")
def get_pending(user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    return labels.readable(pending_reservations())


@app.post("/reservations/{reservation_id}/seen", summary="운영자: 새 접수 예약 [확인했어요] [운영자]")
def mark_seen(reservation_id: str, user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    if get_store().get("reservations", reservation_id) is None:
        raise HTTPException(404, "없는 예약이에요.")
    get_store().update("reservations", reservation_id, {"seen": True, "seen_by": user["uid"], "seen_at": now_iso()})
    return {"ok": True}


@app.post("/reminders/run", summary="탑승 이틀 전·하루 전 미리 알림 지금 보내기 [운영자] (이미 보낸 건 건너뜀)")
def reminders_run(user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    return reminders.run_due()


@app.get("/reminders/run", summary="미리 알림: 외부 예약 실행용 (?key= 환경변수 REMINDER_KEY). 매일 아침 한 번")
def reminders_run_key(key: str | None = None):
    secret = os.environ.get("REMINDER_KEY")
    if not secret or key != secret:
        raise HTTPException(403, "열쇠가 맞지 않아요")
    return reminders.run_due()


@app.get("/photos/{reservation_id}", summary="예약증 사진 보기 (운영자 화면의 서명 주소로만, 1시간)")
def reservation_photo(reservation_id: str, exp: str | None = None, sig: str | None = None):
    err = files_link.check_photo(reservation_id, exp, sig)
    if err:
        raise HTTPException(*err)
    got = service.get_reservation_photo(reservation_id)
    if got is None:
        raise HTTPException(404, "사진이 없어요 (확인이 끝났거나 14일이 지나 지웠어요)")
    data, kind = got
    return Response(content=data, media_type=kind, headers={"Cache-Control": "private, max-age=600"})


# ---------- ② 운행 계획 ----------
@app.post("/plans/{date}", summary="② 그날 운행 계획 만들기 (B make_plan) [운영자]")
def create_plan(date: str, user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    return labels.readable(service.create_plan(date))


@app.get("/plans/{date}", summary="운행 계획 보기 [운영자·기사: 전체(이름 포함) / 어르신·보호자: 내 가족 운행만]")
def get_plan(date: str, user=Depends(current_user)):
    _guard(access.need_login, user)
    plan = service.plan_for_view(date)
    if plan is None:
        raise HTTPException(404, "그 날짜의 운행 계획이 없어요. 먼저 POST /plans/{date} 를 실행하세요.")
    return labels.readable(access.plan_view(user, plan))


@app.post("/plans/{date}/approve", summary="운영자 승인 [운영자]")
def approve_plan(date: str, operator_id: str = "operator", user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    plan = service.approve_plan(date, user["uid"])
    if plan is None:
        raise HTTPException(404, "그 날짜의 운행 계획이 없어요.")
    return labels.readable(plan)


# ---------- ③ 영수증 / ④ 재계획 ----------
@app.post("/plans/{date}/receipt", summary="③ 영수증: 진료 끝난 시각 → 귀가 회차 확정 (B confirm_return)")
def receipt(date: str, body: ReceiptIn, user=Depends(current_user)):
    _guard(access.need_reservation, user, body.reservation_id)
    try:
        return service.receipt(date, body.reservation_id, body.done_time)
    except (LookupError, ValueError) as e:
        _not_found(e)


@app.post("/plans/{date}/events", summary="④ 추가검사·진료지연·결행 → 계획 다시 (B replan) [운영자]")
def event(date: str, body: EventIn, user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    try:
        return labels.readable(service.apply_event(date, body.event))
    except (LookupError, ValueError, KeyError) as e:
        _not_found(e)


# ---------- ⑤ 안내물 ----------
@app.post("/plans/{date}/guides", summary="⑤ 안내 문구 만들기: 어르신·보호자·기사 (A make_guide) [운영자]")
def guides(date: str, user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    try:
        made = service.make_guides(date)
    except LookupError as e:
        _not_found(e)
    return {"made": len(made), "example": made[:3]}


@app.get("/notifications", summary="안내 문구 목록 [운영자: 전체 / 기사: 기사용 / 어르신·보호자: 내 가족]")
def notifications(date: str | None = None, reservation_id: str | None = None, target: str | None = None,
                  user=Depends(current_user)):
    rows = service.list_notifications(date=date, reservation_id=reservation_id, target=target)
    rows = _guard(access.filter_notifications, user, rows)
    return [_signed(n, "file_url", "voice_url") for n in rows]


def _signed(doc, *keys):
    """파일 주소 칸에 서명 붙이기 (원본은 그대로 두고 복사본에)."""
    out = dict(doc)
    for k in keys:
        if out.get(k):
            out[k] = files_link.sign(out[k])
    return out


@app.post("/plans/{date}/tickets/{reservation_id}", summary="탑승권 PDF·음성 만들기 (A) [본인·가족·운영자]")
def ticket(date: str, reservation_id: str, user=Depends(current_user)):
    _guard(access.need_reservation, user, reservation_id)
    try:
        return _signed(service.make_ticket(date, reservation_id), "ticket_url", "voice_url")
    except LookupError as e:
        _not_found(e)


@app.post("/reservations/{reservation_id}/next-visit-card",
          summary="다음 예약 요청 카드 만들기 (병원 접수창구용, A) [본인·가족·운영자]")
def next_visit_card(reservation_id: str, user=Depends(current_user)):
    _guard(access.need_reservation, user, reservation_id)
    try:
        return _signed(service.next_visit_card(reservation_id), "card_url")
    except LookupError as e:
        _not_found(e)


# ---------- 남용 방지 ③ (A abuse.py): 영수증 불일치 반복 → '이용 제한 검토' 표시. 운영자만 ----------
class FlagClearIn(BaseModel):
    note: str = ""   # 왜 풀었는지 (예: "보호자와 통화, 다른 병원 영수증을 잘못 올림")


@app.get("/receipt-flags", summary="'이용 제한 검토' 표시된 어르신 목록 [운영자]")
def receipt_flags(user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    rows = [u for u in get_store().find("users") if u.get("receipt_flag")]
    return [{"user_id": u["uid"], "name": u.get("name"), **abuse_status(u["uid"])} for u in rows if u.get("uid")]


@app.get("/users/{user_id}/receipt-check", summary="영수증 불일치 기록·이용 제한 검토 표시 보기 [운영자]")
def receipt_check(user_id: str, user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    return abuse_status(user_id)


@app.post("/users/{user_id}/receipt-check/clear", summary="운영자가 사정을 확인하고 표시 풀기 [운영자]")
def receipt_check_clear(user_id: str, body: FlagClearIn, user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    try:
        return clear_flag(user_id, user["uid"], body.note)  # 푼 사람은 로그인한 운영자
    except LookupError as e:
        _not_found(e)


@app.get("/files/{date}/{reservation_id}/{name}", summary="탑승권·음성 파일 열기 (서명 주소만, 24시간)")
def open_file(date: str, reservation_id: str, name: str, exp: str | None = None, sig: str | None = None):
    path, err = files_link.check(date, reservation_id, name, exp, sig)
    if err:
        raise HTTPException(*err)
    real = service.FILES_DIR / date / reservation_id / name
    if not real.is_file():
        raise HTTPException(404, "파일이 아직 없어요. 탑승권 만들기를 먼저 눌러 주세요")
    return FileResponse(real)


# ---------- ⑥ 운행 기록 (기사 탑승 확인) ----------
@app.post("/trip-logs", summary="기사: 승객 탑승 확인 → 운행 기록 + 보호자 알림 [기사·운영자]")
def add_trip_log(body: TripLogIn, user=Depends(current_user)):
    _guard(access.need_role, user, "driver", "operator")
    driver_id = user["uid"]
    try:
        return service.add_trip_log(body.date, body.trip_id, body.reservation_id, body.event, driver_id)
    except ValueError as e:
        raise HTTPException(400, str(e))
    except LookupError as e:
        _not_found(e)


@app.get("/trip-logs", summary="운행 기록 보기 [운영자·기사: 전체 / 어르신·보호자: 내 가족]")
def trip_logs(date: str | None = None, trip_id: str | None = None, reservation_id: str | None = None,
              user=Depends(current_user)):
    rows = service.list_trip_logs(date=date, trip_id=trip_id, reservation_id=reservation_id)
    return _guard(access.filter_trip_logs, user, rows)


@app.get("/drivers", summary="차량별 기사 연락처 (로그인 필요)")
def drivers(user=Depends(current_user)):
    _guard(access.need_login, user)
    return service.driver_contacts()


# ---------- 휴대폰 푸시 기기 등록 (notify.py) ----------
class PushTokenIn(BaseModel):
    token: str                # 앱이 Firebase Messaging 에서 받은 기기 토큰
    platform: str = "web"     # web / android / ios


@app.post("/push-tokens", summary="앱: 이 기기로 푸시 받기 등록 (로그인 필요)")
def push_token_add(body: PushTokenIn, user=Depends(current_user)):
    _guard(access.need_login, user)
    try:
        return notify.register_token(user, body.token, body.platform)
    except ValueError as e:
        raise HTTPException(400, str(e))


@app.delete("/push-tokens", summary="앱: 로그아웃할 때 이 기기 푸시 끄기")
def push_token_remove(body: PushTokenIn, user=Depends(current_user)):
    _guard(access.need_login, user)
    return notify.unregister_token(user, body.token)


# ---------- 차량 위치 (location.py: 최근 1건만 · 운행 끝나면 삭제) ----------
class LocationIn(BaseModel):
    date: str        # 오늘 2026-11-30
    trip_id: str     # 지금 하는 운행
    lat: float       # 위도 37.34
    lng: float       # 경도 127.92

    model_config = {"json_schema_extra": {"examples": [
        {"date": "2026-11-30", "trip_id": "2026-11-30_H1_A_out_1", "lat": 37.3422, "lng": 127.9202}]}}


@app.post("/vehicles/{vehicle}/location", summary="기사: 지금 차 위치 보내기 (운행 중만, 최근 1건 덮어쓰기) [그 차 기사]")
def vehicle_location(vehicle: str, body: LocationIn, user=Depends(current_user)):
    return _guard(location.save, user, vehicle, body.date, body.trip_id, body.lat, body.lng)


@app.delete("/vehicles/{vehicle}/location", summary="기사: 운행 끝 → 차 위치 지우기 [그 차 기사·운영자]")
def vehicle_location_end(vehicle: str, user=Depends(current_user)):
    return _guard(location.end, user, vehicle)


@app.get("/locations/my-elder", summary="보호자: 연결된 어르신이 지금 탄 차 위치 (탄 경우만) [보호자]")
def my_elder_location(user=Depends(current_user)):
    return _guard(location.my_elder, user)


# ---------- A 2주차: AI 운영 매니저 · 영수증 판독 ----------
# (A 재서가 작성한 코드 그대로: ai_reader/docs/for_D_server.md. service를 import한 뒤라 ai_reader 경로가 잡혀 있음)
# 매니저로 만든 계획은 /manager/{date}/approve 로 승인해야 안내문이 발송 대기열에서 나감 (/plans/{date}/approve 는 승인만 기록)
from ai_reader import after_visit, run_manager  # noqa: E402
from ai_reader.manager import approve as manager_approve, reject as manager_reject  # noqa: E402


class ManagerIn(BaseModel):
    request: str

    model_config = {"json_schema_extra": {"examples": [{"request": "내일 운행 계획 만들어줘"}]}}


class ReceiptTextIn(BaseModel):
    text: str
    reservation_id: str | None = None
    user_id: str | None = None
    done_time: str | None = None   # 영수증에 수납 시각이 없을 때 (사진 올린 시각 등)

    model_config = {"json_schema_extra": {"examples": [{
        "text": "원주세브란스기독병원 진료비 영수증\n진료일자 2026-11-20 소화기내과\n수납일시 2026-11-20 13:42\n"
                "다음 진료 예약: 2026-12-03(목) 오전 10:30",
        "user_id": "u_test",
    }]}}


@app.post("/manager", summary="A: AI 운영 매니저 - 요청 한 줄로 계획·안내문을 승인 대기로 [운영자]")
def manager(body: ManagerIn, user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    r = run_manager(body.request)
    r.pop("log", None)
    return labels.readable(r)


@app.post("/manager/{date}/approve", summary="A: 매니저 계획 승인 → 승인 대기 안내 발송 [운영자]")
def manager_approve_api(date: str, operator_id: str = "operator", user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    try:
        return labels.readable(manager_approve(date, user["uid"]))
    except (LookupError, ValueError) as e:
        _not_found(e)


@app.post("/manager/{date}/reject", summary="A: 매니저 계획 반려 [운영자]")
def manager_reject_api(date: str, reason: str = "", operator_id: str = "operator", user=Depends(current_user)):
    _guard(access.need_role, user, "operator")
    try:
        return manager_reject(date, reason, user["uid"])
    except LookupError as e:
        _not_found(e)


def _receipt_owner(user, reservation_id, user_id):
    """영수증 주인 확인: 예약 번호가 있으면 그 예약, 없으면 user_id(비우면 본인)."""
    if reservation_id:
        r = _guard(access.need_reservation, user, reservation_id)
        return r.get("user_id")
    return _guard(access.user_id_for_write, user, user_id)


@app.post("/receipts/text", summary="A: 영수증 글자 → 진료 확인 → 귀가 확정 → 다음 예약 자동 등록 [본인·가족·운영자]")
def receipt_text(body: ReceiptTextIn, user=Depends(current_user)):
    uid = _receipt_owner(user, body.reservation_id, body.user_id)
    return after_visit(body.text, reservation_id=body.reservation_id, user_id=uid,
                       done_time=body.done_time)


# ---------- A: 사진 판독 (LLM 키가 있을 때만 동작) ----------
# (A 재서가 작성한 코드 그대로: ai_reader/docs/for_D_server.md '사진 판독 주소')
# 키가 없으면 422 + "사진 판독이 아직 켜져 있지 않아요. \"글자로 입력\"을 써 주세요." → 앱은 그대로 보여 주면 됨
from fastapi import File, Form, UploadFile  # noqa: E402
from ai_reader import PhotoReadingUnavailable, read_photo  # noqa: E402
# 키가 없으면 무료 OCR(Tesseract)로 읽음. OCR 이 자신 없게 읽은 숫자가 있으면 '확인 필요' (D, 12/2)
UNSURE_NOTE = "사진 글자가 흐린 곳이 있어요 ({}): 날짜·시각을 한 번 더 확인해 주세요"


@app.post("/reservations/photo", summary="① 예약 문자·안내지 사진 → 글자 → 판독 → 저장")
async def add_by_photo(file: UploadFile = File(...), user_id: str | None = Form(None),
                       pickup_stop: str | None = Form(None), user=Depends(current_user)):
    uid = _guard(access.user_id_for_write, user, user_id)
    data = await file.read()
    try:
        photo = read_photo(data)
    except PhotoReadingUnavailable as e:
        raise HTTPException(422, str(e))
    extra = [UNSURE_NOTE.format(", ".join(photo["unsure"][:3]))] if photo["unsure"] else []
    family = not access.is_operator(user)  # 어르신·보호자가 올린 예약: 운영자에게 알림 + 사진 같이 (잘 읽히면 확정)
    r = service.add_reservation_from_text(photo["text"], uid, _pickup_for(uid, pickup_stop),
                                          extra_reasons=extra, by_family=family)
    if family and service.save_reservation_photo(r["reservation_id"], uid, data):
        r["has_photo"] = True
    if family:
        _tell_operators(r)
    return labels.readable({**r, "read_by": photo["engine"]})


@app.post("/receipts/photo", summary="A: 영수증 사진 → 진료 확인 → 귀가 확정 → 다음 예약 자동 등록")
async def receipt_photo(file: UploadFile = File(...), user_id: str | None = Form(None),
                        reservation_id: str | None = Form(None), done_time: str | None = Form(None),
                        user=Depends(current_user)):
    uid = _receipt_owner(user, reservation_id, user_id)
    try:
        photo = read_photo(await file.read())
    except PhotoReadingUnavailable as e:
        raise HTTPException(422, str(e))
    rep = after_visit(photo["text"], reservation_id=reservation_id, user_id=uid, done_time=done_time)
    rep["read_by"] = photo["engine"]
    if photo["unsure"]:  # 흐린 사진: 자동 등록된 다음 예약도 운영자가 보고 확정
        note = UNSURE_NOTE.format(", ".join(photo["unsure"][:3]))
        rep.setdefault("issues", []).append(note)
        rep["status"] = "확인 필요"
        nxt = rep.get("next_reservation")
        if nxt and nxt.get("status") == "확정":
            reasons = (nxt.get("check_reasons") or []) + [note]
            service.get_store().update("reservations", nxt["reservation_id"],
                                       {"status": "확인 필요", "check_reasons": reasons})
            rep["next_reservation"] = {**nxt, "status": "확인 필요", "check_reasons": reasons}
    return rep
