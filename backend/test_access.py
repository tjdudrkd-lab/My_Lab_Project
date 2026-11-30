"""주소 잠그기 시험: 역할마다 main.py 주소를 직접 불러서 되는 것·막히는 것 확인.

실행 (backend 폴더에서):  py -3.12 test_access.py
진짜 창고 대신 backend/test_access_data.json 에 저장한다 (Firebase 필요 없음).
FastAPI 가 없는 컴퓨터에서도 돌도록, 없으면 흉내 낸 FastAPI 를 씀 (주소 함수만 부르니까 충분).
"""
import os
import sys
import types
from datetime import date

os.environ.pop("ANTHROPIC_API_KEY", None)

try:
    import fastapi  # noqa: F401
except ImportError:  # ---------- FastAPI 흉내 (이 시험에서만) ----------
    class HTTPException(Exception):
        def __init__(self, status_code, detail=None):
            super().__init__(detail)
            self.status_code, self.detail = status_code, detail

    class _App:
        def __init__(self, *a, **k):
            pass

        def _deco(self, *a, **k):
            return lambda f: f

        get = post = put = delete = _deco

        def include_router(self, *a, **k):
            pass

        add_middleware = mount = include_router

    fa = types.ModuleType("fastapi")
    fa.FastAPI, fa.APIRouter, fa.HTTPException = _App, _App, HTTPException
    fa.Depends = lambda *a, **k: None
    fa.File = fa.Form = lambda *a, **k: None
    fa.UploadFile = object
    sec = types.ModuleType("fastapi.security")
    sec.HTTPBearer = lambda *a, **k: None
    sec.HTTPAuthorizationCredentials = object
    cors = types.ModuleType("fastapi.middleware.cors")
    cors.CORSMiddleware = object
    st = types.ModuleType("fastapi.staticfiles")
    st.StaticFiles = lambda *a, **k: None
    sys.modules.update({"fastapi": fa, "fastapi.security": sec, "fastapi.middleware": types.ModuleType("m"),
                        "fastapi.middleware.cors": cors, "fastapi.staticfiles": st})

import store  # noqa: E402

store._store = store.LocalStore(store.BACKEND_DIR / "test_access_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import main  # noqa: E402
import service  # noqa: E402
from fake_data import make_fake_reservations  # noqa: E402
from fastapi import HTTPException  # noqa: E402

TODAY = date(2026, 11, 29)
DAY = "2026-11-30"
ok = 0


def check(cond, msg):
    global ok
    assert cond, msg
    print(f"  ✓ {msg}")
    ok += 1


def blocked(code, fn, *args, **kwargs):
    global ok
    try:
        fn(*args, **kwargs)
    except HTTPException as e:
        assert e.status_code == code, f"{fn.__name__}: {e.status_code} {e.detail} (기대 {code})"
        print(f"  ✓ 막힘 {code} {fn.__name__}: {e.detail}")
        ok += 1
        return
    raise AssertionError(f"막혀야 하는데 통과: {fn.__name__}")


S = store.get_store
print("준비: 운영자 · 어르신 2명(김말순·최영자) · 김말순 딸 · 1호차 기사 · 가짜 예약 30명")
OP = S().get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
e1 = auth.signup("elder", "김말순", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
e2 = auth.signup("elder", "최영자", "01011113333", "123456", "19500101", {"pickup_stop": "S3"}, today=TODAY)
g = auth.signup("guardian", "박민지", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
d = auth.signup("driver", "이정호", "01055556666", "driver123", "19750404",
                {"invite_code": auth.create_invite(OP, "driver")["code"], "vehicle": "V1"}, today=TODAY)
pending = auth.signup("elder", "심사중", "01077778888", "123456", "19500505", {"pickup_stop": "S1"}, today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    if q["uid"] != pending["user"]["uid"]:
        auth.review(OP, q["request_id"], True, docs_checked=True)
E1, E2, G, D, P = (S().get("users", x["user"]["uid"]) for x in (e1, e2, g, d, pending))
link = auth.request_link(G, auth.create_link_code(E1)["code"])
auth.respond_link(E1, link["link_id"], True)
rows = make_fake_reservations(30, date=DAY)
service.add_fake_users([r["user_id"] for r in rows])
service.add_reservations(rows)
SMS = "원주세브란스기독병원 11월 30일 오전 10시 30분 진료. 보호자 동반 필수"

print("\n① 로그인 안 함 / 심사 중")
blocked(401, main.list_reservations, user=None)
blocked(401, main.get_plan, DAY, user=None)
blocked(401, main.notifications, user=None)
blocked(403, main.list_reservations, user=P)
check(main.home()["ok"], "GET / 상태 확인은 누구나")

print("\n② 어르신 김말순")
r1 = main.add_by_text(main.TextIn(text=SMS), user=E1)
check(r1["user_id"] == E1["uid"] and r1["pickup_stop"] == "S1", "user_id 비우면 본인 이름, 거점은 가입 때 고른 곳(S1)")
blocked(403, main.add_by_text, main.TextIn(text=SMS, user_id=E2["uid"]), user=E1)
r2 = main.add_by_text(main.TextIn(text=SMS), user=E2)
mine = main.list_reservations(date=DAY, user=E1)
check({r["user_id"] for r in mine} == {E1["uid"]}, f"예약 목록: 33건 중 내 것 {len(mine)}건만")
blocked(403, main.set_status, r2["reservation_id"], main.StatusIn(status="취소"), user=E1)
blocked(403, main.set_status, r1["reservation_id"], main.StatusIn(status="확정"), user=E1)
blocked(403, main.create_plan, DAY, user=E1)
blocked(403, main.manager, main.ManagerIn(request="내일 운행 계획 만들어줘"), user=E1)
blocked(403, main.add_trip_log, main.TripLogIn(date=DAY, trip_id="x", reservation_id="r001"), user=E1)

print("\n③ 운영자: 계획 만들기 · 승인")
main.create_plan(DAY, user=OP)
service.set_reservation_status(r1["reservation_id"], "확정")  # 지난 날짜·중복 등 '확인 필요'여도 시험용으로 확정
service.set_reservation_status(r2["reservation_id"], "확정")
main.create_plan(DAY, user=OP)
full = main.get_plan(DAY, user=OP)
main.approve_plan(DAY, user=OP)
check(service.get_plan(DAY)["approved_by"] == OP["uid"], "승인자는 보낸 값이 아니라 로그인한 운영자로 기록")
main.guides(DAY, user=OP)

print("\n④ 어르신·보호자가 보는 운행 계획")
v1 = main.get_plan(DAY, user=E1)
ids = {rd["reservation_id"] for t in v1["trips"] for s in t["stops"] for rd in s["riders"]}
names = {rd.get("name") for t in v1["trips"] for s in t["stops"] for rd in s["riders"]
         if rd["reservation_id"] != r1["reservation_id"]}
check(r1["reservation_id"] in ids and len(v1["trips"]) < len(full["trips"]),
      f"김말순: 내 운행 {len(v1['trips'])}건만 (전체 {len(full['trips'])}건)")
check(names <= {""}, "같은 차 다른 승객 이름은 가려짐")
check("warnings" not in v1 and all(x["reservation_id"] == r1["reservation_id"] for x in v1.get("reservations", [])),
      "경고·다른 사람 예약 정보는 빠짐")
vg = main.get_plan(DAY, user=G)
check({rd["reservation_id"] for t in vg["trips"] for s in t["stops"] for rd in s["riders"]
       if rd.get("name")} == {r1["reservation_id"]}, "보호자(딸): 연결된 어머니 운행만, 이름도 어머니만")
check(len(main.get_plan(DAY, user=D)["trips"]) == len(full["trips"]), "기사: 전체 운행·명단")

print("\n⑤ 보호자 박민지 (김말순 딸)")
famr = main.list_reservations(date=DAY, user=G)
check({r["user_id"] for r in famr} == {E1["uid"]}, "예약 목록: 연결된 어머니 것만")
check(main.add_by_text(main.TextIn(text=SMS, user_id=E1["uid"]), user=G)["user_id"] == E1["uid"],
      "어머니 이름으로 대신 예약 넣기 가능")
blocked(403, main.add_by_text, main.TextIn(text=SMS, user_id=E2["uid"]), user=G)
notes = main.notifications(date=DAY, user=G)
check(notes and all(n["reservation_id"] in {r["reservation_id"] for r in famr} and n["target"] != "driver"
                    for n in notes), f"안내문: 어머니 것 {len(notes)}건만 (기사용 제외)")
blocked(403, main.ticket, DAY, r2["reservation_id"], user=G)
check(main.ticket(DAY, r1["reservation_id"], user=G)["ticket_url"], "어머니 탑승권은 만들 수 있음")

print("\n⑥ 기사 이정호")
out = next(t for t in full["trips"] if t["direction"] == "가는편")
rid = out["stops"][0]["riders"][0]["reservation_id"]
log = main.add_trip_log(main.TripLogIn(date=DAY, trip_id=out["trip_id"], reservation_id=rid,
                                       driver_id="누군가"), user=D)
check(log["driver_id"] == D["uid"], "탑승 기록의 기사는 보낸 값이 아니라 로그인한 기사")
check(len(main.trip_logs(date=DAY, user=D)) >= 1, "기사: 운행 기록 보기")
dn = main.notifications(date=DAY, user=D)
check(dn and {n["target"] for n in dn} == {"driver"}, "기사: 안내문은 기사용만")
blocked(403, main.approve_plan, DAY, user=D)
blocked(403, main.edit_reservation, rid, main.EditIn(time="11:00"), user=D)
blocked(403, main.ticket, DAY, rid, user=D)

print("\n⑦ 영수증")
blocked(403, main.receipt_text, main.ReceiptTextIn(text="영수증", reservation_id=r2["reservation_id"]), user=E1)
blocked(403, main.receipt_text, main.ReceiptTextIn(text="영수증", user_id=E2["uid"]), user=G)
rep = main.receipt_text(main.ReceiptTextIn(
    text=f"원주세브란스기독병원 영수증\n진료일자 {DAY}\n수납일시 {DAY} 13:10", reservation_id=r1["reservation_id"]),
    user=G)
check(rep["visit_confirmed"], "보호자가 어머니 영수증 입력 → 진료 확인")

print("\n⑧ 어르신 본인 취소")
check(main.set_status(r1["reservation_id"], main.StatusIn(status="취소"), user=E1)["status"] == "취소",
      "어르신: 내 예약 취소는 가능")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
