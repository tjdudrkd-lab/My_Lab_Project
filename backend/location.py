"""셔틀 차량 위치 (기사 휴대폰 → 서버 → 보호자).

개인정보 규칙
- 운행 중에만 받음: 오늘 날짜 · 승인된 계획 · 그 차에 배정된 운행 · 그 차 기사 본인
- 위치 기록은 쌓지 않음: vehicle_locations/{차량} 문서 1개를 계속 덮어씀 (최근 1건만)
- 운행이 끝나면 지움: 기사가 [운행 끝] → DELETE. 깜빡해도 20분 동안 새 위치가 없으면 읽을 때 지움
- 보호자는 연결된 어르신이 '지금 그 차에 타 있을 때'만 봄 (오늘 마지막 탑승 기록이 그 운행의 '승차')
- 기사는 가입할 때 '운행 중 차량 위치 수집'에 동의해야 함 (auth.py)

어기면 auth.AuthError(메시지, 400/403/404) → main.py 가 HTTP 오류로 바꿈.
"""
from datetime import datetime, timedelta, timezone

import access
import auth
from store import get_store

KST = timezone(timedelta(hours=9))
STALE_MIN = 20            # 이 시간 동안 새 위치가 없으면 운행 끝난 것으로 보고 지움
COL = "vehicle_locations"


def _now(now=None):
    return now or datetime.now(KST)


def _car(vehicle):
    v = str(vehicle)
    return f"{v[1:]}호차" if v.startswith("V") else v


def _need_driver_of(user, vehicle):
    access.need_role(user, "driver")
    if user.get("vehicle") != vehicle:
        mine = user.get("vehicle")
        raise auth.AuthError(f"{_car(vehicle)} 기사만 위치를 보낼 수 있어요"
                             + (f" (내 차량: {_car(mine)})" if mine else " (가입 정보에 운행 차량이 없어요. 운영자에게 알려 주세요)"),
                             403)
    if user.get("location_consent") is not True:
        raise auth.AuthError("차량 위치 수집에 동의한 기사만 보낼 수 있어요", 403)


def _check_point(lat, lng):
    try:
        lat, lng = float(lat), float(lng)
    except (TypeError, ValueError):
        raise auth.AuthError("위도·경도는 숫자로 보내 주세요", 400)
    if not (33.0 <= lat <= 39.0 and 124.0 <= lng <= 132.0):
        raise auth.AuthError("우리나라 안의 위치가 아니에요 (위도·경도가 바뀌지 않았는지 확인)", 400)
    return round(lat, 6), round(lng, 6)


def save(user, vehicle, date, trip_id, lat, lng, now=None):
    """기사: 지금 위치 1건 저장 (앞의 위치는 덮어씀)."""
    _need_driver_of(user, vehicle)
    lat, lng = _check_point(lat, lng)
    now = _now(now)
    if date != now.strftime("%Y-%m-%d"):
        raise auth.AuthError("오늘 운행만 위치를 보낼 수 있어요", 400)
    plan = get_store().get("plans", date)
    if plan is None or plan.get("status") != "승인됨":
        raise auth.AuthError("승인된 운행 계획이 없어요. 운행 중에만 위치를 보낼 수 있어요", 400)
    trip = next((t for t in plan.get("trips", []) if t.get("trip_id") == trip_id), None)
    if trip is None:
        raise auth.AuthError(f"오늘 계획에 없는 운행이에요: {trip_id}", 404)
    if trip.get("vehicle") != vehicle:
        raise auth.AuthError(f"이 운행은 {_car(trip.get('vehicle'))} 운행이에요", 403)
    doc = {"vehicle": vehicle, "date": date, "trip_id": trip_id, "leg": trip.get("direction"),
           "lat": lat, "lng": lng, "driver_id": user["uid"],
           "updated_at": now.isoformat(timespec="seconds")}
    get_store().put(COL, vehicle, doc)  # 차 1대당 문서 1개 → 최근 위치만 남음
    return doc


def end(user, vehicle):
    """기사(그 차)·운영자: 운행 끝 → 위치 지우기."""
    if not access.is_operator(user):
        access.need_role(user, "driver")
        if user.get("vehicle") != vehicle:
            raise auth.AuthError(f"{_car(vehicle)} 기사만 운행을 끝낼 수 있어요", 403)
    had = get_store().get(COL, vehicle) is not None
    get_store().delete(COL, vehicle)
    return {"ok": True, "vehicle": vehicle, "deleted": had}


def _fresh(vehicle, now):
    """지금 쓸 수 있는 위치. 날짜가 지났거나 20분 넘게 멈춰 있으면 지우고 None."""
    loc = get_store().get(COL, vehicle)
    if loc is None:
        return None
    try:
        at = datetime.fromisoformat(loc["updated_at"])
    except (KeyError, ValueError):
        at = None
    if at is None or loc.get("date") != now.strftime("%Y-%m-%d") or now - at > timedelta(minutes=STALE_MIN):
        get_store().delete(COL, vehicle)
        return None
    return loc


def my_elder(user, now=None):
    """보호자: 연결된 어르신마다, 지금 차에 타 계시면 차 위치 · 아니면 '탑승 중이 아니에요'."""
    access.need_role(user, "guardian")
    now = _now(now)
    today = now.strftime("%Y-%m-%d")
    store = get_store()
    elders = sorted({l["elder_id"] for l in store.find("links", guardian_id=user["uid"])
                     if l.get("status") == "active"})
    out = []
    for eid in elders:
        name = (store.get("users", eid) or {}).get("name", "어르신")
        logs = sorted(store.find("trip_logs", date=today, user_id=eid), key=lambda x: x.get("time", ""))
        last = logs[-1] if logs else None
        item = {"elder_id": eid, "name": name, "riding": False}
        if last is None or last.get("event") != "승차":
            item["message"] = "지금은 탑승 중이 아니에요"
        else:
            loc = _fresh(last.get("vehicle"), now)
            if loc is None or loc.get("trip_id") != last.get("trip_id"):
                item.update(riding=True, vehicle=last.get("vehicle"), leg=last.get("leg"),
                            message=f"{_car(last.get('vehicle'))}에 타고 계세요. 차 위치는 아직 안 들어왔어요")
            else:
                item.update(riding=True, vehicle=loc["vehicle"], leg=loc.get("leg"),
                            lat=loc["lat"], lng=loc["lng"], updated_at=loc["updated_at"],
                            message=f"{_car(loc['vehicle'])}에 타고 계세요")
        out.append(item)
    if not out:
        return [{"riding": False, "message": "연결된 어르신이 없어요. 어르신 휴대폰의 연결 번호로 먼저 연결해 주세요"}]
    return out
