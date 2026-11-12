"""배차 데모.

1) 가짜 예약 30명으로 make_plan() -> 운행 계획 출력
2) 영수증 3건이 들어왔다고 가정하고 confirm_return() -> 귀가 회차 확정/조정 확인

실행: VS Code에서 이 파일을 열고 오른쪽 위 실행 버튼(▷)
결과 JSON: dispatch/output/ 폴더
"""
import json
from pathlib import Path

from fake_data import make_fake_reservations
from planner import confirm_return, make_plan, replan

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
    print_changes(result["changes"])


def _fmt(x):
    """승객 1명의 탑승 정보를 한 줄로."""
    if not x:
        return "-"
    if x["round"] == "대체 수단":
        return "대체 수단 필요"
    head = f"{x['round']}회차 " if x["round"] else ""
    return f"{head}{x['vehicle'] or '차량없음'} {x['stop_time']}"


def print_changes(changes):
    if not changes:
        print("   바뀐 승객 없음")
    for c in changes:
        print(f"   {c['reservation_id']} {c['direction']}: {_fmt(c['before'])}  ->  {_fmt(c['after'])}")


def print_replan(result):
    print(f"\n[이벤트] {result['message']}  -> 영향받는 승객 {len(result['affected'])}명: {', '.join(result['affected']) or '없음'}")
    print_changes(result["changes"])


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

    # ---- 2번 기능: 추가 검사·지연·결행이 생기면 다시 짜기 ----
    print("\n\n" + "#" * 64)
    print("재계획 시나리오")
    print("#" * 64)
    events = [
        {"type": "추가검사", "reservation_id": "r004", "test": "CT"},
        {"type": "진료지연", "minutes": 40, "reservation_ids": ["r005", "r010", "r015"]},
        {"type": "결행", "date": "2026-11-20", "round": "16:00"},              # 폭설로 16시 회차 전 노선 취소
        {"type": "결행", "trip_id": "2026-11-20_WJSV_R3_out_3"},             # 차량이 없던 북부 가는 편 취소
    ]
    for ev in events:
        result = replan(plan, ev)
        print_replan(result)
        plan = result["plan"]

    print("\n재계획 후 요약:")
    for k, v in plan["summary"].items():
        print(f"   {k}: {v}")
    if plan["fallback"]:
        print("\n대체 수단 필요:")
        for f in plan["fallback"]:
            print(f"   {f['reservation_id']} - {f['reason']}")
    (OUT / "plan_after_replan.json").write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"\n저장: {OUT}")
