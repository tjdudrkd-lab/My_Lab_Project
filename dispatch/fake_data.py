"""가짜 예약 생성. 스키마 형식 그대로 만든다.

테스트용으로 일부러 넣은 상황:
- 오전 9~10시 예약을 몰아서 -> 정원 15명이 넘으면 차가 나뉘는지 확인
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

MORNING = ["09:00", "09:30", "10:00", "10:30"]
LATE = ["11:00", "11:30", "13:30", "14:00", "14:30", "15:00"]

HOSPITAL = next(iter(HOSPITALS.values()))  # 원주세브란스기독병원


def _make(idx, date, time, rng, status="확정"):
    doc_type, prep, companion, stay = rng.choice(VISIT_TYPES)
    return {
        "reservation_id": f"r{idx:03d}",
        "user_id": f"u{idx:03d}",
        "pickup_stop": rng.choice(list(STOPS)),
        "hospital": HOSPITAL["name"],
        "date": date,
        "time": time,
        "doc_type": doc_type,
        "prep": list(prep),
        "need_companion": companion,
        "stay_hours": stay,
        "confidence": round(rng.uniform(0.85, 0.99), 2) if status == "확정" else round(rng.uniform(0.4, 0.6), 2),
        "status": status,
    }


def make_fake_reservations(n=30, date="2026-11-20", seed=42):
    rng = random.Random(seed)  # seed가 같으면 매번 같은 데이터
    times = [rng.choice(MORNING) for _ in range(18)] + [rng.choice(LATE) for _ in range(n - 20)]
    rows = [_make(i + 1, date, t, rng) for i, t in enumerate(times)]
    rows.append(_make(len(rows) + 1, date, "10:00", rng, status="확인 필요"))
    rows.append(_make(len(rows) + 1, date, "14:00", rng, status="확인 필요"))
    return rows[:n]


if __name__ == "__main__":
    import json
    print(json.dumps(make_fake_reservations()[:3], ensure_ascii=False, indent=2))
