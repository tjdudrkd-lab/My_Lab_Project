"""D(백엔드)용 연결 예제: 배차 모듈을 언제, 어떤 순서로 부르고 무엇을 저장·발송하나.

실제 Firestore 대신 파이썬 dict(store)에 저장하고, 알림은 print로 대신한다.
D는 store[...] = ... 부분을 Firestore 저장으로, notify(...)를 FCM 발송으로 바꾸면 된다.

흐름
  [전날 저녁]  예약 모으기 -> make_plan -> plans/{날짜} 저장
              -> 사람별 rider_view -> rider_views/{예약번호} 저장 + 전날 안내 발송
              -> 차량별 driver_view -> driver_views/{날짜}_{차량} 저장
  [당일]      어르신 "진료 끝" 호출(영수증 판독) -> confirm_return -> 새 plan 저장
              -> 본인에게 "몇 시 출발" 안내 + changes에 있는 사람에게 변경 안내
              추가 검사·지연·결행 -> replan -> 같은 방식으로 저장·안내

실행: python api_example.py
"""
import json

from fake_data import make_fake_reservations, pick_cases
from planner import confirm_return, make_plan, replan
from views import driver_view, josa, rider_view, short_time

store = {}          # Firestore 대신: "컬렉션/문서" -> 데이터


def save(path, data):
    store[path] = json.loads(json.dumps(data, ensure_ascii=False))   # Firestore에 넣을 수 있는 형태인지 확인 겸
    print(f"   저장  {path}")


def notify(reservation_id, text):
    print(f"   알림  {reservation_id} (어르신·보호자): {text}")


def publish(plan, date, rider_ids=None):
    """plan과 화면용 데이터를 저장한다. rider_ids를 주면 그 사람들 화면만 갱신."""
    save(f"plans/{date}", plan)
    ids = rider_ids if rider_ids is not None else [r["reservation_id"] for r in plan["reservations"]]
    for rid in ids:
        save(f"rider_views/{rid}", rider_view(plan, rid))
    for v in sorted({t["vehicle"] for t in plan["trips"] if t["vehicle"]}):
        save(f"driver_views/{date}_{v}", driver_view(plan, v, date))


def tell_changes(plan, changes):
    """changes = 다시 안내할 사람. 사람별로 새 시각을 알려 준다."""
    for rid in sorted({c["reservation_id"] for c in changes}):
        v = rider_view(plan, rid)
        if v["status"] == "대체 수단 필요":
            notify(rid, f"일정이 바뀌었어요 ({v['message']}). 운영 담당자가 연락드릴게요.")
        elif v["return"]:
            notify(rid, f"돌아오는 차가 바뀌었어요: {v['return']['time_text']} {v['return']['board_at']}")


if __name__ == "__main__":
    date = "2026-11-20"

    print("\n[전날 저녁] 운행 계획 만들기")
    plan = make_plan(make_fake_reservations(date=date))
    publish(plan, date)
    cases = pick_cases(plan)
    for rid in [r["reservation_id"] for r in plan["reservations"][:2]]:   # 예시로 두 명만 출력
        v = rider_view(plan, rid)
        if v["outbound"]:
            o = v["outbound"]
            notify(rid, f"내일 {short_time(o['pickup_time'])} {o['pickup_stop']}에서 {josa(o['vehicle_label'], '을를')} 타세요."
                        + (f" 준비: {', '.join(v['prep'])}" if v["prep"] else ""))

    rid, done = cases["ontime"]
    print(f"\n[당일 {done}] {rid} 어르신 '진료 끝' 호출")
    result = confirm_return(plan, rid, done)
    plan = result["plan"]
    publish(plan, date, rider_ids=[rid] + [c["reservation_id"] for c in result["changes"]])
    v = rider_view(plan, rid)
    notify(rid, f"{v['return']['time_text']}에 {v['return']['board_at']}에서 {josa(v['return']['vehicle_label'], '이가')} 출발해요.")
    tell_changes(plan, [c for c in result["changes"] if c["reservation_id"] != rid])

    print("\n[당일] 가장 늦은 가는 편 결행")
    result = replan(plan, {"type": "결행", "trip_id": cases["cancel_outbound"]})
    plan = result["plan"]
    publish(plan, date, rider_ids=result["affected"])
    tell_changes(plan, result["changes"])

    print(f"\n저장된 문서 {len(store)}개 (plans, rider_views, driver_views)")
