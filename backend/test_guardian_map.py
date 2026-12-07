"""보호자 셔틀 지도 시험 (guardian_map.py, C 작성). 차 위치 저장은 D 의 location.py 를 그대로 씀.

실행 (backend 폴더에서):  py test_guardian_map.py
진짜 창고 대신 backend/test_guardian_map_data.json 에 저장한다 (Firebase 필요 없음).
"""
import os
from datetime import date, datetime, timedelta, timezone

os.environ.pop("ANTHROPIC_API_KEY", None)

import _fake_fastapi  # noqa: F401,E402

import store  # noqa: E402

store._store = store.LocalStore(store.BACKEND_DIR / "test_guardian_map_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import guardian_map as gm  # noqa: E402
import location  # noqa: E402
import main  # noqa: E402
import service  # noqa: E402

KST = timezone(timedelta(hours=9))
TODAY = date(2026, 11, 29)
DAY = "2026-11-30"
NOW = datetime(2026, 11, 30, 9, 40, tzinfo=KST)
S = store.get_store

print("① 준비: 운영자 · 어르신 · 딸(보호자) · 기사 · 예약 → 계획 승인")
OP = S().get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
e1 = auth.signup("elder", "김말순", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
g = auth.signup("guardian", "박민지", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
g2 = auth.signup("guardian", "남보호", "01033335555", "guardian2", "19800602", {"relation": "자녀"}, today=TODAY)
d1 = auth.signup("driver", "이정호", "01055556666", "driver123", "19750404",
                 {"invite_code": auth.create_invite(OP, "driver")["code"], "vehicle": "V1", "location_consent": True},
                 today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)
E1, G, G2, DRV = (S().get("users", x["user"]["uid"]) for x in (e1, g, g2, d1))
link = auth.request_link(G, auth.create_link_code(E1)["code"])
auth.respond_link(E1, link["link_id"], True)
r1 = main.add_by_text(main.TextIn(text="원주세브란스기독병원 11월 30일 오전 10시 30분 진료"), user=E1)
service.set_reservation_status(r1["reservation_id"], "확정")
main.create_plan(DAY, user=OP)
main.approve_plan(DAY, user=OP)
plan = service.get_plan(DAY)
T1 = next(t for t in plan["trips"] if t["direction"] == "가는편"
          and any(rd["reservation_id"] == r1["reservation_id"] for s in t["stops"] for rd in s["riders"]))
CAR = T1["vehicle"]
S().update("users", DRV["uid"], {"vehicle": CAR})
DRV = S().get("users", DRV["uid"])
print(f"   {T1['trip_id']} ({CAR})")

print("② 탈 전: 지도에 차 없음")
v = gm.elder_map(G, now=NOW)["elders"][0]
assert v["riding"] is False and v["elder_name"] == "김말순", v
print("  ", v["message"])

print("③ 승차 + 기사 위치(D location.save) → 지도에 차·병원·도착 예상·도로 선")
service.add_trip_log(DAY, T1["trip_id"], r1["reservation_id"], "승차", DRV["uid"])
location.save(DRV, CAR, DAY, T1["trip_id"], 37.33, 127.90, now=NOW)
v = gm.elder_map(G, now=NOW + timedelta(minutes=2))["elders"][0]
assert v["riding"] and v["lat"] == 37.33 and v["minutes_ago"] == 2, v
assert v["destination"]["name"] == "원주세브란스기독병원", v
assert len(v["path"]) > 10 and "병원" in v["message"], v
print(f"   {v['vehicle']} · {v['message']} · 도로 선 {len(v['path'])}점")

print("④ 권한: 연결 안 된 보호자는 빈 목록, 어르신·기사는 못 봄 (D 규칙 그대로)")
assert gm.elder_map(G2, now=NOW)["elders"] == []
for who in (E1, DRV):
    try:
        gm.elder_map(who, now=NOW)
        raise AssertionError("막혀야 함")
    except auth.AuthError as e:
        assert e.status == 403, e.status
        print("  ", e.message)

print("④-2 운영자: 차 한 대 위치 (같은 지도 페이지 #vehicle=)")
v = gm.vehicle_map(OP, CAR, now=NOW + timedelta(minutes=2))["elders"][0]
assert v["riding"] and v["lat"] == 37.33 and v["leg"] == "가는편" and len(v["path"]) > 10, v
print(f"   {v['vehicle']} · {v['message']}")
for who in (G, DRV):
    try:
        gm.vehicle_map(who, CAR, now=NOW)
        raise AssertionError("막혀야 함")
    except auth.AuthError as e:
        assert e.status == 403, e.status
v = gm.vehicle_map(OP, "V9", now=NOW)["elders"][0]
assert v["riding"] is False, v
print("  ", v["message"])

print("⑤ 운행 끝(D location.end) → 차 위치 사라짐")
location.end(DRV, CAR)
v = gm.elder_map(G, now=NOW + timedelta(minutes=3))["elders"][0]
assert "lat" not in v and "path" not in v, v
print("  ", v["message"])

print("⑥ 지도 페이지: 거점 7곳 + 체험용 도로, 새 주소를 부름")
html = gm.map_page().body.decode("utf-8")
assert "__KAKAO_KEY__" not in html and "/locations/my-elder/map" in html and "/locations/vehicles/" in html
assert len(gm.map_points()["stops"]) == 7 and len(gm.map_points()["demo_path"]) > 10
print("   카카오 키:", "있음" if gm.kakao_key() else "없음 (지도 자리에 안내 문구가 나와요)")

store._store.path.unlink(missing_ok=True)
print("⑦ 기사 길안내 지도: 정류장 순서 + 점선 길 (도로 좌표 포함)")
page = gm.route_map_page()
html = page.body.decode("utf-8")
assert "__POINTS__" not in html and "shortdash" in html and '"S1>WJSV"' in html and '"id": "WJSV"' in html
print(f"   페이지 {len(html) // 1024}KB")

print("⑧ 웹 푸시 설정: 환경변수가 다 있어야 켜짐")
import os
for v in gm.PUSH_ENV.values():
    os.environ.pop(v, None)
cfg = gm.push_config()
assert cfg["enabled"] is False and len(cfg["missing"]) == 5, cfg
for k, v in gm.PUSH_ENV.items():
    os.environ[v] = f"test-{k}"
cfg = gm.push_config()
assert cfg["enabled"] is True and cfg["vapidKey"] == "test-vapidKey" and cfg["missing"] == [], cfg
for v in gm.PUSH_ENV.values():
    os.environ.pop(v, None)
print("   없으면 enabled=False · 다 있으면 True")

print("\n보호자 지도 시험 모두 통과 ✅")
