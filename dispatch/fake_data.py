"""가짜 예약 생성. 스키마 형식 그대로 만든다.

테스트용으로 일부러 넣은 상황:
- 11/20 강릉아산병원에 17명 -> 15명 넘어서 차량이 나뉘는지 확인
- '확인 필요' 2건 -> 배차에서 빠지는지 확인
"""
import random

from travel import HOSPITALS, STOPS

# 진료 종류별 (서류 종류, 준비사항, 동행 필요, 예상 체류시간)
VISIT_TYPES = [
    ("예약증", [], False, 1.5),                                   # 일반 외래 진료
    ("검사 안내문", ["채혈 후 1시간 뒤 진료"], False, 2.5),
    ("검사 안내문", ["전날 밤 9시 이후 금식", "보호자 동반 필수", "당일 운전 금지"], True, 3.0),  # 수면내시경
    ("검사 안내문", ["검사 4시간 전부터 금식"], False, 2.0),      # CT
    ("예약 문자", [], False, 1.0),                               # 단순 처방
]

TIMES = ["09:00", "09:30", "10:00", "10:30", "11:00", "11:30",
         "13:30", "14:00", "14:30", "15:00"]


def _stops_for(hospital_id):
    """그 병원을 주로 이용하는 거점 목록."""
    return [s["id"] for s in STOPS.values() if hospital_id in s["main_hospitals"]]


def _make(idx, date, hospital_id, rng, status="확정"):
    doc_type, prep, companion, stay = rng.choice(VISIT_TYPES)
    return {
        "reservation_id": f"r{idx:03d}",
        "user_id": f"u{idx:03d}",
        "pickup_stop": rng.choice(_stops_for(hospital_id)),
        "hospital": HOSPITALS[hospital_id]["name"],
        "date": date,
        "time": rng.choice(TIMES),
        "doc_type": doc_type,
        "prep": list(prep),
        "need_companion": companion,
        "stay_hours": stay,
        "confidence": round(rng.uniform(0.85, 0.99), 2) if status == "확정" else round(rng.uniform(0.4, 0.6), 2),
        "status": status,
    }


def make_fake_reservations(n=30, seed=42):
    rng = random.Random(seed)  # seed가 같으면 매번 같은 데이터
    plan = (
        [("2026-11-20", "GNAH")] * 17          # 정원 초과 테스트
        + [("2026-11-20", "WJSV")] * 5
        + [("2026-11-20", "CCSS")] * 2
        + [("2026-11-19", "KNUH")] * 2
        + [("2026-11-19", "WJSV")] * 2
    )
    rows = [_make(i + 1, d, h, rng) for i, (d, h) in enumerate(plan)]
    # 확인 필요 2건
    rows.append(_make(len(rows) + 1, "2026-11-20", "GNAH", rng, status="확인 필요"))
    rows.append(_make(len(rows) + 1, "2026-11-19", "KNUH", rng, status="확인 필요"))
    return rows[:n]


if __name__ == "__main__":
    import json
    print(json.dumps(make_fake_reservations()[:3], ensure_ascii=False, indent=2))
