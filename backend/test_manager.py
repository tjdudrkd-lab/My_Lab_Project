"""A(재서) 2주차 기능을 백엔드에 연결한 것 시험: AI 운영 매니저 → 승인 → 영수증 → 귀가 확정.

/manager, /manager/{date}/approve, /receipts/text 주소가 부르는 함수를 그대로 부른다.
실행 (backend 폴더에서):  py -3.12 test_manager.py
진짜 창고 대신 backend/test_manager_data.json 에 저장한다 (Firebase 필요 없음).
"""
from datetime import date

import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_manager_data.json")
store._store.path.unlink(missing_ok=True)

import service  # noqa: E402  (ai_reader·dispatch 경로를 잡아 줌)
from ai_reader import after_visit, run_manager  # noqa: E402
from ai_reader.manager import approve as manager_approve  # noqa: E402
from fake_data import make_fake_reservations  # noqa: E402

TODAY = date(2026, 11, 25)
DAY = "2026-11-26"  # 내일


def senior_msg(rid):
    return service.list_notifications(date=DAY, reservation_id=rid, target="senior")[0]["message"]


print(f"준비: {DAY} 가짜 예약 30명 + 가짜 이름")
rows = make_fake_reservations(30, date=DAY)
service.add_fake_users([r["user_id"] for r in rows])
service.add_reservations(rows)

print("\n① POST /manager  {\"request\": \"내일 운행 계획 만들어줘\"}")
res = run_manager("내일 운행 계획 만들어줘", today=TODAY, use_llm=False)
print(f"  [{res['status']}] {res.get('date')} ({res['agent']})")
plan = service.get_plan(DAY)
assert plan["status"] == "승인 대기", plan["status"]
pending = [n for n in service.list_notifications(date=DAY) if n.get("send_status") == "승인 대기"]
print(f"  운행 {len(plan['trips'])}건, 안내문 {len(pending)}건 승인 대기")
assert pending

rid = plan["trips"][0]["stops"][0]["riders"][0]["reservation_id"]
assert "집에는" not in senior_msg(rid), "B 규칙: 진료 끝 호출 전에는 귀가 시각을 안내하지 않음"
print("  ✓ 호출 전 안내문에는 귀가 시각이 없음 (B 규칙 6)")

print(f"\n② POST /manager/{DAY}/approve")
ok = manager_approve(DAY, "op_test", today=TODAY)
print(f"  {ok['status']} · {ok['result']}")
assert service.get_plan(DAY)["status"] == "승인됨"

print(f"\n③ POST /receipts/text  (예약 {rid}의 영수증: 13:10 수납, 다음 예약 12/10)")
r = next(x for x in rows if x["reservation_id"] == rid)
receipt = (f"원주세브란스기독병원 진료비 영수증\n진료일자 {DAY}\n수납일시 {DAY} 13:10\n"
           "다음 진료 예약: 2026-12-10(목) 오전 10:30")
rep = after_visit(receipt, reservation_id=rid, today=date.fromisoformat(DAY), use_llm=False)
print(f"  [{rep['status']}] 진료 확인={rep['visit_confirmed']} · 귀가={rep['return']}")
for a in rep["actions"]:
    print(f"  - {a}")
assert rep["visit_confirmed"]
msg = senior_msg(rid)
assert "집에는" in msg, "호출 뒤에는 약속된 귀가 시각을 안내"
print("  ✓ 영수증(진료 끝 호출) 뒤 안내문에 귀가 시각이 들어감:")
print("    " + [l for l in msg.splitlines() if "집에는" in l][0])
nxt = rep.get("next_reservation")
assert nxt and nxt["date"] == "2026-12-10"
print(f"  ✓ 다음 예약 자동 등록: {nxt['date']} {nxt['time']} [{nxt['status']}]")

store._store.path.unlink(missing_ok=True)
print("\n모두 통과 ✅")
