"""경고 문구 한국어로 바꾸기 시험 (labels.py).

실행 (backend 폴더에서):  py -3.12 test_labels.py
"""
import _fake_fastapi  # noqa: F401
import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_labels_data.json")
store._store.path.unlink(missing_ok=True)

import labels  # noqa: E402

S = store.get_store()
S.put("plans", "2026-11-20", {"date": "2026-11-20", "trips": [
    {"trip_id": "2026-11-20_WJSV_R2_ret_1200_1", "route_name": "남부 (신림·귀래)", "direction": "오는편",
     "depart_time": "12:00"},
    {"trip_id": "2026-11-20_WJSV_R3_out_3", "route_name": "북부 (소초·호저)", "direction": "가는편",
     "depart_time": "12:40"},
]})
S.put("reservations", "r788346ac", {"reservation_id": "r788346ac", "date": "2026-11-20", "time": "10:30"})
ok = 0


def same(got, want):
    global ok
    assert got == want, f"\n  나옴: {got}\n  기대: {want}"
    print(f"  ✓ {want}")
    ok += 1


plan = {"trip_id": "2026-11-20_WJSV_R2_ret_1200_1", "warnings": [
    "차량 부족: 2026-11-20_WJSV_R2_ret_1200_1 (12:00~13:48)",
    "차량 부족: 2026-11-20_WJSV_R3_out_3 (12:40~13:30)",
    "차량 부족: 2026-11-20_WJSV_R1_ret_1430_2 (14:30~15:10)",
    "배차에서 빠진 예약 5건 (확인 필요)",
]}
out = labels.readable(plan)
same(out["warnings"][0], "차량 부족: 남부 (신림·귀래) 귀가 차 12:00 출발 (12:00~13:48)")
same(out["warnings"][1], "차량 부족: 북부 (소초·호저) 병원 가는 차 12:40 출발 · 3번째 차 (12:40~13:30)")
same(out["warnings"][2], "차량 부족: 서부 (부론·문막·흥업) 귀가 차 14:30 출발 · 2번째 차 (14:30~15:10)")
same(out["warnings"][3], "배차에서 빠진 예약 5건 (확인 필요)")
same(out["trip_id"], "2026-11-20_WJSV_R2_ret_1200_1")  # 앱이 쓰는 번호 칸은 그대로
res = [{"reservation_id": "r1", "check_reasons": ["지난 날짜: 2026-11-20", "같은 날 같은 병원 중복 예약 (r788346ac)",
                                                   "같은 날 같은 병원 중복 예약 (r00000000)"]}]
out = labels.readable(res)
same(out[0]["check_reasons"][1], "같은 날 같은 병원 중복 예약 (11월 20일 오전 10:30 예약)")
same(out[0]["check_reasons"][2], "같은 날 같은 병원 중복 예약 (r00000000)")  # 없는 예약은 그대로
same(plan["warnings"][0], "차량 부족: 2026-11-20_WJSV_R2_ret_1200_1 (12:00~13:48)")  # 원본은 안 바뀜

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
