"""배차 모듈. 입구 함수는 make_plan() 하나.

규칙
1. status가 '확정'인 예약만 배차 (그 외는 excluded에 사유와 함께)
2. 같은 날짜, 같은 병원끼리 묶음
3. 가는 편: 예약시각이 outbound_window_min 안에 드는 사람끼리, 최대 vehicle_capacity명
   - 승차 순서: 병원에서 먼 거점부터
   - 병원 도착 = 가장 이른 예약시각 - arrival_margin_min
   - 각 거점 출발시각은 도착시각에서 거꾸로 계산
4. 오는 편: 예상 종료시각(예약시각 + stay_hours)이 return_window_min 안에 드는 사람끼리
   - 출발 = 그 회차에서 가장 늦게 끝나는 사람 + return_buffer_min
   - 하차 순서: 병원에서 가까운 거점부터
"""
from datetime import date as _date

from travel import CONFIG, HOSPITAL_BY_NAME, STOPS, get_travel_time


# ---------- 시간 도우미 ----------
def to_min(hhmm):
    h, m = hhmm.split(":")
    return int(h) * 60 + int(m)


def to_hhmm(minutes):
    minutes = round(minutes)
    return f"{minutes // 60:02d}:{minutes % 60:02d}"


def end_min(r):
    return to_min(r["time"]) + round(r["stay_hours"] * 60)


# ---------- 검증 ----------
def _check(r):
    """배차 가능하면 None, 아니면 제외 사유."""
    if r.get("status", "확정") != "확정":
        return r.get("status")
    if r["hospital"] not in HOSPITAL_BY_NAME:
        return "등록되지 않은 병원"
    if r.get("pickup_stop") not in STOPS:
        return "등록되지 않은 거점"
    return None


def _outpatient_warning(r):
    hosp = HOSPITAL_BY_NAME[r["hospital"]]
    weekday = _date.fromisoformat(r["date"]).weekday()  # 0=월 ... 6=일
    hours = hosp["outpatient"]["weekday"] if weekday < 5 else (
        hosp["outpatient"].get("saturday") if weekday == 5 else None)
    if not hours:
        return f"{r['reservation_id']}: {r['date']}은 {r['hospital']} 외래 휴진일"
    if not (to_min(hours[0]) <= to_min(r["time"]) <= to_min(hours[1])):
        return f"{r['reservation_id']}: 예약시각 {r['time']}이 외래시간 밖"
    return None


# ---------- 묶기 ----------
def _chunk(sorted_rows, key, window, cap):
    """정렬된 목록을 '첫 사람 기준 window분 이내 & 최대 cap명' 단위로 자른다."""
    groups, cur = [], []
    for r in sorted_rows:
        if cur and (key(r) - key(cur[0]) > window or len(cur) >= cap):
            groups.append(cur)
            cur = []
        cur.append(r)
    if cur:
        groups.append(cur)
    return groups


def _rider(r):
    note = []
    if r["need_companion"]:
        note.append("동행 필요")
    return {
        "reservation_id": r["reservation_id"],
        "user_id": r["user_id"],
        "appointment": r["time"],
        "need_companion": r["need_companion"],
        "note": ", ".join(note),
    }


def _stops_with_riders(group, order_ids):
    by_stop = {}
    for r in group:
        by_stop.setdefault(r["pickup_stop"], []).append(r)
    return [(sid, by_stop[sid]) for sid in order_ids]


# ---------- 가는 편 / 오는 편 ----------
def _outbound(date, hosp, group, seq):
    hid = hosp["id"]
    stop_ids = sorted({r["pickup_stop"] for r in group},
                      key=lambda s: get_travel_time(s, hid), reverse=True)  # 먼 곳부터
    arrive = min(to_min(r["time"]) for r in group) - CONFIG["arrival_margin_min"]

    # 마지막 거점부터 거꾸로 시각 계산
    times = [0] * len(stop_ids)
    times[-1] = arrive - get_travel_time(stop_ids[-1], hid)
    for i in range(len(stop_ids) - 2, -1, -1):
        times[i] = times[i + 1] - get_travel_time(stop_ids[i], stop_ids[i + 1]) - CONFIG["boarding_min"]

    stops = [{
        "stop": sid,
        "stop_name": STOPS[sid]["name"],
        "time": to_hhmm(t),
        "riders": [_rider(r) for r in rows],
    } for (sid, rows), t in zip(_stops_with_riders(group, stop_ids), times)]

    return {
        "trip_id": f"{date}_{hid}_out_{seq}",
        "date": date,
        "direction": "가는편",
        "hospital": hosp["name"],
        "depart_time": stops[0]["time"],
        "arrive_time": to_hhmm(arrive),
        "passenger_count": len(group),
        "stops": stops,
    }


def _return(date, hosp, group, seq):
    hid = hosp["id"]
    depart = max(end_min(r) for r in group) + CONFIG["return_buffer_min"]
    stop_ids = sorted({r["pickup_stop"] for r in group},
                      key=lambda s: get_travel_time(hid, s))  # 가까운 곳부터 내려줌

    t, prev, times = depart, hid, []
    for sid in stop_ids:
        t += get_travel_time(prev, sid) + (CONFIG["boarding_min"] if prev != hid else 0)
        times.append(t)
        prev = sid

    stops = []
    for (sid, rows), t in zip(_stops_with_riders(group, stop_ids), times):
        riders = []
        for r in rows:
            info = _rider(r)
            info["expected_end"] = to_hhmm(end_min(r))
            info["wait_min"] = depart - end_min(r)
            riders.append(info)
        stops.append({"stop": sid, "stop_name": STOPS[sid]["name"], "time": to_hhmm(t), "riders": riders})

    return {
        "trip_id": f"{date}_{hid}_ret_{seq}",
        "date": date,
        "direction": "오는편",
        "hospital": hosp["name"],
        "depart_time": to_hhmm(depart),
        "arrive_time": stops[-1]["time"],
        "passenger_count": len(group),
        "stops": stops,
    }


# ---------- 입구 함수 ----------
def make_plan(reservations: list[dict]) -> dict:
    """예약 목록 -> 운행 계획.

    반환 형식
    {
      "dates": [...],
      "trips": [가는편/오는편 운행 목록],
      "excluded": [{"reservation_id", "reason"}],
      "warnings": [문자열],
      "summary": {...}
    }
    """
    ok, excluded, warnings = [], [], []
    for r in reservations:
        reason = _check(r)
        if reason:
            excluded.append({"reservation_id": r.get("reservation_id"), "reason": reason})
            continue
        w = _outpatient_warning(r)
        if w:
            warnings.append(w)
        ok.append(r)

    groups = {}
    for r in ok:
        groups.setdefault((r["date"], r["hospital"]), []).append(r)

    cap = CONFIG["vehicle_capacity"]
    trips = []
    for (date, hosp_name), rows in sorted(groups.items()):
        hosp = HOSPITAL_BY_NAME[hosp_name]

        out_sorted = sorted(rows, key=lambda r: to_min(r["time"]))
        for i, g in enumerate(_chunk(out_sorted, lambda r: to_min(r["time"]),
                                     CONFIG["outbound_window_min"], cap), 1):
            trips.append(_outbound(date, hosp, g, i))

        ret_sorted = sorted(rows, key=end_min)
        for i, g in enumerate(_chunk(ret_sorted, end_min, CONFIG["return_window_min"], cap), 1):
            trips.append(_return(date, hosp, g, i))

    waits = [rd["wait_min"] for t in trips if t["direction"] == "오는편"
             for s in t["stops"] for rd in s["riders"]]
    summary = {
        "reservations_in": len(reservations),
        "planned": len(ok),
        "excluded": len(excluded),
        "outbound_trips": sum(t["direction"] == "가는편" for t in trips),
        "return_trips": sum(t["direction"] == "오는편" for t in trips),
        "return_wait_avg_min": round(sum(waits) / len(waits), 1) if waits else 0,
        "return_wait_max_min": max(waits) if waits else 0,
    }
    return {
        "dates": sorted({r["date"] for r in ok}),
        "trips": trips,
        "excluded": excluded,
        "warnings": warnings,
        "summary": summary,
    }
