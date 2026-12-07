"""운영자 도구 시험: 운행별 선택 승인 · 안내문 고치기 · 운영자 메모 · 안내문 보내기 (operator_tools.py, C 작성)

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


def fails(fn, *args, kind, **kw):
    try:
        fn(*args, **kw)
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

print("⑦ 안내문 보내기: 승인한 운행의 전날안내만 · 보낸 뒤엔 못 고침 · 다시 보낼 것 없음")
waiting = ot.unsent(DAY)
assert len(waiting) == len(all_riders) * 3 - 1, len(waiting)   # ③에서 보호자 1건은 '보냄'
assert ot.unsent_list(today="2026-11-01") == [{"date": DAY, "count": len(waiting), "people": len(all_riders)}]
res = ot.send_guides(DAY, "u_op")
assert res["sent"] + len(res["failed"]) == len(waiting), res
senior = db.get("notifications", f"{DAY}_{rid}_senior")
assert senior["send_status"] == "보냄" and senior["sent"] is True and senior["sent_by"] == "u_op"
print(f"   보냄 {res['sent']}건 · 못 보냄 {len(res['failed'])}건 (예: {res['failed'][0]['detail']})")
assert ot.unsent(DAY) == [] and ot.unsent_list(today="2026-11-01") == []
print("  ", fails(ot.send_guides, DAY, "u_op", kind=ValueError))
print("  ", fails(ot.edit_guide, DAY, rid, "senior", "글", "u_op", kind=PermissionError))

print("⑧ 승인 안 한 운행은 미리 만든 안내문이 있어도 안 보냄 · 변경안내는 따로")
DAY2 = "2026-11-21"
fake2 = make_fake_reservations(20, date=DAY2)
service.add_fake_users([r["user_id"] for r in fake2])
service.add_reservations(fake2)
plan2 = service.create_plan(DAY2)
service.make_guides(DAY2)                      # 승인 전에 미리 만든 안내문
assert ot.unsent(DAY2) == []
one = plan2["trips"][0]
ot.approve_trips(DAY2, [one["trip_id"]], "u_op")
riders2 = {r["reservation_id"] for s in one["stops"] for r in s["riders"]}
assert {n["reservation_id"] for n in ot.unsent(DAY2)} == riders2
r2 = sorted(riders2)[0]
db.update("notifications", f"{DAY2}_{r2}_driver", {"type": "변경안내"})
assert len(ot.unsent(DAY2)) == len(riders2) * 3 - 1
res = ot.send_guides(DAY2, "u_op", [r2])
assert res["sent"] + len(res["failed"]) == 2, res
assert len(ot.unsent(DAY2)) == (len(riders2) - 1) * 3
print(f"   {DAY2}: 승인한 운행 탑승자 {len(riders2)}명만 보낼 대상")

print("⑨ 고른 것만 보내기 · 보낸 것 다시 보내기")
r3 = sorted(riders2)[-1]
res = ot.send_guides(DAY2, "u_op", items=[{"reservation_id": r3, "target": "senior"}])
assert res["sent"] + len(res["failed"]) == 1, res
assert db.get("notifications", f"{DAY2}_{r3}_guardian").get("send_status", "") == ""   # 안 고른 건 그대로
print("  ", fails(ot.send_guides, DAY2, "u_op", items=[{"reservation_id": r3, "target": "senior"}], kind=ValueError))
res = ot.send_guides(DAY2, "u_op", items=[{"reservation_id": r3, "target": "senior"}], resend=True)
assert res["sent"] == 1 and db.get("notifications", f"{DAY2}_{r3}_senior")["send_count"] == 2, res
print("   다시 보냄: send_count 2")

print("⑩ 접수된 예약: 그날 전부 + 이름, 진료 시각 순")
got = ot.received(DAY2)
assert len(got) == len(fake2), (len(got), len(fake2))
assert all("name" in r for r in got)
assert [r.get("time") or "" for r in got] == sorted(r.get("time") or "" for r in got)
service.set_reservation_status(got[0]["reservation_id"], "취소")
assert any(r["status"] == "취소" for r in ot.received(DAY2))      # 취소도 보임
assert ot.received("2099-01-01") == []
print(f"   {DAY2}: {len(got)}건 (취소 포함)")

print("⑪ 승인 가능 시점: 운행 D-3부터")
import datetime as _dt  # noqa: E402
print("  ", fails(ot.approve_trips, DAY2, [one["trip_id"]], "u_op", today=_dt.date(2026, 11, 17), kind=ValueError))
ot.approve_trips(DAY2, [one["trip_id"]], "u_op", today=_dt.date(2026, 11, 18))   # D-3 은 됨

print("⑫ 승인 취소: 안내문 보낸 운행은 그대로, 안 보낸 운행만")
sent = ot.sent_reservations(DAY2)
assert sent, "보낸 안내문이 있어야 함"
def _ids(t):
    return {rd["reservation_id"] for s in t["stops"] for rd in s["riders"]}
plan_now = service.get_plan(DAY2)
two = next(t for t in plan_now["trips"] if t["trip_id"] != one["trip_id"] and _ids(t) and not (_ids(t) & sent))
ot.approve_trips(DAY2, [two["trip_id"]], "u_op")
res = ot.unapprove_trips(DAY2, [], "u_op")
assert one["trip_id"] in res["kept"] and two["trip_id"] in res["unapproved"], res
assert two["trip_id"] not in ot.approved_trips(DAY2) and one["trip_id"] in ot.approved_trips(DAY2)
print("  ", fails(ot.unapprove_trips, DAY2, [one["trip_id"]], "u_op", kind=ValueError))

print("⑬ 예약 취소: 배차된 사람만 빼고 다시 배차 (다른 사람 시각 그대로)")
rid = sorted(i for i in _ids(two) if db.get("reservations", i)["status"] != "취소")[0]
before = {rd["reservation_id"]: s["time"] for t in service.get_plan(DAY2)["trips"] if t["direction"] == "가는편"
          for s in t["stops"] for rd in s["riders"]}
res = ot.cancel_reservation(rid, "u_op")
assert res["replanned"] and db.get("reservations", rid)["status"] == "취소", res
after = {rd["reservation_id"]: s["time"] for t in service.get_plan(DAY2)["trips"] if t["direction"] == "가는편"
         for s in t["stops"] for rd in s["riders"]}
assert rid not in after
assert all(after[k] == before[k] for k in after), "다른 사람 탑승 시각이 바뀜"
assert ot.cancel_reservation(rid, "u_op")["message"] == "이미 취소된 예약이에요"
print(f"   {rid} 빠짐 · 남은 {len(after)}명 시각 그대로")

print("⑭ 예약 고치기: 운행에서 빼고 확인 필요")
rid2 = sorted(i for i in set(after) - sent if db.get("reservations", i)["status"] != "취소")[0]
r_old = db.get("reservations", rid2)
print("  ", fails(ot.change_reservation, rid2, {"time": "15:40"}, "u_x", today=_dt.date(2026, 11, 18), kind=ValueError))  # D-3
res = ot.change_reservation(rid2, {"time": "15:40"}, "u_x", today=_dt.date(2026, 11, 10))
assert res["status"] == "확인 필요" and res["time"] == "15:40" and res["replanned"], res
assert "고쳤어요" in res["check_reasons"][0]
assert rid2 not in {rd["reservation_id"] for t in service.get_plan(DAY2)["trips"] for s in t["stops"] for rd in s["riders"]}
print("  ", fails(ot.change_reservation, rid2, {"date": "2026-11-01"}, "u_x", today=_dt.date(2026, 11, 10), kind=ValueError))
print("  ", fails(ot.change_reservation, rid, {"time": "11:00"}, "u_x", kind=ValueError))
print(f"   {r_old.get('time')} → 15:40 확인 필요")

print("⑮ 확정 뒤 계획 다시 만들기: 승인 풀림 + 안 보낸 안내문 지움 + 바뀐 사람만 변경안내")
service.set_reservation_status(rid2, "확정", "u_op")
assert ot.approved_trips(DAY2), "승인된 운행이 있어야 함"
res = ot.replan_for_reservation(rid2, "u_op")
assert res["approval_reset"] and ot.approved_trips(DAY2) == [], res
assert service.get_plan(DAY2)["status"] == "승인 대기"
assert rid2 in ot._pickups(service.get_plan(DAY2)), "고친 예약이 다시 배차돼야 함"
left = [n for n in service.list_notifications(date=DAY2) if (n.get("type") or "전날안내") == "전날안내"
        and not n.get("sent") and (n.get("send_status") or "") in ot.SENDABLE]
assert left == [], left
assert all(n.get("send_status") in ("보냄", "못 보냄") or n.get("sent") for n in service.list_notifications(date=DAY2)
           if n.get("type") == "전날안내")   # 보낸 것(·못 보낸 기록)만 남음
print(f"   승인 해제 · 다시 배차 · 변경안내 {res['plans'][0]['guides']}건")
assert ot.replan_for_reservation(rid, "u_op")["plans"][0]["approval_reset"] is False   # 이미 풀림

print("⑯ 운영자 알림 기록: 처리해도 남음")
feed = ot.operator_feed(days=3650, today=_dt.date(2026, 12, 31))
kinds = {x["kind"] for x in feed}
assert {"접수", "취소"} <= kinds, kinds
assert feed == sorted(feed, key=lambda x: x["time"], reverse=True)
print(f"   {len(feed)}건 ({', '.join(sorted(kinds))})")

store._store.path.unlink(missing_ok=True)
print("\n운영자 도구 시험 모두 통과 ✅")
