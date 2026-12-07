"""탑승 이틀 전·하루 전 미리 알림 (어르신·보호자).

- 대상: 모레·내일 '확정' 예약. 어르신 본인 + 연결된 보호자 (앱 알림함 + 휴대폰 푸시)
- 문구: 운행 계획이 승인돼 차 시간이 정해졌으면 "몇 시 어디서 타세요", 아니면 "차 시간은 정해지면 알려 드려요"
  하루 전에는 준비물(금식 등)·보호자 동행도 같이
- 한 예약·한 번(이틀 전/하루 전)·한 사람에 한 번만: notifications/{날짜}_{예약}_D2_senior 같은 문서가 있으면 건너뜀
- 언제 보내나: 한국 시각 09:00~20:00 사이에
    ① 서버에 요청이 들어올 때 30분에 한 번씩 자동으로 확인 (main.py)
    ② 또는 POST /reminders/run (운영자) · GET /reminders/run?key=… (외부 예약 실행용, 환경변수 REMINDER_KEY)
  무료 서버는 15분 동안 아무도 안 쓰면 잠들어서, 매일 아침 한 번 깨워 주는 외부 예약 실행을 걸어 두면 확실함
"""
from datetime import datetime, timedelta, timezone

import notify
import service
from store import get_store, now_iso

KST = timezone(timedelta(hours=9))
SEND_FROM, SEND_UNTIL = 9, 20  # 이 시각(한국) 사이에만 보냄 (밤에 알림 안 가게)
KINDS = {2: ("D2", "모레"), 1: ("D1", "내일")}
WEEK = "월화수목금토일"


def _ampm(hm):
    try:
        h, m = map(int, hm.split(":"))
    except (ValueError, AttributeError):
        return hm or ""
    return f"{'오전' if h < 12 else '오후'} {h if h <= 12 else h - 12}:{m:02d}"


def _day(date):
    d = datetime.strptime(date, "%Y-%m-%d")
    return f"{d.month}월 {d.day}일({WEEK[d.weekday()]})"


def _messages(r, ride, when_word, days):
    """(어르신용, 보호자용) 문구."""
    name = (get_store().get("users", r["user_id"]) or {}).get("name", "어르신")
    day = f"{when_word} {_day(r['date'])}"
    visit = f"{_ampm(r.get('time'))} {r.get('hospital') or '병원'} 진료"
    if ride.get("pickup_time"):
        car = f"{_ampm(ride['pickup_time'])}에 {ride.get('pickup_place') or '타는 곳'}에서 셔틀을 타세요."
    elif ride.get("fallback"):
        car = "셔틀 대신 다른 방법으로 모셔요. 운영센터에서 연락드려요."
    else:
        car = "차 시간은 정해지면 알려 드려요."
    extra = []
    if days == 1:
        extra += list(r.get("prep") or [])[:2]
        if r.get("need_companion"):
            extra.append("보호자와 함께 오세요")
    tail = (" 준비: " + ", ".join(extra) + ".") if extra else ""
    senior = f"{name} 님, {day} {visit}가 있어요. {car}{tail}"
    guardian = f"{name} 님은 {day} {visit}가 있어요. {car}{tail}"
    return senior, guardian


def run_due(now=None):
    """보낼 때가 된 미리 알림을 보냄 → {"sent": n, "skipped": n, "details": [...]}"""
    now = now or datetime.now(KST)
    store = get_store()
    out = {"sent": 0, "skipped": 0, "details": []}
    for days, (code, word) in KINDS.items():
        date = (now + timedelta(days=days)).strftime("%Y-%m-%d")
        plan = store.get("plans", date)
        rides = service._rides(plan) if plan and plan.get("status") == "승인됨" else {}
        for r in store.find("reservations", date=date, status="확정"):
            rid = r["reservation_id"]
            senior, guardian = _messages(r, rides.get(rid, {}), word, days)
            for target, msg in (("senior", senior), ("guardian", guardian)):
                nid = f"{date}_{rid}_{code}_{target}"
                if store.get("notifications", nid) is not None:
                    out["skipped"] += 1
                    continue
                note = {"reservation_id": rid, "date": date, "target_user_id": r["user_id"], "target": target,
                        "type": "미리알림", "remind": code, "message": msg, "written_by": "template",
                        "file_url": "", "created_at": now_iso()}
                res = notify.send_notification(note)
                note.update(sent=res["ok"], send_status="보냄" if res["ok"] else "실패",
                            send_detail=res.get("detail", ""), sent_at=now_iso())
                store.put("notifications", nid, note)  # 실패(보호자 없음 등)도 남겨서 다시 안 보냄
                out["sent"] += int(res["ok"])
                out["details"].append({"id": nid, "ok": res["ok"], "detail": res.get("detail", "")})
    return out


_last = {"at": None}


def claim(now=None, every_min=30):
    """요청이 들어올 때 부름: 한국 시각 09~20시이고 마지막 확인 뒤 30분이 지났으면 True (그때만 run_due)."""
    now = now or datetime.now(KST)
    if not (SEND_FROM <= now.hour < SEND_UNTIL):
        return False
    if _last["at"] and now - _last["at"] < timedelta(minutes=every_min):
        return False
    _last["at"] = now
    return True


def maybe_run(now=None, every_min=30):
    return run_due(now) if claim(now, every_min) else None
