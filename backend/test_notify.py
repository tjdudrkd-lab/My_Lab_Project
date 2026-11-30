"""발송(notify.py) + 사진 주소 시험.

실행 (backend 폴더에서):  py -3.12 test_notify.py
진짜 창고 대신 backend/test_notify_data.json 에 저장한다 (Firebase 필요 없음).
"""
import os
from datetime import date

os.environ.pop("ANTHROPIC_API_KEY", None)  # 사진 판독이 꺼진 상태를 시험

import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_notify_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import service  # noqa: E402
from ai_reader import PhotoReadingUnavailable, image_to_text, run_manager  # noqa: E402
from ai_reader.manager import approve as manager_approve  # noqa: E402
from fake_data import make_fake_reservations  # noqa: E402

TODAY = date(2026, 11, 29)
DAY = "2026-11-30"
ok = 0


def check(cond, msg):
    global ok
    assert cond, msg
    print(f"  ✓ {msg}")
    ok += 1


print("준비: 운영자 · 어르신 1명(보호자 연결) · 1호차 기사 · 가짜 예약 30명")
OP = auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "원주시 노인복지관")
OP = store.get_store().get("users", OP["uid"])
e = auth.signup("elder", "김말순", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
g = auth.signup("guardian", "박민지", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
inv = auth.create_invite(OP, "driver")
auth.signup("driver", "이정호", "01055556666", "driver123", "19750404",
            {"invite_code": inv["code"], "vehicle": "V1", "location_consent": True}, today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)
ELDER = store.get_store().get("users", e["user"]["uid"])
GUARD = store.get_store().get("users", g["user"]["uid"])
link = auth.request_link(GUARD, auth.create_link_code(ELDER)["code"])
auth.respond_link(ELDER, link["link_id"], True)
MY = service.add_reservation_from_text(
    "원주세브란스기독병원 11월 30일 오전 10시 30분 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식",
    ELDER["uid"], "S1", today=TODAY, use_llm=False)["reservation_id"]
rows = make_fake_reservations(30, date=DAY)
service.add_fake_users([r["user_id"] for r in rows])
service.add_reservations(rows)

print("\n① 매니저 → 승인 → notify.send_notification 으로 발송")
run_manager("내일 운행 계획 만들어줘", today=TODAY, use_llm=False)
before = service.list_notifications(date=DAY, reservation_id=MY, target="guardian")[0]
check(before["send_status"] == "승인 대기" and not before.get("sent"), "승인 전: 보호자 안내문은 '승인 대기' (앱에 안 보임)")
res = manager_approve(DAY, OP["uid"], today=TODAY)
print(f"  승인 결과: {res['result']}")
check("발송 기능 없음" not in res["result"], "notify.py 를 찾아서 실제 발송 처리함")

notes = {n["target"]: n for n in service.list_notifications(date=DAY, reservation_id=MY)}
check(notes["senior"]["send_status"] == "보냄" and notes["senior"]["sent"], "어르신 본인 → 보냄")
check(notes["guardian"]["send_status"] == "보냄"
      and notes["guardian"]["send_result"]["recipients"] == [GUARD["uid"]], "연결된 보호자(박민지) → 보냄")
my_vehicle = next(t["vehicle"] for t in service.get_plan(DAY)["trips"] if t["direction"] == "가는편"
                  for s in t["stops"] for rd in s["riders"] if rd["reservation_id"] == MY)
drv = notes["driver"]
if my_vehicle == "V1":
    check(drv["send_status"] == "보냄", "1호차 기사(이정호) → 보냄")
else:
    check(drv["send_status"] == "실패" and "기사 계정이 없어요" in drv["send_result"]["detail"],
          f"{my_vehicle} 기사 계정 없음 → 실패로 알려 줌")

other = next(r["reservation_id"] for r in rows if r["status"] == "확정")
og = service.list_notifications(date=DAY, reservation_id=other, target="guardian")[0]
check(og["send_status"] == "실패" and "연결된 보호자가 없어요" in og["send_result"]["detail"],
      "보호자 연결 없는 어르신 → 실패 + '전화로 안내' 표시")
print(f"     예: {og['send_result']['detail']}")

print("\n② 사진 주소: 키가 없을 때 /reservations/photo, /receipts/photo 가 돌려줄 안내")
jpg = b"\xff\xd8\xff\xe0" + b"0" * 100
try:
    image_to_text(jpg)
    raise AssertionError("키 없이 사진 판독이 되면 안 됨")
except PhotoReadingUnavailable as ex:
    check("글자로 입력" in str(ex), f"422 안내: {ex}")
try:
    image_to_text(b"\x00\x00\x00\x18ftypheic" + b"0" * 20)
except PhotoReadingUnavailable as ex:
    check("HEIC" in str(ex), f"아이폰 사진 안내: {ex}")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
