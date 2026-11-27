"""가짜 예약 생성. 스키마 형식 그대로 만든다.

마을(탑승 거점)은 마을별 65세 이상 인구 비율대로 고른다 (stops.json의 pop_65plus_est,
주민등록 인구통계 2026년 10월). 그래서 문막읍이 가장 많고 부론·귀래면이 가장 적다.
하루 인원은 DAILY_RESERVATIONS(36명).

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

# 하루 예약 수 (확인 필요 2명 포함). 처음 6개 마을 기준 30명이었고, 흥업면을 더하면서 65세 이상 인구가
# 약 20% 늘어난 만큼(12,955 -> 15,572명) 36명으로 늘림. 실제 수요 자료가 생기면 바꿀 값.
DAILY_RESERVATIONS = 36

# 마을별 65세 이상 인구 = 셔틀 수요 비율
STOP_IDS = list(STOPS)
STOP_WEIGHTS = [STOPS[s].get("pop_65plus_est", 1) for s in STOP_IDS]


def _make(idx, date, time, rng, status="확정"):
    doc_type, prep, companion, stay = rng.choice(VISIT_TYPES)
    return {
        "reservation_id": f"r{idx:03d}",
        "user_id": f"u{idx:03d}",
        "pickup_stop": rng.choices(list(STOPS), weights=[STOPS[s].get("pop_65plus_est", 1) for s in STOPS])[0],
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


def make_fake_reservations(n=DAILY_RESERVATIONS, date="2026-11-20", seed=42):
    rng = random.Random(seed)  # seed가 같으면 매번 같은 데이터
    morning = round((n - 2) * 18 / 28)          # 확정 예약의 약 64%는 오전 (36명이면 22명)
    times = [rng.choice(MORNING) for _ in range(morning)] + [rng.choice(LATE) for _ in range(n - 2 - morning)]
    rows = [_make(i + 1, date, t, rng) for i, t in enumerate(times)]
    rows.append(_make(len(rows) + 1, date, "10:00", rng, status="확인 필요"))
    rows.append(_make(len(rows) + 1, date, "14:00", rng, status="확인 필요"))
    return rows[:n]



# ---------- 시연·테스트용 승객 고르기 ----------
def pick_cases(plan):
    """운행 계획에서 시연·테스트에 쓸 승객을 상황에 맞게 자동으로 고른다.
    (특정 예약번호를 직접 적으면 가짜 데이터가 바뀔 때마다 깨지므로)

    반환: {"early": (예약번호, 진료 끝 시각), "ontime": ..., "late": ...,
           "extra_test": 예약번호, "delay_group": [예약번호 3개], "cancel_outbound": trip_id}
    """
    from planner import expected_done, to_hhmm

    rows = {r["reservation_id"]: r for r in plan["reservations"]}
    riders = sorted(rd["reservation_id"] for t in plan["trips"] if t["direction"] == "오는편"
                    for s in t["stops"] for rd in s["riders"])
    exp = {rid: expected_done(rows[rid]) for rid in riders}

    def first(cond, used):
        return next(rid for rid in sorted(riders, key=lambda x: (exp[x], x)) if cond(rid) and rid not in used)

    used = set()
    early = first(lambda x: exp[x] >= 10 * 60 + 30, used); used.add(early)              # 오전 진료, 일찍 끝남
    ontime = first(lambda x: 12 * 60 <= exp[x] <= 13 * 60, used); used.add(ontime)     # 점심 무렵, 예상대로
    late = first(lambda x: 14 * 60 + 30 <= exp[x], used); used.add(late)               # 오후, 늦게 끝남
    extra = first(lambda x: 11 * 60 <= exp[x], used); used.add(extra)                   # 추가 검사
    # 같은 노선에서 비슷한 시간에 끝나는 3명 (진료 지연)
    route = lambda x: STOPS[rows[x]["pickup_stop"]]["route"]
    rest = [x for x in sorted(riders, key=lambda x: (exp[x], x)) if x not in used]
    group = next([a] + [b for b in rest if route(b) == route(a) and b != a][:2]
                 for a in rest if sum(route(b) == route(a) for b in rest) >= 3)
    outs = sorted((t for t in plan["trips"] if t["direction"] == "가는편"), key=lambda t: t["depart_time"])
    return {
        "early": (early, to_hhmm(exp[early] - 60)),
        "ontime": (ontime, to_hhmm(exp[ontime])),
        "late": (late, to_hhmm(exp[late] + 50)),
        "extra_test": extra,
        "delay_group": group,
        "cancel_outbound": outs[-1]["trip_id"],      # 가장 늦은 가는 편
    }


if __name__ == "__main__":
    import json
    print(json.dumps(make_fake_reservations()[:3], ensure_ascii=False, indent=2))
