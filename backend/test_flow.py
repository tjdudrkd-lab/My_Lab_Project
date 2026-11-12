"""서버 없이 통로 2개를 한 번에 시험해 보는 파일.

실행: VS Code에서 이 파일을 열고 오른쪽 위 ▷ 버튼
      (Firebase 열쇠 파일이 없으면 backend/test_data.json 에 저장된다)
"""
from datetime import date

import store

# 시험할 때는 진짜 창고 대신 따로 만든 파일에 저장
store._store = store.LocalStore(store.BACKEND_DIR / "test_data.json")
store._store.path.unlink(missing_ok=True)

import service  # noqa: E402

TODAY = date(2026, 11, 12)

print("① 예약 통로: 글자 → 판독 → 저장")
samples = [
    ("11월 20일 10시 30분 강릉아산병원 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식", "u901", "S1"),
    ("원주세브란스 11/20 오후 2시 진료. 채혈 후 1시간 뒤 진료", "u902", "S3"),
    ("다음 주 화요일 병원 예약", "u903", "S2"),                              # 날짜·병원 못 읽음
    ("11월 20일 10시 30분 강릉아산병원 외래 진료", "u901", "S1"),            # u901 중복
]
for text, uid, stop in samples:
    r = service.add_reservation_from_text(text, uid, stop, today=TODAY)
    print(f"  [{r['status']}] {r['hospital']} {r['date']} {r['time']} 동행={r['need_companion']} "
          f"체류={r['stay_hours']}h 준비={r['prep']}")
    for why in r["check_reasons"]:
        print(f"      - {why}")

print("\nB의 가짜 예약 30명 추가")
from fake_data import make_fake_reservations  # noqa: E402  (service가 dispatch 경로를 이미 추가함)
service.add_reservations(make_fake_reservations(30))

print("\n② 운행 계획 통로: 2026-11-20 계획 만들기 → 저장")
plan = service.create_plan("2026-11-20")
saved = service.get_plan("2026-11-20")
print(f"  상태: {saved['status']}  운행 {len(saved['trips'])}건  제외 {len(saved['excluded'])}건")
print(f"  요약: {saved['summary']}")
for e in saved["excluded"]:
    print(f"  제외: {e['reservation_id']} - {e['reason']}")

print("\n운영자 승인")
print("  상태:", service.approve_plan("2026-11-20")["status"])

# 11/20 예약 28건 = 직접 넣은 3건(확정 2 + 중복 1) + B의 가짜 25건(확정 24 + 확인 필요 1)
assert saved["summary"]["reservations_in"] == 28
assert saved["summary"]["planned"] == 26
assert service.get_plan("2026-11-20")["status"] == "승인됨"
print("\n모두 통과 ✅")
