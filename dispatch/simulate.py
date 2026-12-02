"""운행 효율 시뮬레이션: 귀가 방식 비교 (고정 회차 vs 호출형 합승).

같은 가짜 예약(하루 36명)을 여러 방식으로 돌려 비교한다. 데이터 한 세트로는 우연일 수 있으니
seed를 바꿔 가며 20세트를 만들어 평균을 낸다.

실제 진료는 예상대로 끝나지 않으므로, 실제 종료 시각 = 예상 + 오차(-20분 ~ +60분, 5분 단위)로 두고
어르신이 그 시각에 "진료 끝" 호출을 한다고 가정한다(done_time).
호출형 합승은 호출이 들어온 순간까지의 정보만 써서 출발을 정한다 (앞으로 누가 끝날지 미리 모름).

  고정 회차   : 병원에서 2시간 간격(10·12·14·16·18·20시) 정해진 시각에 출발
  호출형 N분  : 같은 노선 첫 호출(약 받은 뒤) 후 최대 N분 안에 모인 사람끼리 출발, 정원이 차면 즉시
  + 순환      : 귀가 차가 마을에 내려 준 뒤 빈 차로 병원에 가지 않고 같은 노선 오후 진료자를 태워 옴

차량: 정규 3대 + 예비 1대 (config.json). 차가 없으면 출발이 늦어짐.

비교 기준
  - 약 받고 대기: 수납·약국(30분)을 마친 뒤 귀가 차 출발까지 기다린 시간 (평균·최대)
  - 진료 끝부터 대기: 진료가 끝난 뒤 귀가 차 출발까지 (수납·약국 포함)
  - 귀가 운행 횟수, 평균 합승 인원
  - 예비 차량 사용 횟수, 차가 없어 늦어진 출발 횟수
  - 차량 1대당 하루 이송 인원 (1:1 병원동행은 하루 2~3명)

실행: python simulate.py
결과: output/simulation_result.csv (방식별 평균), output/simulation_detail.csv (데이터 세트별)
"""
import csv
import random
from pathlib import Path

from fake_data import DAILY_RESERVATIONS, make_fake_reservations
from planner import expected_done, make_plan, to_hhmm, to_min
from travel import CONFIG, HOSPITAL_BY_NAME, get_distance_km

SCENARIOS = [
    ("즉시 출발", {"return_mode": "call", "max_wait_min": 0, "circular": False}),
    ("고정 회차(2시간)", {"return_mode": "fixed", "circular": False}),
    ("호출형 30분", {"return_mode": "call", "max_wait_min": 30, "circular": False}),
    ("호출형 30분 + 순환", {"return_mode": "call", "max_wait_min": 30, "circular": True}),
    ("호출형 45분", {"return_mode": "call", "max_wait_min": 45, "circular": False}),
    ("호출형 45분 + 순환", {"return_mode": "call", "max_wait_min": 45, "circular": True}),
    ("호출형 30분 + 순환, 예비 없음", {"return_mode": "call", "max_wait_min": 30, "circular": True,
                                    "spare_vehicles": 0}),
]
SEEDS = range(1, 21)
NOISE = (-20, 60)   # 실제 종료 = 예상 + 이 범위의 오차(분)
OUT = Path(__file__).parent / "output"


def with_actual_times(rows, seed):
    """예상 종료 시각에 오차를 더해 실제 종료 시각(done_time)을 만든다."""
    rng = random.Random(1000 + seed)
    for r in rows:
        r["done_time"] = to_hhmm(expected_done(r) + 5 * rng.randint(NOISE[0] // 5, NOISE[1] // 5))
    return rows


def driving_km(plan):
    """하루 운행거리 (km). 차고지 = 병원.
    가는 편: (병원 →) 첫 정류장 → … → 병원 / 귀가: 병원 → 정류장들 → 병원(빈 차) 또는 순환으로 다음 가는 편 첫 정류장.
    반환 (전체 km, 그중 빈 차 km)"""
    trips = {t["trip_id"]: t for t in plan["trips"] if t["vehicle"]}
    chained_out = {t["chained_to"] for t in trips.values() if t.get("chained_to")}
    total = empty = 0.0
    for t in trips.values():
        hid = HOSPITAL_BY_NAME[t["hospital"]]["id"]
        stops = [s["stop"] for s in t["stops"]]
        if t["direction"] == "가는편":
            path = stops + [hid]
            if t["trip_id"] not in chained_out:          # 순환이면 귀가 차가 이미 마을에 와 있음
                d = get_distance_km(hid, stops[0])
                total += d
                empty += d
        else:
            path = [hid] + stops
            nxt = trips.get(t.get("chained_to"))
            back = nxt["stops"][0]["stop"] if nxt else hid  # 빈 차로 병원 복귀 또는 다음 가는 편 마을로
            d = get_distance_km(stops[-1], back)
            total += d
            empty += d
        total += sum(get_distance_km(a, b) for a, b in zip(path, path[1:]))
    return round(total, 1), round(empty, 1)


def run_once(name, overrides, seed):
    old = {k: CONFIG.get(k) for k in overrides}
    CONFIG.update(overrides)
    try:
        plan = make_plan(with_actual_times(make_fake_reservations(seed=seed), seed))
        s = plan["summary"]
    finally:
        CONFIG.update(old)
    vehicles = CONFIG["vehicles"] + (1 if s["spare_trips"] else 0)
    km, empty_km = driving_km(plan)
    links, saved = s["circular_links"], s["deadhead_saved_min"]
    home, ride = [], []      # 약 받고 집 도착까지, 귀가 차 안 시간
    for t in plan["trips"]:
        if t["direction"] != "오는편":
            continue
        for st in t["stops"]:
            for r in st["riders"]:
                home.append(to_min(st["time"]) - to_min(r["ready_time"]))
                ride.append(to_min(st["time"]) - to_min(t["depart_time"]))
    return {
        "scenario": name, "seed": seed,
        "idle_avg": s["idle_wait_avg_min"], "idle_max": s["idle_wait_max_min"],
        "wait_avg": s["return_wait_avg_min"], "wait_max": s["return_wait_max_min"],
        "return_trips": s["return_trips"], "pool": s["avg_riders_per_return"],
        "spare": s["spare_trips"], "delayed": s["delayed_departures"],
        "shortage": s["vehicle_shortage"],
        "per_vehicle": round(s["planned"] / vehicles, 1),
        "links": links, "saved": saved,
        "home_avg": mean(home) if home else 0, "home_max": max(home) if home else 0,
        "ride_avg": mean(ride) if ride else 0,
        "km": km, "empty_km": empty_km, "needed": s["vehicles_needed"],
    }


DEMANDS = (36, 50, 70)          # 하루 이용자 수를 늘려 보는 비교 (즉시 출발 vs 채택)
DEMAND_SEEDS = range(1, 11)
DEMAND_SCENARIOS = [
    ("즉시 출발", {"return_mode": "call", "max_wait_min": 0, "circular": False}),
    ("호출형 30분 + 순환", {"return_mode": "call", "max_wait_min": 30, "circular": True}),
]


def demand_check():
    """이용자가 늘면 즉시 출발과 채택 방식의 차이가 어떻게 바뀌나 (각 10세트 평균)."""
    out = []
    for n in DEMANDS:
        for name, ov in DEMAND_SCENARIOS:
            rows = []
            for seed in DEMAND_SEEDS:
                old = {k: CONFIG.get(k) for k in ov}
                CONFIG.update(ov)
                try:
                    plan = make_plan(with_actual_times(make_fake_reservations(n=n, seed=seed), seed))
                finally:
                    CONFIG.update(old)
                s = plan["summary"]
                rows.append((s["idle_wait_avg_min"], s["idle_wait_max_min"], s["return_trips"],
                             driving_km(plan)[0], s["delayed_departures"]))
            out.append({
                "하루 이용자(명)": n, "방식": name,
                "약 받고 대기 평균(분)": mean([r[0] for r in rows]),
                "약 받고 대기 최대(분)": max(r[1] for r in rows),
                "귀가 운행(회)": mean([r[2] for r in rows]),
                "하루 운행거리(km)": mean([r[3] for r in rows]),
                "차 없어 늦은 출발(회)": mean([r[4] for r in rows]),
            })
    return out


def mean(xs):
    return round(sum(xs) / len(xs), 1)


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    detail = [run_once(n, o, s) for n, o in SCENARIOS for s in SEEDS]

    table = []
    for name, _ in SCENARIOS:
        rows = [d for d in detail if d["scenario"] == name]
        table.append({
            "방식": name,
            "약 받고 대기 평균(분)": mean([r["idle_avg"] for r in rows]),
            "약 받고 대기 최대(분)": max(r["idle_max"] for r in rows),
            "진료 끝부터 대기 평균(분)": mean([r["wait_avg"] for r in rows]),
            "약 받고 집 도착까지 평균(분)": mean([r["home_avg"] for r in rows]),
            "약 받고 집 도착까지 최대(분)": max(r["home_max"] for r in rows),
            "귀가 차 안 평균(분)": mean([r["ride_avg"] for r in rows]),
            "귀가 운행(회)": mean([r["return_trips"] for r in rows]),
            "평균 합승(명)": mean([r["pool"] for r in rows]),
            "예비 차량 사용(회)": mean([r["spare"] for r in rows]),
            "차 없어 늦은 출발(회)": mean([r["delayed"] for r in rows]),
            "차량 부족(회)": mean([r["shortage"] for r in rows]),
            "순환 연결(회)": mean([r["links"] for r in rows]),
            "줄어든 빈 차 이동(분)": mean([r["saved"] for r in rows]),
            "1대당 이송(명)": mean([r["per_vehicle"] for r in rows]),
            "하루 운행거리(km)": mean([r["km"] for r in rows]),
            "그중 빈 차(km)": mean([r["empty_km"] for r in rows]),
            "동시에 필요한 차량(대)": max(r["needed"] for r in rows),
        })

    print(f"\n가짜 예약 {DAILY_RESERVATIONS}명 x 데이터 {len(SEEDS)}세트, 원주세브란스 1곳, 노선 3개,"
          f" 차량 {CONFIG['vehicles']}+예비 {CONFIG.get('spare_vehicles', 0)}대,"
          f" 실제 종료 = 예상 {NOISE[0]}~+{NOISE[1]}분\n")
    for row in table:
        print(f"[{row['방식']}]")
        for k, v in list(row.items())[1:]:
            print(f"   {k}: {v}")
    # 개발계획서 정량 목표와 비교
    by = {r["방식"]: r for r in table}
    pick, fixed, now = by["호출형 30분 + 순환"], by["고정 회차(2시간)"], by["즉시 출발"]
    k = "약 받고 대기 평균(분)"
    per = pick["1대당 이송(명)"]
    print("\n=== 개발계획서 목표 확인 (채택: 호출형 30분 + 순환, 차량 3 + 예비 1) ===")
    print(f"1) 귀가 평균 대기: 채택 {pick[k]}분 / 고정 회차 {fixed[k]}분 / 즉시 출발 {now[k]}분"
          f"  → 고정 회차 대비 {round((1 - pick[k] / fixed[k]) * 100)}% 감소")
    print(f"   (즉시 출발은 한 명씩 바로 떠나서 차가 금방 모자라고, 운행 {now['귀가 운행(회)']}회·"
          f"차 없어 늦은 출발 {now['차 없어 늦은 출발(회)']}회)")
    print(f"   최대 대기: 채택 {pick['약 받고 대기 최대(분)']}분 / 고정 회차 {fixed['약 받고 대기 최대(분)']}분"
          f" / 즉시 출발 {now['약 받고 대기 최대(분)']}분")
    print(f"   하루 운행거리: 채택 {pick['하루 운행거리(km)']}km / 고정 회차 {fixed['하루 운행거리(km)']}km"
          f" / 즉시 출발 {now['하루 운행거리(km)']}km (빈 차 {pick['그중 빈 차(km)']} / "
          f"{fixed['그중 빈 차(km)']} / {now['그중 빈 차(km)']}km)")
    print(f"   동시에 필요한 차량: 채택 {pick['동시에 필요한 차량(대)']}대 / 고정 회차 "
          f"{fixed['동시에 필요한 차량(대)']}대 / 즉시 출발 {now['동시에 필요한 차량(대)']}대")
    print(f"2) 차량 1대당 하루 이송: {per}명 = 1:1 동행(2~3명)의 {per / 3:.1f}~{per / 2:.1f}배"
          f" (예비 차량도 1대로 셈. 예비 없이 3대면 {by['호출형 30분 + 순환, 예비 없음']['1대당 이송(명)']}명)")
    demand = demand_check()
    print(f"\n=== 이용자가 늘면? 즉시 출발 vs 채택 (각 {len(DEMAND_SEEDS)}세트 평균, 차량 3 + 예비 1) ===")
    print("이용자  방식                평균 대기  최대 대기  귀가 운행  운행거리  늦은 출발")
    for r in demand:
        print(f"{r['하루 이용자(명)']:>4}명  {r['방식']:<16} {r['약 받고 대기 평균(분)']:>6}분 {r['약 받고 대기 최대(분)']:>7}분"
              f" {r['귀가 운행(회)']:>7}회 {r['하루 운행거리(km)']:>8}km {r['차 없어 늦은 출발(회)']:>6}회")
    with open(OUT / "simulation_demand.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=list(demand[0]))
        w.writeheader()
        w.writerows(demand)

    print("\n참고: 1:1 병원동행은 차량 1대가 하루 2~3명 이송 (개발계획서)")
    print("약 받고 대기 = 수납·약국(30분)을 마친 뒤 귀가 차 출발까지")

    with open(OUT / "simulation_result.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=list(table[0]))
        w.writeheader()
        w.writerows(table)
    with open(OUT / "simulation_detail.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=list(detail[0]))
        w.writeheader()
        w.writerows(detail)
    print(f"\n저장: {OUT / 'simulation_result.csv'}")
