"""서버 없이 통로 전체를 한 번에 시험해 보는 파일.

실행: VS Code에서 이 파일을 열고 오른쪽 위 ▷ 버튼  (또는 터미널에서  py test_flow.py)
      진짜 창고 대신 backend/test_data.json 에 저장한다 (Firebase 필요 없음)
"""
from datetime import date

import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_data.json")
store._store.path.unlink(missing_ok=True)

import service  # noqa: E402
from fake_data import make_fake_reservations  # noqa: E402  (B, service가 경로를 추가함)

TODAY = date(2026, 11, 13)
DAY = "2026-11-20"

print("① 예약: 글자 → A 판독 → 모양 맞추기 → 저장")
samples = [
    ("11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식", "u901", "S1"),
    ("원주기독병원 11/20 오후 2시 채혈", "u902", "S5"),
    ("다음 주 화요일 병원 예약", "u903", "S3"),                                 # 병원·시각 못 읽음
    ("11월 20일 오전 11시 원주세브란스기독병원 정형외과", "u901", "S1"),        # u901 중복
]
mine = []
for text, uid, stop in samples:
    r = service.add_reservation_from_text(text, uid, stop, today=TODAY, use_llm=False)
    mine.append(r)
    print(f"  [{r['status']}] {r['hospital']} {r['date']} {r['time']} 동행={r['need_companion']} "
          f"수면={r['sedation']} 체류={r['stay_hours']}h 준비={r['prep']}")
    for why in r["check_reasons"]:
        print(f"      - {why}")
assert [r["status"] for r in mine] == ["확정", "확정", "확인 필요", "확인 필요"]
assert "department" not in mine[0] and "source_text" not in mine[0], "민감정보가 저장되면 안 됨"

print("\n운영자가 '확인 필요' 1건을 직접 보고 취소")
service.set_reservation_status(mine[3]["reservation_id"], "취소")

print("\nB의 가짜 예약 30명 + 가짜 이름 추가")
fake = make_fake_reservations(30, date=DAY)
service.add_fake_users([r["user_id"] for r in fake] + [r["user_id"] for r in mine])
service.add_reservations(fake)

print(f"\n② 계획: {DAY} → B make_plan → 저장 → 운영자 승인")
plan = service.create_plan(DAY)
s = plan["summary"]
print(f"  예약 {s['reservations_in']}건 → 배차 {s['planned']}명, 제외 {s['excluded']}, 대체수단 {s['fallback']}, "
      f"운행 {len(plan['trips'])}건, 차량 {s['vehicles_used']}대 사용 (부족 {s['vehicle_shortage']})")
service.approve_plan(DAY)
assert service.get_plan(DAY)["status"] == "승인됨"
planned_ids = {rd["reservation_id"] for t in plan["trips"] for st in t["stops"] for rd in st["riders"]}
assert mine[0]["reservation_id"] in planned_ids and mine[1]["reservation_id"] in planned_ids

print("\n⑤ 안내 문구: A make_guide → notifications")
made = service.make_guides(DAY, today=TODAY, use_llm=False)
print(f"  {len(made)}건 저장")
for target in ("senior", "guardian", "driver"):
    note = service.list_notifications(date=DAY, reservation_id=mine[0]["reservation_id"], target=target)[0]
    print(f"  --- {target} ---\n  " + note["message"].replace("\n", "\n  "))
    assert "어르신 어르신" not in note["message"]

rid = mine[1]["reservation_id"]
print(f"\n③ 영수증: {rid} 진료가 13:20에 끝남 → B confirm_return")
res = service.receipt(DAY, rid, "13:20", today=TODAY)
print("  " + res["message"], f"/ 안내문 다시 {res['guides']}건")

print("\n④ 재계획: 진료 지연 40분 → B replan")
res = service.apply_event(DAY, {"type": "진료지연", "minutes": 40}, today=TODAY)
print(f"  {res['message']} → 바뀐 사람 {len(res['affected'])}명, 안내문 다시 {res['guides']}건")
assert service.get_plan(DAY)["status"] == "승인됨" and len(service.get_plan(DAY)["history"]) == 2

print("\n탑승권·음성 (PDF 변환 도구·음성 패키지가 없으면 HTML만 남고 이유를 알려 줌)")
t = service.make_ticket(DAY, mine[0]["reservation_id"], today=TODAY)
print(f"  탑승권: {t['ticket_url']}  음성: {t['voice_url']}")
for e in t["errors"]:
    print(f"  참고: {e[:90]}")
assert t["ticket_url"]

print("\n모두 통과 ✅")
