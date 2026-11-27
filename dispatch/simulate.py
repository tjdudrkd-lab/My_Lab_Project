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
from planner import expected_done, make_plan, to_hhmm
from travel import CONFIG

SCENARIOS = [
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


def run_once(name, overrides, seed):
    old = {k: CONFIG.get(k) for k in overrides}
    CONFIG.update(overrides)
    try:
        s = make_plan(with_actual_times(make_fake_reservations(seed=seed), seed))["summary"]
    finally:
        CONFIG.update(old)
    vehicles = CONFIG["vehicles"] + (1 if s["spare_trips"] else 0)
    links, saved = s["circular_links"], s["deadhead_saved_min"]
    return {
        "scenario": name, "seed": seed,
        "idle_avg": s["idle_wait_avg_min"], "idle_max": s["idle_wait_max_min"],
        "wait_avg": s["return_wait_avg_min"], "wait_max": s["return_wait_max_min"],
        "return_trips": s["return_trips"], "pool": s["avg_riders_per_return"],
        "spare": s["spare_trips"], "delayed": s["delayed_departures"],
        "shortage": s["vehicle_shortage"],
        "per_vehicle": round(s["planned"] / vehicles, 1),
        "links": links, "saved": saved,
    }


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
            "귀가 운행(회)": mean([r["return_trips"] for r in rows]),
            "평균 합승(명)": mean([r["pool"] for r in rows]),
            "예비 차량 사용(회)": mean([r["spare"] for r in rows]),
            "차 없어 늦은 출발(회)": mean([r["delayed"] for r in rows]),
            "차량 부족(회)": mean([r["shortage"] for r in rows]),
            "순환 연결(회)": mean([r["links"] for r in rows]),
            "줄어든 빈 차 이동(분)": mean([r["saved"] for r in rows]),
            "1대당 이송(명)": mean([r["per_vehicle"] for r in rows]),
        })

    print(f"\n가짜 예약 {DAILY_RESERVATIONS}명 x 데이터 {len(SEEDS)}세트, 원주세브란스 1곳, 노선 3개,"
          f" 차량 {CONFIG['vehicles']}+예비 {CONFIG.get('spare_vehicles', 0)}대,"
          f" 실제 종료 = 예상 {NOISE[0]}~+{NOISE[1]}분\n")
    for row in table:
        print(f"[{row['방식']}]")
        for k, v in list(row.items())[1:]:
            print(f"   {k}: {v}")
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
