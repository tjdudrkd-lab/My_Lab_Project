"""배차 데모.

1) 가짜 예약 30명으로 make_plan() -> 운행 계획 출력
2) 영수증 3건이 들어왔다고 가정하고 confirm_return() -> 귀가 회차 확정/조정 확인

실행: VS Code에서 이 파일을 열고 오른쪽 위 실행 버튼(▷)
결과 JSON: dispatch/output/ 폴더
"""
import json
from pathlib import Path

from fake_data import make_fake_reservations
from planner import confirm_return, make_plan

OUT = Path(__file__).parent / "output"


def print_plan(plan):
    print("=" * 64)
    for t in plan["trips"]:
        car = t["vehicle"] or "차량 없음!"
        head = f"[{car}] {t['direction']} {t['route_name']}"
        if t["direction"] == "오는편":
            head += f"  {t['round']} 회차"
        print(f"\n{head}  출발 {t['depart_time']} -> 도착 {t['arrive_time']}  ({t['passenger_count']}명)")
        verb = "승차" if t["direction"] == "가는편" else "하차"
        for i, s in enumerate(t["stops"], 1):
            ids = []
            for r in s["riders"]:
                tag = r["reservation_id"] + ("*" if r["need_companion"] else "")
                if "wait_min" in r:
                    tag += f"(끝 {r['done_time']}{' 확정' if r['confirmed'] else ' 예상'}, 대기 {r['wait_min']}분)"
                ids.append(tag)
            print(f"   {i}. {s['time']} {s['stop_name']} {verb}: {', '.join(ids)}")

    print("\n" + "=" * 64)
    print("* = 동행 필요 / 대기 = 진료 끝 ~ 귀가차 출발 (수납·약국 포함)")
    for title, items in [("배차 제외", [f"{e['reservation_id']} - {e['reason']}" for e in plan["excluded"]]),
                         ("대체 귀가 필요", [f"{f['reservation_id']} - {f['reason']}" for f in plan["fallback"]]),
                         ("주의", plan["warnings"])]:
        if items:
            print(f"\n{title}:")
            for x in items:
                print("   " + x)
    print("\n요약:")
    for k, v in plan["summary"].items():
        print(f"   {k}: {v}")


def print_receipt(rid, done, result):
    print(f"\n[영수증] {rid} 진료 종료 {done} -> {result['status']}"
          f" (귀가 회차 {result['before_round']} -> {result['after_round']})")
    if not result["changes"]:
        print("   바뀐 승객 없음")
    for c in result["changes"]:
        b, a = c["before"] or {}, c["after"] or {}
        print(f"   {c['reservation_id']} {c['direction']}: "
              f"{b.get('round')}회차 {b.get('vehicle')} {b.get('stop_time')}"
              f"  ->  {a.get('round')}회차 {a.get('vehicle')} {a.get('stop_time')}")


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    reservations = make_fake_reservations(30)
    plan = make_plan(reservations)
    print_plan(plan)
    (OUT / "fake_reservations.json").write_text(json.dumps(reservations, ensure_ascii=False, indent=2), encoding="utf-8")
    (OUT / "plan_example.json").write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")

    # ---- 1번 기능: 영수증이 들어오면 귀가 회차 확정 ----
    print("\n\n" + "#" * 64)
    print("영수증 도착 시나리오")
    print("#" * 64)
    receipts = [
        ("r008", "09:25"),   # 예상(10:30)보다 일찍 끝남 -> 앞 회차로
        ("r006", "13:10"),   # 예상(12:30)과 비슷 -> 그대로 확정
        ("r027", "15:50"),   # 예상(15:00)보다 늦게 끝남 -> 뒤 회차로
    ]
    for rid, done in receipts:
        result = confirm_return(plan, rid, done)
        print_receipt(rid, done, result)
        plan = result["plan"]

    print("\n영수증 반영 후 요약:")
    for k, v in plan["summary"].items():
        print(f"   {k}: {v}")
    (OUT / "plan_after_receipts.json").write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"\n저장: {OUT}")
