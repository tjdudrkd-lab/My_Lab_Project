"""운영자 도구 시험: 운행별 선택 승인 · 안내문 고치기 · 운영자 메모 (operator_tools.py, C 작성)

실행: backend 폴더에서  py test_operator_tools.py   (Firebase·AI 키 없이 돌아감)
"""
import _fake_fastapi  # noqa: F401  (FastAPI 없는 컴퓨터에서도 시험되게, D 작성)

import store  # noqa: E402

store._store = store.LocalStore(store.BACKEND_DIR / "test_operator_data.json")
store._store.path.unlink(missing_ok=True)

import operator_tools as ot  # noqa: E402
import service  # noqa: E402
from fake_data import make_fake_reservations  # noqa: E402  (B, service가 경로를 추가함)

DAY = "2026-11-20"
db = store.get_store()


def fails(fn, *args, kind):
    try:
        fn(*args)
    except kind as e:
        return str(e)
    raise AssertionError("막혀야 하는데 통과함")


print("① 준비: 가짜 예약 30명 → 운행 계획")
fake = make_fake_reservations(30, date=DAY)
service.add_fake_users([r["user_id"] for r in fake])
service.add_reservations(fake)
plan = service.create_plan(DAY)
trips = [t["trip_id"] for t in plan["trips"]]
assert len(trips) >= 2, trips
print(f"   운행 {len(trips)}개")

print("② 운행 1개만 승인 → 그 탑승자 안내문만, 계획은 아직 승인 대기")
first = plan["trips"][0]
res = ot.approve_trips(DAY, [first["trip_id"]], "u_op")
assert res["approved_trips"] == [first["trip_id"]] and res["all_approved"] is False, res
riders = {r["reservation_id"] for s in first["stops"] for r in s["riders"]}
guided = {n["reservation_id"] for n in service.list_notifications(date=DAY)}
assert guided == riders, (guided, riders)
assert service.get_plan(DAY)["status"] != "승인됨"
print(f"   안내문 {res['guides_made']}건 (탑승자 {len(riders)}명 × 3)")

print("③ 안내문 고치기 → 처음 글 보존, 다시 승인해도 고친 글 그대로")
rid = sorted(riders)[0]
before = db.get("notifications", f"{DAY}_{rid}_senior")["message"]
g = ot.edit_guide(DAY, rid, "senior", "  고친 안내문이에요. 우산 챙기세요.  ", "u_op")
assert g["message"] == "고친 안내문이에요. 우산 챙기세요." and g["original_message"] == before and g["edited"]
ot.edit_guide(DAY, rid, "senior", "두 번째로 고침", "u_op")
assert db.get("notifications", f"{DAY}_{rid}_senior")["original_message"] == before
print("  ", fails(ot.edit_guide, DAY, rid, "senior", "   ", "u_op", kind=ValueError))
print("  ", fails(ot.edit_guide, DAY, "없는예약", "senior", "글", "u_op", kind=LookupError))
db.update("notifications", f"{DAY}_{rid}_guardian", {"send_status": "보냄"})
print("  ", fails(ot.edit_guide, DAY, rid, "guardian", "글", "u_op", kind=PermissionError))

print("④ 나머지 운행 다 승인 → 계획 '승인됨', 고친 글은 안 덮어씀")
res = ot.approve_trips(DAY, trips[1:], "u_op")
assert res["all_approved"] is True and set(res["approved_trips"]) == set(trips), res
assert service.get_plan(DAY)["status"] == "승인됨"
assert db.get("notifications", f"{DAY}_{rid}_senior")["message"] == "두 번째로 고침"
all_riders = {r["reservation_id"] for t in plan["trips"] for s in t["stops"] for r in s["riders"]}
assert {n["reservation_id"] for n in service.list_notifications(date=DAY)} == all_riders
print(f"   계획 승인됨 · 안내문 대상 {len(all_riders)}명")

print("⑤ 잘못된 요청")
print("  ", fails(ot.approve_trips, DAY, ["없는운행"], "u_op", kind=LookupError))
print("  ", fails(ot.approve_trips, DAY, [], "u_op", kind=ValueError))

print("⑥ 운영자 메모: 저장 · 고치기 · 지우기 (어르신·보호자 안내문과 따로)")
ot.set_memo(DAY, rid, "보호자 통화 완료, 휠체어 필요", "u_op")
assert ot.memos(DAY)[rid]["memo"] == "보호자 통화 완료, 휠체어 필요"
ot.set_memo(DAY, rid, "휠체어 준비됨", "u_op")
assert ot.memos(DAY)[rid]["memo"] == "휠체어 준비됨"
ot.set_memo(DAY, rid, "", "u_op")
assert rid not in ot.memos(DAY)
assert all("휠체어" not in n["message"] for n in service.list_notifications(date=DAY))

store._store.path.unlink(missing_ok=True)
print("\n운영자 도구 시험 모두 통과 ✅")
