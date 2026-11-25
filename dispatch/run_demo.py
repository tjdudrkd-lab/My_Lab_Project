"""배차 데모 (호출형 합승).

1) 가짜 예약 30명으로 make_plan() -> 하루 운행 계획
   - 가는 편: 전날 계획 (정적)
   - 오는 편: "진료 끝" 호출이 들어오면 같은 노선 사람끼리 최대 대기 안에 모아 출발 (동적)
2) "진료 끝" 호출 3건 -> confirm_return()
3) 추가 검사·진료 지연·결행 -> replan()

실행: VS Code에서 이 파일을 열고 오른쪽 위 실행 버튼(▷)
결과 JSON: dispatch/output/ 폴더
"""
import json
from pathlib import Path

from fake_data import make_fake_reservations
from planner import confirm_return, make_plan, replan
from travel import CONFIG

OUT = Path(__file__).parent / "output"


def print_plan(plan):
    print("=" * 70)
    print(f"귀가 방식: {'호출형 합승 (최대 대기 ' + str(CONFIG['max_wait_min']) + '분)' if plan['summary']['return_mode'] == 'call' else '고정 회차'}"
          f" / 차량: 정규 {CONFIG['vehicles']}대 + 예비 {CONFIG.get('spare_vehicles', 0)}대")
    for t in plan["trips"]:
        car = t["vehicle"] or "차량 없음!"
        head = f"[{car}] {t['direction']} {t['route_name']}"
        if t["direction"] == "오는편":
            head += "  호출 합승" if t.get("pooled") else f"  {t['round']} 회차"
            if t.get("delay_min"):
                head += f" (차가 없어 {t['delay_min']}분 늦게 출발)"
        print(f"\n{head}  출발 {t['depart_time']} -> 도착 {t['arrive_time']}  ({t['passenger_count']}명)")
        verb = "승차" if t["direction"] == "가는편" else "하차"
        for i, s in enumerate(t["stops"], 1):
            ids = []
            for r in s["riders"]:
                tag = r["reservation_id"] + ("*" if r["need_companion"] else "")
                if "idle_wait_min" in r:
                    kind = "호출" if r["confirmed"] else "예상"
                    tag += f"(진료끝 {r['done_time']} {kind}, 약 받고 대기 {r['idle_wait_min']}분)"
                ids.append(tag)
            print(f"   {i}. {s['time']} {s['stop_name']} {verb}: {', '.join(ids)}")

    print("\n" + "=" * 70)
    print("* = 동행 필요 / '약 받고 대기' = 수납·약국(30분)을 마친 뒤 귀가 차 출발까지 기다린 시간")
    for title, items in [("배차 제외", [f"{e['reservation_id']} - {e['reason']}" for e in plan["excluded"]]),
                         ("대체 귀가 필요", [f"{f['reservation_id']} - {f['reason']}" for f in plan["fallback"]]),
                         ("주의", plan["warnings"])]:
        if items:
            print(f"\n{title}:")
            for x in items:
                print("   " + x)
    print_summary(plan, "요약")


def print_summary(plan, title):
    s = plan["summary"]
    print(f"\n{title}:")
    print(f"   배차 {s['planned']}명 (제외 {s['excluded']}, 대체 수단 {s['fallback']})")
    print(f"   가는 편 {s['outbound_trips']}회 / 귀가 {s['return_trips']}회 (평균 {s['avg_riders_per_return']}명 합승)")
    print(f"   약 받고 대기: 평균 {s['idle_wait_avg_min']}분, 최대 {s['idle_wait_max_min']}분"
          f" (진료 끝부터: 평균 {s['return_wait_avg_min']}분, 최대 {s['return_wait_max_min']}분)")
    print(f"   예비 차량 사용 {s['spare_trips']}회 / 차가 없어 늦은 출발 {s['delayed_departures']}회"
          f" / 차량 부족 {s['vehicle_shortage']}회")


def _fmt(x):
    """승객 1명의 탑승 정보를 한 줄로."""
    if not x:
        return "-"
    if x["round"] == "대체 수단":
        return "대체 수단 필요"
    head = f"{x['round']} 출발 " if x["round"] else ""
    return f"{head}{x['vehicle'] or '차량없음'} {x['stop_time']}"


def print_changes(changes):
    if not changes:
        print("   바뀐 승객 없음")
    for c in changes:
        print(f"   {c['reservation_id']} {c['direction']}: {_fmt(c['before'])}  ->  {_fmt(c['after'])}")


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    reservations = make_fake_reservations(30)
    plan = make_plan(reservations)
    print_plan(plan)
    (OUT / "fake_reservations.json").write_text(json.dumps(reservations, ensure_ascii=False, indent=2), encoding="utf-8")
    (OUT / "plan_example.json").write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")

    # ---- "진료 끝" 호출 ----
    print("\n\n" + "#" * 70)
    print('"진료 끝" 호출 시나리오')
    print("#" * 70)
    calls = [
        ("r008", "09:25"),   # 예상(10:30)보다 일찍 끝남 -> 더 일찍 출발하는 차로
        ("r006", "12:30"),   # 예상대로 끝남 -> 그대로 확정
        ("r027", "15:50"),   # 예상(15:00)보다 늦게 끝남 -> 늦은 차로
    ]
    for rid, done in calls:
        result = confirm_return(plan, rid, done)
        print(f"\n[호출] {rid} 진료 끝 {done} -> {result['status']}"
              f" (귀가 출발 {result['before_round']} -> {result['after_round']})")
        print_changes(result["changes"])
        plan = result["plan"]
    print_summary(plan, "호출 반영 후 요약")
    (OUT / "plan_after_calls.json").write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")

    # ---- 추가 검사·지연·결행 ----
    print("\n\n" + "#" * 70)
    print("재계획 시나리오")
    print("#" * 70)
    def first_return_after(p, hhmm):
        return next(t for t in p["trips"] if t["direction"] == "오는편" and t["depart_time"] >= hhmm)["trip_id"]

    events = [
        lambda p: {"type": "추가검사", "reservation_id": "r016", "test": "CT"},
        lambda p: {"type": "진료지연", "minutes": 40, "reservation_ids": ["r005", "r010", "r015"]},
        lambda p: {"type": "결행", "trip_id": first_return_after(p, "14:00")},   # 차량 고장으로 귀가 차 하나 취소
        lambda p: {"type": "결행", "trip_id": "2026-11-20_WJSV_R3_out_3"},       # 북부 오후 가는 편 취소
    ]
    for make_event in events:
        result = replan(plan, make_event(plan))
        print(f"\n[이벤트] {result['message']}  -> 다시 안내할 승객 {len(result['affected'])}명:"
              f" {', '.join(result['affected']) or '없음'}")
        print_changes(result["changes"])
        plan = result["plan"]

    print_summary(plan, "재계획 후 요약")
    if plan["fallback"]:
        print("\n대체 수단 필요:")
        for f in plan["fallback"]:
            print(f"   {f['reservation_id']} - {f['reason']}")
    (OUT / "plan_after_replan.json").write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"\n저장: {OUT}")
