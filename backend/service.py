"""백엔드가 하는 일 (통로). A·B의 함수를 불러서 창고에 저장한다.

1. 예약:   글자 -> A read_text() -> 모양 맞추기 + 검증 -> reservations
2. 계획:   날짜 -> 그날 예약 -> B make_plan() -> plans (승인 대기 -> 승인됨)
3. 영수증: 진료 끝난 시각 -> B confirm_return() -> plans 갱신 -> 바뀐 사람 안내문 다시
4. 재계획: 추가검사·지연·결행 -> B replan() -> plans 갱신 -> 바뀐 사람 안내문 다시
5. 안내물: 계획 -> A make_guide() / make_ticket_pdf() / make_voice() -> notifications, files/

FastAPI 없이도 이 파일만으로 돌릴 수 있다 (test_flow.py 참고).
"""
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "dispatch"))   # B
sys.path.insert(0, str(ROOT / "ai_reader"))  # A

from planner import confirm_return, make_plan, replan  # noqa: E402  (B)
from travel import HOSPITAL_BY_NAME, STOPS            # noqa: E402  (B)
from ai_reader import make_guide, make_ticket_pdf, make_voice, read_text  # noqa: E402  (A)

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
            if old.get("hospital") == r.get("hospital") and old.get("status") != "취소":
                reasons.append(f"같은 날 같은 병원 중복 예약 ({old['reservation_id']})")
                break
    return reasons


def add_reservation_from_text(text, user_id, pickup_stop, today=None, use_llm=True):
    """글자 입력 -> A 판독 -> 모양 맞추기 -> 검증 -> 저장."""
    store = get_store()
    a = read_text(text, today=today, use_llm=use_llm)
    r = to_reservation(a, user_id, pickup_stop)
    r["check_reasons"] += _backend_checks(r, store)
    r["status"] = "확인 필요" if (a.get("status") != "정상" or r["check_reasons"]) else "확정"
    r["created_at"] = now_iso()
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


def set_reservation_status(reservation_id, status, operator_id="operator"):
    """운영자가 '확인 필요'를 직접 보고 확정/취소."""
    store = get_store()
    if store.get("reservations", reservation_id) is None:
        return None
    store.update("reservations", reservation_id,
                 {"status": status, "checked_by": operator_id, "checked_at": now_iso()})
    return store.get("reservations", reservation_id)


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
            store.put("notifications", f"{date}_{rid}_{target}", doc)
            made.append(doc)
    return made


def list_notifications(date=None, reservation_id=None, target=None):
    return get_store().find("notifications", date=date, reservation_id=reservation_id, target=target)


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
