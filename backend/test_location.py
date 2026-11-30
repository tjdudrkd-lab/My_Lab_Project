"""차 위치 → 보호자 지도 기능을 서버 없이 시험 (location.py, C 작성).

실행: backend 폴더에서  py test_location.py
      진짜 창고 대신 backend/test_location_data.json 에 저장한다 (Firebase 필요 없음)
"""
from datetime import date, datetime, timedelta, timezone

import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_location_data.json")
store._store.path.unlink(missing_ok=True)

from fastapi import HTTPException  # noqa: E402

import location  # noqa: E402
import service  # noqa: E402

TODAY = date(2026, 11, 13)
DAY = "2026-11-20"
db = store.get_store()


def user(uid, role, **extra):
    u = {"uid": uid, "name": extra.pop("name", uid), "roles": {role: "approved"}, **extra}
    db.put("users", uid, u)
    return u


def refused(fn, *args, status):
    try:
        fn(*args)
    except HTTPException as e:
        assert e.status_code == status, (e.status_code, e.detail)
        return e.detail
    raise AssertionError("막혀야 하는데 통과함")


print("① 준비: 어르신 예약 → 운행 계획 → 보호자 연결")
r = service.add_reservation_from_text(
    "11월 20일 10시 30분 원주세브란스기독병원 소화기내과. 보호자 동반 필수", "u_elder", "S1",
    today=TODAY, use_llm=False)
plan = service.create_plan(DAY)
trip = next(t for t in plan["trips"] if t["direction"] == "가는편"
            and any(rd["reservation_id"] == r["reservation_id"] for s in t["stops"] for rd in s["riders"]))
vehicle = trip["vehicle"]
other = "V2" if vehicle != "V2" else "V1"
driver = user("u_driver", "driver", name="이기사", vehicle=vehicle)
driver2 = user("u_driver2", "driver", name="박기사", vehicle=other)
guardian = user("u_guard", "guardian", name="박민지")
stranger = user("u_guard2", "guardian", name="남보호")
db.put("links", "L1", {"link_id": "L1", "elder_id": "u_elder", "elder_name": "김순자",
                       "guardian_id": "u_guard", "status": "active"})
print(f"  예약 {r['reservation_id']} → {trip['trip_id']} ({vehicle})")

print("② 탑승 전: 보호자에게 위치 안 보임")
d = location.my_elder(guardian)["elders"][0]
assert d["riding"] is False, d
print("  ", d["message"])

print("③ 권한: 다른 차 기사·보호자는 위치를 못 보냄, 다른 보호자는 못 봄")
body = location.LocationIn(lat=37.33, lng=127.90, trip_id=trip["trip_id"])
print("  ", refused(location.put_location, vehicle, body, driver2, status=403))
print("  ", refused(location.put_location, vehicle, body, guardian, status=403))
print("  ", refused(location.put_location, vehicle, location.LocationIn(lat=0, lng=0), driver, status=400))
print("  ", refused(location.my_elder, driver, status=403))
assert location.my_elder(stranger)["elders"] == []

print("④ 승차 + 운행 중 위치 → 보호자 지도에 보임")
service.add_trip_log(DAY, trip["trip_id"], r["reservation_id"], "승차", "u_driver")
location.put_location(vehicle, body, driver)
d = location.my_elder(guardian)["elders"][0]
assert d["riding"] is True and d["lat"] == 37.33 and d["vehicle"] == vehicle, d
assert d["destination"]["name"] == "원주세브란스기독병원", d
assert len(d["path"]) > 10, "B 의 도로 선(route_paths.json)이 지도에 넘어가야 함"
assert "병원" in d["message"], d["message"]
assert db.get("vehicle_locations", vehicle)["lat"] == 37.33
print(f"   {d['vehicle']} ({d['lat']}, {d['lng']}) · {d['message']} · 도로 선 {len(d['path'])}점")

print("⑤ 위치가 오래되면(10분 넘게) 안 보임")
later = datetime.now(timezone.utc) + timedelta(minutes=20)
assert location.elder_location("u_elder", now=later)["riding"] is False

print("⑥ 운행 끝 → 저장된 위치 지움, 보호자에게 안 보임")
location.end_location(vehicle, driver)
loc = db.get("vehicle_locations", vehicle)
assert loc["active"] is False and "lat" not in loc, loc
assert location.my_elder(guardian)["elders"][0]["riding"] is False

print("⑦ 다시 운행 + 하차 기록 → 안 보임")
location.put_location(vehicle, body, driver)
service.add_trip_log(DAY, trip["trip_id"], r["reservation_id"], "하차", "u_driver")
assert location.my_elder(guardian)["elders"][0]["riding"] is False

print("⑧ 지도 페이지: 거점 7곳 + 병원, 키는 .env/환경 변수에서")
html = location.map_page().body.decode("utf-8")
assert "__KAKAO_KEY__" not in html and "__POINTS__" not in html
assert len(location.map_points()["stops"]) == 7
assert len(location.map_points()["demo_path"]) > 10
print("   카카오 키:", "있음" if location.kakao_key() else "없음 (지도 자리에 안내 문구가 나와요)")

store._store.path.unlink(missing_ok=True)
print("\n위치 기능 시험 모두 통과 ✅")
