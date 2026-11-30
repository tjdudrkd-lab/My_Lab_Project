"""11/28 추가한 서버 기능 시험: 예약 고치기 · 운행 계획 이름 · 기사 연락처 · 탑승 기록.

실행 (backend 폴더에서):  py test_connect.py
      진짜 창고 대신 backend/test_connect_data.json 에 저장한다 (Firebase 필요 없음)
"""
from datetime import date

import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_connect_data.json")
store._store.path.unlink(missing_ok=True)

import service  # noqa: E402

TODAY = date(2026, 11, 13)
DAY = "2026-11-20"
S = store.get_store()
ok = 0


def check(cond, msg):
    global ok
    assert cond, msg
    ok += 1
    print("  ✓", msg)


# 준비: 어르신 2명 + 기사 1명
S.put("users", "u1", {"uid": "u1", "name": "김말순", "roles": {"elder": "approved"}})
S.put("users", "u2", {"uid": "u2", "name": "박옥순", "roles": {"elder": "approved"}})
S.put("users", "d1", {"uid": "d1", "name": "이기사", "phone": "01055556666",
                      "roles": {"driver": "approved"}, "vehicle": "V1"})
S.put("users", "d2", {"uid": "d2", "name": "대기기사", "phone": "01077778888",
                      "roles": {"driver": "pending"}, "vehicle": "V2"})

a = service.add_reservation_from_text(
    "11월 20일 10시 30분 원주세브란스기독병원 정형외과", "u1", "S1", today=TODAY, use_llm=False)
b = service.add_reservation_from_text(
    "원주세브란스기독병원 진료 예약", "u2", "S2", today=TODAY, use_llm=False)  # 날짜·시각 없음 → 확인 필요

print("① 예약 고치기")
check(b["status"] == "확인 필요", f"날짜 없는 예약은 확인 필요 ({b['check_reasons']})")
try:
    service.update_reservation(b["reservation_id"], {"date": "11/20"})
    check(False, "날짜 모양 틀리면 막혀야 함")
except ValueError as e:
    check("날짜 모양" in str(e), f"날짜 모양 틀리면 저장 안 함: {e}")
try:
    service.update_reservation(b["reservation_id"], {"date": DAY, "time": "11:00", "pickup_stop": "S99"})
    check(False, "없는 거점은 막혀야 함")
except ValueError as e:
    check("거점" in str(e), f"없는 거점이면 저장 안 함: {e}")
fixed = service.update_reservation(b["reservation_id"],
                                   {"date": DAY, "time": "11:00", "need_companion": True,
                                    "department": "무시돼야 함"}, "op1")
check(fixed["status"] == "확정" and fixed["check_reasons"] == [], "고치면 확정 + 확인할 점 비움")
check(fixed["date"] == DAY and fixed["time"] == "11:00" and fixed["need_companion"], "고친 칸 저장")
check("department" not in fixed, "진료과는 저장 안 함 (민감정보)")
check(fixed["checked_by"] == "op1", "누가 고쳤는지 기록")
again = service.update_reservation(b["reservation_id"], {"time": "11:30"})
check(again["time"] == "11:30", "같은 예약을 다시 고쳐도 자기 자신과 '중복'으로 안 잡힘")
check(service.update_reservation("r_none", {"time": "10:00"}) is None, "없는 예약이면 None")

print("② 운행 계획에 이름")
service.create_plan(DAY)
view = service.plan_for_view(DAY)
riders = [rd for t in view["trips"] for s in t["stops"] for rd in s["riders"]]
check(riders and all(rd.get("name") for rd in riders), f"탑승자마다 이름: {sorted({rd['name'] for rd in riders})}")
stored = service.get_plan(DAY)
check(all("name" not in rd for t in stored["trips"] for s in t["stops"] for rd in s["riders"]),
      "창고의 계획에는 이름을 넣지 않음 (B 데이터 그대로)")

print("③ 기사 연락처")
contacts = service.driver_contacts()
check(contacts == {"V1": {"name": "이기사", "phone": "01055556666"}}, f"승인된 기사만: {contacts}")

print("④ 탑승 기록")
out = next(t for t in view["trips"] if t["direction"] == "가는편")
rider = out["stops"][0]["riders"][0]
log = service.add_trip_log(DAY, out["trip_id"], rider["reservation_id"], "승차", "d1")
check(log["event"] == "승차" and log["leg"] == "가는편" and log["driver_id"] == "d1", "승차 기록 저장")
notes = service.list_notifications(reservation_id=rider["reservation_id"], target="guardian")
board = [n for n in notes if n["type"] == "탑승알림"]
check(len(board) == 1 and "병원 가는 차" in board[0]["message"], f"보호자 알림: {board[0]['message']}")
service.add_trip_log(DAY, out["trip_id"], rider["reservation_id"], "취소", "d1")
logs = service.list_trip_logs(date=DAY)
check(len(logs) == 1 and logs[0]["event"] == "취소", "되돌리면 같은 기록이 '취소'로 바뀜 (한 사람당 1개)")
for bad, args in (("없는 운행", (DAY, "no_trip", rider["reservation_id"], "승차")),
                  ("없는 승객", (DAY, out["trip_id"], "r_none", "승차"))):
    try:
        service.add_trip_log(*args)
        check(False, bad)
    except LookupError:
        check(True, f"{bad}이면 막힘")
try:
    service.add_trip_log(DAY, out["trip_id"], rider["reservation_id"], "점프")
    check(False, "이상한 event")
except ValueError:
    check(True, "정해진 event 말고는 막힘")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
