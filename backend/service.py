"""백엔드가 하는 일 (통로). A·B의 함수를 불러서 창고에 저장한다.

1. 예약:   글자 -> A read_text() -> 모양 맞추기 + 검증 -> reservations
2. 계획:   날짜 -> 그날 예약 -> B make_plan() -> plans (승인 대기 -> 승인됨)
3. 영수증: 진료 끝난 시각 -> B confirm_return() -> plans 갱신 -> 바뀐 사람 안내문 다시
4. 재계획: 추가검사·지연·결행 -> B replan() -> plans 갱신 -> 바뀐 사람 안내문 다시
5. 안내물: 계획 -> A make_guide() / make_ticket_pdf() / make_voice() -> notifications, files/
6. 운행 기록: 기사 탑승 확인 -> trip_logs + 보호자 탑승 알림(notifications)

FastAPI 없이도 이 파일만으로 돌릴 수 있다 (test_flow.py 참고).
"""
import re
import sys
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "dispatch"))   # B
sys.path.insert(0, str(ROOT / "ai_reader"))  # A

from planner import confirm_return, make_plan, replan  # noqa: E402  (B)
from travel import HOSPITAL_BY_NAME, STOPS            # noqa: E402  (B)
from ai_reader import make_guide, make_ticket_pdf, make_voice, read_text  # noqa: E402  (A)
from ai_reader.card import make_next_visit_card                           # noqa: E402  (A)

from store import BACKEND_DIR, get_store, now_iso  # noqa: E402

FILES_DIR = BACKEND_DIR / "files"   # 탑승권 PDF·음성 파일 (Storage 대신 서버 폴더)
GUIDE_TARGETS = ("senior", "guardian", "driver")


# ---------- 1. 예약 ----------
def to_reservation(a, user_id, pickup_stop, doc_type="예약 문자"):
    """A의 판독 결과 -> 공통 스키마 + B가 받는 모양.

    - visit_date/visit_time -> date/time, A의 "정상" -> "확정"
    - 진료과(department)·진료 이름(purpose)·원문(source_text)은 저장하지 않음 (계획서: 민감정보 저장 안 함)
      대신 안내문에 필요한 '수면·마취 여부'만 sedation 으로 남김
    """
    text = (a.get("source_text") or "") + (a.get("purpose") or "")
    return {
        "reservation_id": "r" + uuid.uuid4().hex[:8],
        "user_id": user_id,
        "pickup_stop": pickup_stop,
        "hospital": a.get("hospital"),
        "date": a.get("visit_date"),
        "time": a.get("visit_time"),
        "doc_type": doc_type,
        "prep": list(a.get("prep") or []),
        "need_companion": bool(a.get("need_companion")),
        "need_fasting": bool(a.get("need_fasting")),
        "sedation": any(w in text for w in ("수면", "마취", "진정")),
        "stay_hours": a.get("stay_hours") or 2.0,
        "confidence": a.get("confidence", 0),
        "read_by": a.get("source"),             # llm / rule
        "check_reasons": list(a.get("issues") or []),
    }


def _backend_checks(r, store):
    """A가 안 보는 것만 백엔드가 추가로 본다."""
    reasons = []
    if r.get("hospital") and r["hospital"] not in HOSPITAL_BY_NAME:
        reasons.append("배차 대상 병원이 아님")
    if r.get("pickup_stop") not in STOPS:
        reasons.append("등록되지 않은 탑승 거점")
    if r.get("date"):
        for old in store.find("reservations", date=r["date"], user_id=r["user_id"]):
            if old.get("reservation_id") == r.get("reservation_id"):
                continue  # 고치는 중인 자기 자신
            if old.get("hospital") == r.get("hospital") and old.get("status") != "취소":
                reasons.append(f"같은 날 같은 병원 중복 예약 ({old['reservation_id']})")
                break
    return reasons


def add_reservation_from_text(text, user_id, pickup_stop, today=None, use_llm=True, extra_reasons=(), by_family=False):
    """글자 입력 -> A 판독 -> 모양 맞추기 -> 검증 -> 저장. extra_reasons: 사진이 흐림 등 밖에서 본 확인할 점.

    by_family=True (어르신·보호자가 직접 넣은 예약): 잘 읽히면 그대로 확정, 운영자 '새 접수' 목록에 뜨게 seen=False.
    """
    store = get_store()
    a = read_text(text, today=today, use_llm=use_llm)
    r = to_reservation(a, user_id, pickup_stop)
    r["check_reasons"] += _backend_checks(r, store)
    # 그날 운행 계획을 이미 승인했으면(일부 운행 승인 포함) 새 예약은 차에 자동으로 안 들어감 → 운영자가 정함 (C, 12/7)
    plan = store.get("plans", r["date"]) if r.get("date") else None
    if plan and (plan.get("status") == "승인됨" or (store.get("trip_approvals", r["date"]) or {}).get("trips")):
        r["check_reasons"].append("운행 계획 확정 후 접수: 차에 넣을지(전화 안내·대체 수단) 운영자가 정해요")
    # 남용 방지 ③ (A abuse.py): 영수증 불일치가 반복된 어르신은 운영자가 보고 확정. 병원 이용을 막지는 않음
    flag = (store.get("users", user_id) or {}).get("receipt_flag")
    if flag:
        r["check_reasons"].append(f"영수증 불일치 반복({flag.get('count')}회): 운영자 확인 후 확정")
    r["check_reasons"] += list(extra_reasons)
    r["status"] = "확인 필요" if (a.get("status") != "정상" or r["check_reasons"]) else "확정"
    r["created_at"] = now_iso()
    if by_family:
        r.update(submitted_by="family", seen=False)  # 운영자가 [확인했어요] 누르면 seen=True
    store.put("reservations", r["reservation_id"], r)
    return r


def add_reservations(rows):
    """이미 판독된 예약 목록을 그대로 저장 (B의 가짜 데이터 넣을 때)."""
    store = get_store()
    for r in rows:
        store.put("reservations", r["reservation_id"], {**r, "created_at": now_iso()})
    return len(rows)


FAKE_FAMILY = "김이박최정강조윤장임"
FAKE_GIVEN = ["순자", "영자", "말순", "옥순", "정자", "춘자", "복순", "길순", "점례", "분이"]


def add_fake_users(user_ids):
    """테스트용 가짜 어르신 이름 (로그인 붙기 전까지 안내문 이름 채우기). 실제 개인정보 아님."""
    store = get_store()
    for i, uid in enumerate(sorted(set(user_ids))):
        if store.get("users", uid) is None:
            name = FAKE_FAMILY[i % len(FAKE_FAMILY)] + FAKE_GIVEN[(i // len(FAKE_FAMILY) + i) % len(FAKE_GIVEN)]
            store.put("users", uid, {"name": name, "roles": {"elder": "approved"}, "fake": True,
                                     "created_at": now_iso()})
    return len(user_ids)


def list_reservations(date=None, status=None):
    return get_store().find("reservations", date=date, status=status)


# ---------- 예약 사진 (운영자 확인용) ----------
# 어르신이 찍어 올린 예약증 사진을 운영자가 판독 결과와 같이 볼 수 있게 잠깐 보관.
# - 진료 정보가 담긴 민감한 사진이라: 예약을 취소하거나 진료일이 지나면 지우고, 늦어도 14일 뒤 지움
# - Firestore 문서 1MB 한도 → 긴 변 1600px JPEG 로 줄여 700KB 아래로 (opencv 없으면 원본이 작을 때만)
PHOTO_COL = "reservation_photos"
PHOTO_DAYS = 14
PHOTO_MAX = 700_000


def _shrink_photo(data):
    try:
        import cv2
        import numpy as np
    except ImportError:
        return data if len(data) <= PHOTO_MAX else None
    img = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)
    if img is None:
        return None
    for side, q in ((1600, 75), (1280, 65), (1024, 55)):
        h, w = img.shape[:2]
        f = min(1.0, side / max(h, w))
        small = cv2.resize(img, None, fx=f, fy=f, interpolation=cv2.INTER_AREA) if f < 1 else img
        ok, buf = cv2.imencode(".jpg", small, [cv2.IMWRITE_JPEG_QUALITY, q])
        if ok and len(buf) <= PHOTO_MAX:
            return buf.tobytes()
    return None


def save_reservation_photo(reservation_id, user_id, data):
    """예약증 사진 저장 → True. 너무 크거나 사진이 아니면 False (예약은 그대로)."""
    import base64

    small = _shrink_photo(data) if data else None
    if not small:
        return False
    store = get_store()
    store.put(PHOTO_COL, reservation_id, {"reservation_id": reservation_id, "user_id": user_id,
                                          "content_type": "image/jpeg", "created_at": now_iso(),
                                          "data": base64.b64encode(small).decode("ascii")})
    store.update("reservations", reservation_id, {"has_photo": True})
    return True


def get_reservation_photo(reservation_id):
    """→ (바이트, 종류) 또는 None. 14일 지났거나 진료일이 지났거나 취소된 예약의 사진은 지움."""
    import base64

    store = get_store()
    doc = store.get(PHOTO_COL, reservation_id)
    if not doc:
        return None
    r = store.get("reservations", reservation_id) or {}
    try:
        old = datetime.fromisoformat(doc["created_at"]) < datetime.now(timezone.utc) - timedelta(days=PHOTO_DAYS)
    except (KeyError, ValueError):
        old = False
    today = datetime.now(timezone(timedelta(hours=9))).strftime("%Y-%m-%d")
    if old or r.get("status") == "취소" or (r.get("date") and r["date"] < today):
        delete_reservation_photo(reservation_id)
        return None
    return base64.b64decode(doc["data"]), doc.get("content_type", "image/jpeg")


def delete_reservation_photo(reservation_id):
    store = get_store()
    if store.get(PHOTO_COL, reservation_id) is not None:
        store.delete(PHOTO_COL, reservation_id)
    if (store.get("reservations", reservation_id) or {}).get("has_photo"):
        store.update("reservations", reservation_id, {"has_photo": False})


def set_reservation_status(reservation_id, status, operator_id="operator"):
    """운영자가 '확인 필요'를 직접 보고 확정/취소."""
    store = get_store()
    if store.get("reservations", reservation_id) is None:
        return None
    store.update("reservations", reservation_id,
                 {"status": status, "checked_by": operator_id, "checked_at": now_iso()})
    return store.get("reservations", reservation_id)


EDITABLE = ("date", "time", "prep", "need_companion", "need_fasting", "stay_hours", "doc_type", "pickup_stop")


def update_reservation(reservation_id, fields, operator_id="operator"):
    """운영자가 '확인 필요' 예약을 원본 서류와 비교해 고친 뒤 확정.

    고칠 수 있는 칸만(EDITABLE) 바꾼다. 진료과·진료 이름은 저장하지 않으므로 받지 않음.
    백엔드 검사(거점·중복·병원)에 걸리면 ValueError → 저장하지 않음.
    """
    store = get_store()
    old = store.get("reservations", reservation_id)
    if old is None:
        return None
    changes = {k: fields[k] for k in EDITABLE if fields.get(k) is not None}
    if "date" in changes and not re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(changes["date"])):
        raise ValueError(f"날짜 모양이 틀려요: {changes['date']} (예: 2026-11-20)")
    if "time" in changes and not re.fullmatch(r"\d{2}:\d{2}", str(changes["time"])):
        raise ValueError(f"시각 모양이 틀려요: {changes['time']} (예: 10:30)")
    new = {**old, **changes}
    problems = _backend_checks(new, store)
    if problems:
        raise ValueError("고친 내용으로 확정할 수 없어요: " + ", ".join(problems))
    new.update(status="확정", check_reasons=[], checked_by=operator_id, checked_at=now_iso(),
               edited_fields=sorted(changes))
    store.put("reservations", reservation_id, new)
    return new


# ---------- 2. 운행 계획 ----------
def create_plan(date):
    """그날 예약으로 운행 계획을 만들고 plans/{date} 에 '승인 대기'로 저장."""
    store = get_store()
    plan = make_plan(store.find("reservations", date=date))  # B: '확정'만 배차
    doc = {"date": date, "status": "승인 대기", "created_at": now_iso(), "history": [], **plan}
    store.put("plans", date, doc)
    return doc


def get_plan(date):
    return get_store().get("plans", date)


def plan_for_view(date):
    """화면용 운행 계획: 탑승자마다 이름(name)을 붙여서 돌려준다. 창고의 계획은 그대로 둔다."""
    plan = get_plan(date)
    if plan is None:
        return None
    store = get_store()
    names = {}
    for t in plan.get("trips", []):
        for s in t.get("stops", []):
            for rd in s.get("riders", []):
                uid = rd.get("user_id")
                if uid and uid not in names:
                    names[uid] = (store.get("users", uid) or {}).get("name", "")
                rd["name"] = names.get(uid, "")
    return plan


def driver_contacts():
    """차량별 기사 연락처 {V1: {name, phone}}. 승인된 기사 중 차량을 고른 사람만."""
    out = {}
    for u in get_store().find("users"):
        if (u.get("roles") or {}).get("driver") == "approved" and u.get("vehicle"):
            out[u["vehicle"]] = {"name": u.get("name", ""), "phone": u.get("phone", "")}
    return out


def approve_plan(date, operator_id="operator"):
    store = get_store()
    if store.get("plans", date) is None:
        return None
    store.update("plans", date, {"status": "승인됨", "approved_by": operator_id, "approved_at": now_iso()})
    return store.get("plans", date)


def _save_new_plan(date, old, new_plan, message):
    keep = {k: old[k] for k in ("date", "status", "created_at", "approved_by", "approved_at") if k in old}
    history = old.get("history", []) + [{"at": now_iso(), "message": message}]
    doc = {**keep, "history": history, "updated_at": now_iso(), **new_plan}
    get_store().put("plans", date, doc)
    return doc


def _need_plan(date):
    plan = get_plan(date)
    if plan is None:
        raise LookupError(f"{date} 운행 계획이 없어요. 먼저 계획을 만드세요.")
    return plan


# ---------- 3. 영수증 ----------
def receipt(date, reservation_id, done_time, today=None):
    """영수증(진료 끝난 시각) -> 귀가 회차 확정/변경 -> 바뀐 사람 안내문 다시 만들기."""
    plan = _need_plan(date)
    res = confirm_return(plan, reservation_id, done_time)  # B
    msg = f"{reservation_id} 영수증 {done_time} → 귀가 {res['before_round']} → {res['after_round']} ({res['status']})"
    _save_new_plan(date, plan, res["plan"], msg)
    affected = sorted({c["reservation_id"] for c in res["changes"]})
    guides = make_guides(date, only=affected, kind="변경안내", today=today) if affected else []
    return {"status": res["status"], "before_round": res["before_round"], "after_round": res["after_round"],
            "changes": res["changes"], "affected": affected, "guides": len(guides), "message": msg}


# ---------- 4. 재계획 ----------
def apply_event(date, event, today=None):
    """추가검사·진료지연·결행 -> 계획 다시 -> 바뀐 사람 안내문 다시 만들기."""
    plan = _need_plan(date)
    res = replan(plan, event)  # B
    _save_new_plan(date, plan, res["plan"], res["message"])
    guides = make_guides(date, only=res["affected"], kind="변경안내", today=today) if res["affected"] else []
    return {"message": res["message"], "changes": res["changes"], "affected": res["affected"],
            "guides": len(guides)}


# ---------- 5. 안내물 ----------
def _rides(plan):
    """예약번호 -> {가는 편 탑승 시각·장소·차량, 귀가 회차, 대체 수단}"""
    rides = {}
    for t in plan["trips"]:
        for s in t["stops"]:
            for rd in s["riders"]:
                info = rides.setdefault(rd["reservation_id"], {})
                if t["direction"] == "가는편":
                    info.update(pickup_time=s["time"], pickup_place=s["stop_name"], vehicle=t["vehicle"])
                elif rd.get("confirmed"):
                    # B 규칙: "진료 끝" 호출(영수증)로 약속된 귀가만 안내한다. 호출 전 예상 시각은 알려 주지 않음
                    # return_time = 마을에 내리는 시각 (A 안내문: "집에는 ~쯤 돌아와요")
                    info.update(return_time=s["time"], return_round=t["depart_time"], return_vehicle=t["vehicle"])
                else:
                    info.update(return_expected=s["time"])  # 예상값: 안내문에는 넣지 않음
    for f in plan.get("fallback", []):
        rides.setdefault(f["reservation_id"], {})["fallback"] = f["reason"]
    return rides


def _for_a(r, ride, store):
    """창고의 예약 + 배차 결과 -> A의 make_guide 가 받는 (reservation, plan)."""
    user = store.get("users", r["user_id"]) or {}
    reservation = {
        "senior_name": user.get("name", "어르신"),
        "village": STOPS.get(r.get("pickup_stop"), {}).get("name"),
        "hospital": r.get("hospital"),
        "visit_date": r.get("date"),
        "visit_time": r.get("time"),
        "prep": r.get("prep", []),
        "need_companion": r.get("need_companion"),
        "need_fasting": r.get("need_fasting", any("금식" in p for p in r.get("prep", []))),
        "stay_hours": r.get("stay_hours"),
        "source_text": "수면" if r.get("sedation") else "",
        "status": "정상",
    }
    plan = {
        "ticket_no": f"T-{r['date'][5:].replace('-', '')}-{r['reservation_id'][-4:]}",
        "pickup_at": f"{r['date']}T{ride['pickup_time']}" if ride.get("pickup_time") else None,
        "pickup_place": ride.get("pickup_place"),
        "return_at": f"{r['date']}T{ride['return_time']}" if ride.get("return_time") else None,
        "vehicle_no": ride.get("vehicle"),
        "guardian_waiting": bool(r.get("need_companion")),
        "notes": [ride["fallback"]] if ride.get("fallback") else [],
    }
    return reservation, plan


def make_guides(date, only=None, kind="전날안내", today=None, use_llm=True):
    """계획에 있는 사람마다 어르신·보호자·기사용 안내 문구를 만들어 notifications 에 저장."""
    store = get_store()
    plan = _need_plan(date)
    rides = _rides(plan)
    made = []
    for rid, ride in rides.items():
        if only is not None and rid not in only:
            continue
        r = store.get("reservations", rid)
        if r is None:
            continue
        reservation, a_plan = _for_a(r, ride, store)
        for target in GUIDE_TARGETS:
            g = make_guide(reservation, a_plan, target, today=today, use_llm=use_llm, return_meta=True)  # A
            doc = {
                "reservation_id": rid,
                "date": date,
                "target_user_id": r["user_id"],   # 보호자·기사 연결은 로그인 붙일 때 채움
                "target": target,
                "type": kind,
                "message": g["text"],
                "written_by": g["source"],        # llm / template
                "file_url": "",
                "sent": False,
                "created_at": now_iso(),
            }
            doc_id = f"{date}_{rid}_{target}"
            # 가족에게 이미 보인 안내(보낸 전날안내·변경안내)는 덮어쓰기 전에 따로 남김 → 알림함에서 안 사라짐 (C, 12/7)
            old = store.get("notifications", doc_id)
            if old and (old.get("sent") or old.get("send_status") == "보냄"
                        or (old.get("type") not in (None, "전날안내") and not old.get("send_status"))):
                stamp = (old.get("sent_at") or old.get("created_at") or now_iso())[11:19].replace(":", "")
                store.put("notifications", f"{doc_id}_{old.get('type') or '안내'}_{stamp}", {**old, "archived": True})
            store.put("notifications", doc_id, doc)
            made.append(doc)
    return made


def list_notifications(date=None, reservation_id=None, target=None):
    return get_store().find("notifications", date=date, reservation_id=reservation_id, target=target)


# ---------- 6. 운행 기록 (기사 탑승 확인) ----------
LOG_EVENTS = ("승차", "하차", "미탑승", "취소")
KST = timezone(timedelta(hours=9))


def add_trip_log(date, trip_id, reservation_id, event, driver_id="driver"):
    """기사가 승객을 눌러 탑승 확인 → trip_logs 저장 + 보호자 알림(승차·하차).

    한 운행·한 승객당 문서 1개 (마지막 상태만 남김). 잘못 눌러 되돌리면 event="취소".
    가는 편 '미탑승' → B replan "안나오심": 그 어르신만 가는 편·귀가에서 빠지고(다른 사람 시각·차량 그대로)
    보호자에게 알림. 잘못 눌러 '취소'하면 B replan "복구"로 원래 자리로 되돌림.
    """
    if event not in LOG_EVENTS:
        raise ValueError(f"event 는 {', '.join(LOG_EVENTS)} 중 하나예요: {event}")
    store = get_store()
    plan = _need_plan(date)
    log_id = f"{date}_{trip_id}_{reservation_id}"
    before = store.get("trip_logs", log_id) or {}
    if event == "취소" and before.get("event") == "미탑승" and before.get("replanned"):
        return _undo_no_show(date, plan, before, driver_id, store)   # 계획에서 빠진 사람이라 아래 확인 전에 처리
    trip = next((t for t in plan.get("trips", []) if t.get("trip_id") == trip_id), None)
    if trip is None:
        raise LookupError(f"{date} 계획에 없는 운행: {trip_id}")
    found = next(((s, rd) for s in trip.get("stops", []) for rd in s.get("riders", [])
                  if rd.get("reservation_id") == reservation_id), None)
    if found is None:
        raise LookupError(f"이 운행에 없는 승객: {reservation_id}")
    stop, rider = found
    doc = {
        "log_id": log_id,
        "date": date,
        "trip_id": trip_id,
        "reservation_id": reservation_id,
        "user_id": rider.get("user_id"),
        "event": event,
        "leg": trip.get("direction"),
        "place": stop.get("stop_name"),
        "vehicle": trip.get("vehicle"),
        "driver_id": driver_id,
        "time": now_iso(),
    }
    if event == "미탑승" and trip.get("direction") == "가는편":
        res = replan(plan, {"type": "안나오심", "reservation_id": reservation_id,
                            "time": datetime.now(KST).strftime("%H:%M")})  # B
        _save_new_plan(date, plan, res["plan"], f"{res['message']} (기사 미탑승)")
        doc["replanned"] = res["message"]
    store.put("trip_logs", log_id, doc)
    if event in ("승차", "하차"):
        _boarding_note(doc, trip, stop, store)
    elif doc.get("replanned"):
        _no_show_note(doc, stop, store)
    return doc


def _guardians_of(user_id, store):
    return [l["guardian_id"] for l in store.find("links", elder_id=user_id) if l.get("status") == "active"]


def _no_show_note(log, stop, store):
    """보호자에게 '정류장에 안 나오셔서 차가 먼저 출발했어요' 알림 (type=미탑승알림)."""
    name = (store.get("users", log["user_id"]) or {}).get("name", "어르신")
    hm = datetime.now(KST).strftime("%H:%M")
    msg = (f"{name} 님이 {hm}에 {stop.get('stop_name')}에 나오지 않으셔서 차가 먼저 출발했어요. "
           f"오늘 병원 셔틀은 취소됐어요. 다시 가셔야 하면 운영센터로 연락해 주세요.")
    nid = f"{log['log_id']}_미탑승"
    store.put("notifications", nid, {
        "reservation_id": log["reservation_id"], "date": log["date"], "target_user_id": log["user_id"],
        "target": "guardian", "type": "미탑승알림", "message": msg, "written_by": "template",
        "file_url": "", "sent": False, "created_at": now_iso(),
    })
    import notify
    pushed, _ = notify.push(_guardians_of(log["user_id"], store), msg,
                            data={"reservation_id": log["reservation_id"], "type": "미탑승알림"})
    if pushed:
        store.update("notifications", nid, {"pushed": pushed})


def _undo_no_show(date, plan, before, driver_id, store):
    """잘못 누른 '미탑승' 되돌리기 → B replan "복구" + 보호자 알림 지우기."""
    res = replan(plan, {"type": "복구", "reservation_id": before["reservation_id"]})  # B
    _save_new_plan(date, plan, res["plan"], f"{res['message']} (기사 미탑승 취소)")
    store.delete("notifications", f"{before['log_id']}_미탑승")
    doc = {**before, "event": "취소", "driver_id": driver_id, "time": now_iso(), "replanned": res["message"]}
    store.put("trip_logs", before["log_id"], doc)
    return doc


def _boarding_note(log, trip, stop, store):
    """보호자에게 '차 타셨어요 / 내리셨어요' 알림 (notifications, type=탑승알림)."""
    name = (store.get("users", log["user_id"]) or {}).get("name", "어르신")
    hm = datetime.now(KST).strftime("%H:%M")
    car = f"{str(log['vehicle']).lstrip('V')}호차" if str(log["vehicle"]).startswith("V") else log["vehicle"]
    if log["event"] == "하차":
        msg = f"{name} 님이 {hm}에 {stop.get('stop_name')}에서 내리셨어요."
    elif log["leg"] == "가는편":
        msg = f"{name} 님이 {hm}에 {stop.get('stop_name')}에서 병원 가는 차({car})를 타셨어요."
    else:
        msg = f"{name} 님이 {hm}에 병원에서 집에 오는 차({car})를 타셨어요. {stop.get('time')}쯤 {stop.get('stop_name')}에 내려요."
    store.put("notifications", f"{log['log_id']}_{log['event']}", {
        "reservation_id": log["reservation_id"],
        "date": log["date"],
        "target_user_id": log["user_id"],
        "target": "guardian",
        "type": "탑승알림",
        "message": msg,
        "written_by": "template",
        "file_url": "",
        "sent": False,
        "created_at": now_iso(),
    })
    # 보호자 휴대폰 푸시 (등록한 기기가 있을 때만. 실패해도 탑승 기록은 그대로)
    import notify
    guardians = [l["guardian_id"] for l in store.find("links", elder_id=log["user_id"]) if l.get("status") == "active"]
    pushed, _ = notify.push(guardians, msg, data={"reservation_id": log["reservation_id"], "type": "탑승알림"})
    if pushed:
        store.update("notifications", f"{log['log_id']}_{log['event']}", {"pushed": pushed})


def list_trip_logs(date=None, trip_id=None, reservation_id=None):
    return get_store().find("trip_logs", date=date, trip_id=trip_id, reservation_id=reservation_id)


def next_visit_card(reservation_id):
    """다음 예약 요청 카드 (병원 접수창구용, A card.py). 진료 날 들고 가서 다음 예약 잡을 때 보여 줌.

    이름은 가려서(김*자) 넣음. files/{날짜}/{예약}/card.pdf (PDF 도구가 없으면 card.html) 주소를 돌려줌.
    """
    store = get_store()
    r = store.get("reservations", reservation_id)
    if r is None:
        raise LookupError(f"없는 예약: {reservation_id}")
    user = store.get("users", r.get("user_id")) or {}
    folder = FILES_DIR / r["date"] / reservation_id
    senior = {"name": user.get("name"), "pickup_stop": r.get("pickup_stop") or user.get("pickup_stop")}
    result = {"card_url": None, "errors": []}
    try:
        pdf = make_next_visit_card(senior, folder / "card.pdf", visit_date=r["date"])  # A
        result["card_url"] = f"/files/{r['date']}/{reservation_id}/{pdf.name}"
    except Exception as e:  # PDF 변환 도구가 없으면 HTML 은 남아 있음
        result["errors"].append(str(e))
        if (folder / "card.html").exists():
            result["card_url"] = f"/files/{r['date']}/{reservation_id}/card.html"
    return result


def make_ticket(date, reservation_id, today=None, voice=True):
    """한 사람의 탑승권 PDF(+음성)를 files/ 폴더에 만들고 주소를 notifications 에 기록."""
    store = get_store()
    plan = _need_plan(date)
    ride = _rides(plan).get(reservation_id)
    r = store.get("reservations", reservation_id)
    if r is None or ride is None:
        raise LookupError(f"{date} 계획에 없는 예약: {reservation_id}")
    reservation, a_plan = _for_a(r, ride, store)
    folder = FILES_DIR / date / reservation_id
    result = {"ticket_url": None, "voice_url": None, "errors": []}

    try:
        pdf = make_ticket_pdf(reservation, a_plan, folder / "ticket.pdf", today=today)  # A
        result["ticket_url"] = f"/files/{date}/{reservation_id}/{pdf.name}"
    except Exception as e:  # PDF 변환 도구가 없으면 HTML 은 남아 있음
        result["errors"].append(str(e))
        if (folder / "ticket.html").exists():
            result["ticket_url"] = f"/files/{date}/{reservation_id}/ticket.html"

    if voice:
        text = make_guide(reservation, a_plan, "senior", today=today, use_llm=False)
        try:
            path = make_voice(text, folder / "voice.mp3")  # A
            result["voice_url"] = f"/files/{date}/{reservation_id}/{path.name}"
        except Exception as e:  # edge-tts 등 미설치
            result["errors"].append(str(e))

    note_id = f"{date}_{reservation_id}_senior"
    if store.get("notifications", note_id):
        store.update("notifications", note_id,
                     {"file_url": result["ticket_url"] or "", "voice_url": result["voice_url"] or ""})
    return result
