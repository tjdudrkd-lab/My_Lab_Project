"""가짜 예약 30명으로 make_plan()을 돌리고 결과를 출력한다.

실행: VS Code에서 이 파일을 열고 오른쪽 위 실행 버튼(▷)
결과 JSON: dispatch/output/plan_example.json
"""
import json
from pathlib import Path

from fake_data import make_fake_reservations
from planner import make_plan


def print_plan(plan):
    print("=" * 60)
    for t in plan["trips"]:
        print(f"\n[{t['date']}] {t['hospital']} {t['direction']}  "
              f"출발 {t['depart_time']} -> 도착 {t['arrive_time']}  ({t['passenger_count']}명)")
        for i, s in enumerate(t["stops"], 1):
            ids = []
            for r in s["riders"]:
                tag = r["reservation_id"] + ("*" if r["need_companion"] else "")
                if "wait_min" in r:
                    tag += f"(대기 {r['wait_min']}분)"
                ids.append(tag)
            verb = "승차" if t["direction"] == "가는편" else "하차"
            print(f"   {i}. {s['time']} {s['stop_name']} {verb}: {', '.join(ids)}")

    print("\n" + "=" * 60)
    print("* = 동행 필요")
    if plan["excluded"]:
        print("\n배차 제외:")
        for e in plan["excluded"]:
            print(f"   {e['reservation_id']} - {e['reason']}")
    if plan["warnings"]:
        print("\n주의:")
        for w in plan["warnings"]:
            print("   " + w)
    print("\n요약:")
    for k, v in plan["summary"].items():
        print(f"   {k}: {v}")


if __name__ == "__main__":
    reservations = make_fake_reservations(30)
    plan = make_plan(reservations)
    print_plan(plan)

    out_dir = Path(__file__).parent / "output"
    out_dir.mkdir(exist_ok=True)
    (out_dir / "fake_reservations.json").write_text(
        json.dumps(reservations, ensure_ascii=False, indent=2), encoding="utf-8")
    (out_dir / "plan_example.json").write_text(
        json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"\n저장: {out_dir / 'plan_example.json'}")
