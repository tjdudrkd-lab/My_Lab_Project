"""배차 모듈.

입구 함수
- make_plan(reservations) -> plan          : 예약 목록 -> 운행 계획
- confirm_return(plan, reservation_id, done_time) -> {"plan", "changes"}
                                           : 영수증이 들어오면 귀가 회차 확정/조정
- diff_plans(old_plan, new_plan) -> list   : 두 계획을 비교해 바뀐 승객 목록 (안내문 다시 보낼 사람)

규칙
1. status가 '확정'인 예약만 배차 (그 외는 excluded에 사유와 함께)
2. 노선(서부·남부·북부)별로 따로 운행. 같은 노선 마을끼리만 한 차에 탐
   가는 편: 예약시각이 outbound_window_min 안에 드는 사람끼리, 최대 vehicle_capacity명
   - 승차 순서: 병원에서 먼 거점부터
   - 병원 도착 = 가장 이른 예약시각 - arrival_margin_min
3. 오는 편: 고정 귀가 회차(return_rounds) 중 '준비 완료 시각' 이후 첫 회차에 배정
   - 준비 완료 = 진료 종료 + after_done_min (수납·약국)
   - 진료 종료 = 영수증이 들어왔으면 그 시각(done_time), 아니면 예상(예약시각 + stay_hours)
   - 막차 이후에 끝나면 fallback(대체 귀가 수단 필요)
4. 차량: vehicles대를 시간 순서대로 배정. 모자라면 warnings에 '차량 부족'
"""
from copy import deepcopy

from travel import CONFIG, HOSPITAL_BY_NAME, ROUTES, STOPS, get_travel_time


# ---------- 시간 도우미 ----------
def to_min(hhmm):
    h, m = hhmm.split(":")
    return int(h) * 60 + int(m)


def to_hhmm(minutes):
    minutes = round(minutes)
    return f"{minutes // 60:02d}:{minutes % 60:02d}"


def expected_done(r):
    """예상 진료 종료 시각(분)."""
    return to_min(r["time"]) + round(r["stay_hours"] * 60)


def done_min(r):
    """진료 종료 시각(분). 영수증이 들어왔으면 실제 시각, 아니면 예상."""
    return to_min(r["done_time"]) if r.get("done_time") else expected_done(r)


def pick_round(ready_min):
    """준비 완료 시각 이후 첫 귀가 회차. 없으면 None(막차 이후)."""
    for t in CONFIG["return_rounds"]:
        if to_min(t) >= ready_min:
            return t
    return None


# ---------- 검증 ----------
def _check(r):
    if r.get("status", "확정") != "확정":
        return r.get("status")
    if r["hospital"] not in HOSPITAL_BY_NAME:
        return "등록되지 않은 병원"
    if r.get("pickup_stop") not in STOPS:
        return "등록되지 않은 거점"
    return None


# ---------- 묶기 ----------
def _chunk(rows, key, window, cap):
    """정렬된 목록을 '첫 사람 기준 window분 이내 & 최대 cap명' 단위로 자른다."""
    groups, cur = [], []
    for r in rows:
        if cur and (key(r) - key(cur[0]) > window or len(cur) >= cap):
            groups.append(cur)
            cur = []
        cur.append(r)
    if cur:
        groups.append(cur)
    return groups


def _rider(r):
    return {
        "reservation_id": r["reservation_id"],
        "user_id": r["user_id"],
        "appointment": r["time"],
        "need_companion": r["need_companion"],
        "note": "동행 필요" if r["need_companion"] else "",
    }


def _by_stop(group, order_ids):
    rows = {}
    for r in group:
        rows.setdefault(r["pickup_stop"], []).append(r)
    return [(sid, rows[sid]) for sid in order_ids]


# ---------- 가는 편 / 오는 편 ----------
def _outbound(date, hosp, route, group, seq):
    hid = hosp["id"]
    stop_ids = sorted({r["pickup_stop"] for r in group},
                      key=lambda s: get_travel_time(s, hid), reverse=True)  # 먼 곳부터
    arrive = min(to_min(r["time"]) for r in group) - CONFIG["arrival_margin_min"]

    times = [0] * len(stop_ids)
    times[-1] = arrive - get_travel_time(stop_ids[-1], hid)
    for i in range(len(stop_ids) - 2, -1, -1):
        times[i] = times[i + 1] - get_travel_time(stop_ids[i], stop_ids[i + 1]) - CONFIG["boarding_min"]

    stops = [{"stop": sid, "stop_name": STOPS[sid]["name"], "time": to_hhmm(t),
              "riders": [_rider(r) for r in rows]}
             for (sid, rows), t in zip(_by_stop(group, stop_ids), times)]
    return {
        "trip_id": f"{date}_{hid}_{route}_out_{seq}",
        "date": date,
        "direction": "가는편",
        "hospital": hosp["name"],
        "route": route,
        "route_name": ROUTES[route],
        "depart_time": stops[0]["time"],
        "arrive_time": to_hhmm(arrive),
        "passenger_count": len(group),
        "stops": stops,
        # 차량이 병원(차고지)에서 첫 거점까지 빈 차로 가는 시간까지 포함
        "_busy": (times[0] - get_travel_time(hid, stop_ids[0]), arrive),
    }


def _return(date, hosp, route, group, round_time, seq):
    hid = hosp["id"]
    depart = to_min(round_time)
    stop_ids = sorted({r["pickup_stop"] for r in group},
                      key=lambda s: get_travel_time(hid, s))  # 가까운 곳부터 내려줌

    t, prev, times = depart, hid, []
    for sid in stop_ids:
        t += get_travel_time(prev, sid) + (CONFIG["boarding_min"] if prev != hid else 0)
        times.append(t)
        prev = sid

    stops = []
    for (sid, rows), t in zip(_by_stop(group, stop_ids), times):
        riders = []
        for r in rows:
            info = _rider(r)
            info["done_time"] = to_hhmm(done_min(r))
            info["confirmed"] = bool(r.get("done_time"))   # 영수증으로 확정됐는지
            info["wait_min"] = depart - done_min(r)         # 진료 끝 ~ 출발 (수납·약국 포함)
            riders.append(info)
        stops.append({"stop": sid, "stop_name": STOPS[sid]["name"], "time": to_hhmm(t), "riders": riders})

    return {
        "trip_id": f"{date}_{hid}_{route}_ret_{round_time.replace(':', '')}_{seq}",
        "date": date,
        "direction": "오는편",
        "hospital": hosp["name"],
        "route": route,
        "route_name": ROUTES[route],
        "round": round_time,
        "depart_time": round_time,
        "arrive_time": stops[-1]["time"],
        "passenger_count": len(group),
        "stops": stops,
        # 마지막 거점에서 병원(차고지)으로 돌아오는 시간까지 포함
        "_busy": (depart, times[-1] + get_travel_time(stop_ids[-1], hid)),
    }


# ---------- 차량 배정 ----------
def _assign_vehicles(trips):
    """시간 순서대로 비어 있는 차량에 배정. 모자라면 경고."""
    warnings = []
    names = [f"V{i}" for i in range(1, CONFIG["vehicles"] + 1)]
    for date in sorted({t["date"] for t in trips}):
        free_at = {v: -1 for v in names}
        for t in sorted((t for t in trips if t["date"] == date), key=lambda t: t["_busy"][0]):
            start, end = t["_busy"]
            free = [v for v in names if free_at[v] <= start]
            if free:
                t["vehicle"] = free[0]
                free_at[free[0]] = end
            else:
                t["vehicle"] = None
                warnings.append(f"차량 부족: {t['trip_id']} ({to_hhmm(start)}~{to_hhmm(end)})")
            t["vehicle_busy"] = [to_hhmm(start), to_hhmm(end)]
            del t["_busy"]
    return warnings


# ---------- 입구 함수 ----------
def make_plan(reservations: list[dict]) -> dict:
    """예약 목록 -> 운행 계획.

    반환 형식
    {
      "dates": [...],
      "trips": [가는편/오는편 운행 목록, 각 운행에 vehicle],
      "excluded": [{"reservation_id", "reason"}],
      "fallback": [{"reservation_id", "done_time", "reason"}],   # 막차 이후
      "warnings": [문자열],
      "summary": {...},
      "reservations": [입력 예약 + return_round]  # confirm_return/replan에서 다시 쓰기 위해 보관
    }
    """
    rows = deepcopy(reservations)
    ok, excluded, fallback = [], [], []
    for r in rows:
        reason = _check(r)
        if reason:
            excluded.append({"reservation_id": r.get("reservation_id"), "reason": reason})
            continue
        r["return_round"] = pick_round(done_min(r) + CONFIG["after_done_min"])
        if r["return_round"] is None:
            fallback.append({"reservation_id": r["reservation_id"], "done_time": to_hhmm(done_min(r)),
                             "reason": f"막차({CONFIG['return_rounds'][-1]}) 이후 종료 - 대체 귀가 수단 필요"})
        ok.append(r)

    cap = CONFIG["vehicle_capacity"]
    trips = []
    groups = {}
    for r in ok:
        groups.setdefault((r["date"], r["hospital"]), []).append(r)

    for (date, hosp_name), day in sorted(groups.items()):
        hosp = HOSPITAL_BY_NAME[hosp_name]
        for route in ROUTES:
            group = [r for r in day if STOPS[r["pickup_stop"]]["route"] == route]

            out_sorted = sorted(group, key=lambda r: to_min(r["time"]))
            for i, g in enumerate(_chunk(out_sorted, lambda r: to_min(r["time"]),
                                         CONFIG["outbound_window_min"], cap), 1):
                trips.append(_outbound(date, hosp, route, g, i))

            by_round = {}
            for r in group:
                if r["return_round"]:
                    by_round.setdefault(r["return_round"], []).append(r)
            for rd in sorted(by_round, key=to_min):
                riders = sorted(by_round[rd], key=lambda r: (get_travel_time(hosp["id"], r["pickup_stop"]),
                                                           r["pickup_stop"], r["reservation_id"]))
                for i in range(0, len(riders), cap):        # 15명 넘으면 같은 회차에 차를 하나 더
                    trips.append(_return(date, hosp, route, riders[i:i + cap], rd, i // cap + 1))

    warnings = _assign_vehicles(trips)
    trips.sort(key=lambda t: (t["date"], t["direction"] != "가는편", t["depart_time"], t["route"]))

    waits = [rd["wait_min"] for t in trips if t["direction"] == "오는편"
             for s in t["stops"] for rd in s["riders"]]
    summary = {
        "reservations_in": len(reservations),
        "planned": len(ok),
        "excluded": len(excluded),
        "fallback": len(fallback),
        "outbound_trips": sum(t["direction"] == "가는편" for t in trips),
        "return_trips": sum(t["direction"] == "오는편" for t in trips),
        "vehicles_used": len({t["vehicle"] for t in trips if t["vehicle"]}),
        "vehicle_shortage": sum(t["vehicle"] is None for t in trips),
        "return_wait_avg_min": round(sum(waits) / len(waits), 1) if waits else 0,
        "return_wait_max_min": max(waits) if waits else 0,
    }
    return {
        "dates": sorted({r["date"] for r in ok}),
        "trips": trips,
        "excluded": excluded,
        "fallback": fallback,
        "warnings": warnings,
        "summary": summary,
        "reservations": rows,
    }


def _rider_index(plan):
    """(예약번호, 방향) -> 그 사람이 타는 차·시각·회차."""
    idx = {}
    for t in plan["trips"]:
        for s in t["stops"]:
            for rd in s["riders"]:
                idx[(rd["reservation_id"], t["direction"])] = {
                    "vehicle": t["vehicle"], "stop_time": s["time"], "round": t.get("round")}
    for f in plan.get("fallback", []):
        idx[(f["reservation_id"], "오는편")] = {"vehicle": None, "stop_time": None, "round": "대체 수단"}
    return idx


def diff_plans(old_plan: dict, new_plan: dict) -> list[dict]:
    """두 계획을 비교해 탑승 차량·시각·회차가 바뀐 승객 목록을 돌려준다."""
    a, b = _rider_index(old_plan), _rider_index(new_plan)
    changes = []
    for key in sorted(set(a) | set(b)):
        if a.get(key) != b.get(key):
            changes.append({"reservation_id": key[0], "direction": key[1],
                            "before": a.get(key), "after": b.get(key)})
    return changes


def confirm_return(plan: dict, reservation_id: str, done_time: str) -> dict:
    """영수증이 들어왔을 때 귀가 회차를 확정하거나 조정한다.

    done_time: 영수증에 찍힌(또는 사진이 올라온) 진료 종료 시각 "HH:MM"
    반환: {"plan": 새 계획, "status": "확정"|"변경"|"대체 수단 필요", "changes": [바뀐 승객]}
    """
    rows = deepcopy(plan["reservations"])
    target = next((r for r in rows if r.get("reservation_id") == reservation_id), None)
    if target is None or _check(target):
        raise ValueError(f"배차된 예약이 아님: {reservation_id}")

    before = target.get("return_round")
    target["done_time"] = done_time
    new_plan = make_plan(rows)
    after = next(r for r in new_plan["reservations"] if r["reservation_id"] == reservation_id)["return_round"]

    if after is None:
        status = "대체 수단 필요"
    elif after == before:
        status = "확정"
    else:
        status = "변경"
    return {"plan": new_plan, "status": status, "before_round": before, "after_round": after,
            "changes": diff_plans(plan, new_plan)}
