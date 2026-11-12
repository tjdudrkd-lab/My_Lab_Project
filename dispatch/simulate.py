"""운행 효율 시뮬레이션: 귀가 방식 3가지 비교.

같은 가짜 예약(30명)을 세 방식으로 돌려 비교한다. 데이터 한 세트로는 우연일 수 있으니
seed를 바꿔 가며 20세트를 만들어 평균을 낸다.

실제 진료는 예상대로 끝나지 않으므로, 실제 종료 시각 = 예상 + 오차(-20분 ~ +60분, 5분 단위)로 두고
영수증으로 그 시각을 알게 된다고 가정한다(done_time).
※ 즉시 출발·AI 결정은 실제 종료 시각을 보고 출발을 정하므로 조금 유리하게 계산된다.

  즉시 출발 (immediate) : 준비된 사람이 생기면 15분 안에 모인 사람끼리 바로 출발
  고정 회차 (fixed)     : 병원에서 2시간 간격(10·12·14·16·18·20시) 정해진 시각에 출발
  AI 결정  (ai)         : 예상 종료 시각을 보고 60분 안에 끝나는 사람끼리 묶어 출발

비교 기준 (개발계획서 '검증 방법')
  - 귀가 대기시간 평균·최대 (진료 끝 ~ 귀가차 출발, 수납·약국 30분 포함)
  - 필요 차량 수 (하루 중 동시에 움직이는 차량 최댓값)
  - 차량 운행 시간 합계 (운행거리 대신 사용)
  - 차량 1대당 하루 이송 인원 (1:1 병원동행은 하루 2~3명)

실행: python simulate.py
결과: output/simulation_result.csv (방식별 평균), output/simulation_detail.csv (데이터 세트별)
"""
import csv
import random
from pathlib import Path

from fake_data import make_fake_reservations
from planner import expected_done, make_plan, to_hhmm
from travel import CONFIG

MODES = [("immediate", "즉시 출발"), ("fixed", "고정 회차"), ("ai", "AI 결정")]
SEEDS = range(1, 21)
NOISE = (-20, 60)   # 실제 종료 = 예상 + 이 범위의 오차(분)
OUT = Path(__file__).parent / "output"


def with_actual_times(rows, seed):
    """예상 종료 시각에 오차를 더해 실제 종료 시각(done_time)을 만든다."""
    rng = random.Random(1000 + seed)
    for r in rows:
        r["done_time"] = to_hhmm(expected_done(r) + 5 * rng.randint(NOISE[0] // 5, NOISE[1] // 5))
    return rows


def run_once(mode, seed):
    old = CONFIG["return_mode"]
    CONFIG["return_mode"] = mode
    try:
        rows = with_actual_times(make_fake_reservations(30, seed=seed), seed)
        s = make_plan(rows)["summary"]
    finally:
        CONFIG["return_mode"] = old
    return {
        "mode": mode, "seed": seed,
        "wait_avg": s["return_wait_avg_min"],
        "wait_max": s["return_wait_max_min"],
        "return_trips": s["return_trips"],
        "vehicles_needed": s["vehicles_needed"],
        "shortage_with_3": s["vehicle_shortage"],
        "drive_min": s["drive_min_total"],
        "riders_per_vehicle": s["riders_per_vehicle"],
        "fallback": s["fallback"],
    }


def mean(xs):
    return round(sum(xs) / len(xs), 1)


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    detail = [run_once(m, s) for m, _ in MODES for s in SEEDS]

    table = []
    for mode, name in MODES:
        rows = [d for d in detail if d["mode"] == mode]
        table.append({
            "방식": name,
            "평균 대기(분)": mean([r["wait_avg"] for r in rows]),
            "최대 대기(분)": max(r["wait_max"] for r in rows),
            "귀가 운행 횟수": mean([r["return_trips"] for r in rows]),
            "필요 차량(평균)": mean([r["vehicles_needed"] for r in rows]),
            "필요 차량(최대)": max(r["vehicles_needed"] for r in rows),
            "3대일 때 부족 운행": mean([r["shortage_with_3"] for r in rows]),
            "운행 시간 합계(분)": mean([r["drive_min"] for r in rows]),
            "1대당 이송 인원": mean([r["riders_per_vehicle"] for r in rows]),
        })

    print(f"\n가짜 예약 30명 x 데이터 {len(SEEDS)}세트, 원주세브란스 1곳, 노선 3개,"
          f" 실제 종료 = 예상 {NOISE[0]}~+{NOISE[1]}분\n")
    keys = list(table[0])
    widths = [max(len(k), 8) for k in keys]
    print("  ".join(k.ljust(w) for k, w in zip(keys, widths)))
    for row in table:
        print("  ".join(str(row[k]).ljust(w) for k, w in zip(keys, widths)))
    print("\n참고: 1:1 병원동행은 차량 1대가 하루 2~3명 이송 (개발계획서)")
    print("대기 = 진료 끝 ~ 귀가차 출발 (수납·약국 30분 포함)")

    with open(OUT / "simulation_result.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=keys)
        w.writeheader()
        w.writerows(table)
    with open(OUT / "simulation_detail.csv", "w", newline="", encoding="utf-8-sig") as f:
        w = csv.DictWriter(f, fieldnames=list(detail[0]))
        w.writeheader()
        w.writerows(detail)
    print(f"\n저장: {OUT / 'simulation_result.csv'}")
