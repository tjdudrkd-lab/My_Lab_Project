"""실시간 위치 → 도착 예상 시간 (보호자 지도·기사 화면용).

기사 휴대폰이 보낸 차 위치(위도·경도)와 운행 계획(plan)으로
'다음 정류장 몇 분 뒤', '집 도착 몇 시쯤'을 계산한다. API는 부르지 않는다.

입구 함수
  trip_live(plan, trip_id, lat, lng, now, passed=None)
      → 운행 전체: 다음 정류장, 정류장별 도착 예상, 늦어진 분
  rider_live(plan, reservation_id, lat, lng, now, passed=None, direction=None)
      → 어르신 한 명: 상태(차가 오는 중·병원 가는 중·집 가는 중·도착), 도착 예상, 안내 문장
  trip_path(trip)
      → 지도에 그릴 도로 선 [[위도, 경도], ...] (data/route_paths.json, 없으면 직선)

계산 방법
  1. 차가 지금 어느 구간(정류장 A → B)에 있는지 찾는다.
     passed(이미 지난 정류장 id 목록, 예: 탑승 기록)를 주면 그걸 믿고,
     없으면 위치가 어느 구간 위에 가장 가까운지로 판단한다.
  2. 그 구간의 남은 비율 × 실제 도로 시간(travel_time.csv) + 뒤 구간 시간 + 승하차 시간을 더한다.
  3. 가는 편 정류장은 어르신이 약속 시각에 나오시니까 그 전에는 출발하지 않는다고 본다.
"""
import json
import math

from planner import to_min, to_hhmm
from travel import CONFIG, DATA_DIR, HOSPITAL_BY_NAME, STOPS, get_travel_time
from views import josa, short_time, vehicle_label

NEAR_KM = 0.3          # 이 거리 안이면 '그 정류장에 있음'
OFF_ROUTE_KM = 2.0     # 어느 구간에서도 이만큼 벗어나 있으면 '아직 출발 전(첫 정류장으로 가는 중)'

_PATHS = None


# ---------------------------------------------------------------- 기본 도구

def _km(a, b):
    """두 좌표 (위도, 경도) 사이 직선거리 km."""
    lat1, lng1, lat2, lng2 = map(math.radians, [a[0], a[1], b[0], b[1]])
    h = (math.sin((lat2 - lat1) / 2) ** 2
         + math.cos(lat1) * math.cos(lat2) * math.sin((lng2 - lng1) / 2) ** 2)
    return 2 * 6371 * math.asin(math.sqrt(h))


def _drive_min(km):
    """표에 없는 곳(지금 위치 → 정류장)은 직선거리로 어림."""
    return km * CONFIG["fallback_road_factor"] / CONFIG["fallback_speed_kmh"] * 60


def _sequence(trip):
    """운행 순서대로 지나는 곳. 가는 편: 정류장들 → 병원, 오는 편: 병원 → 정류장들."""
    hosp = HOSPITAL_BY_NAME[trip["hospital"]]
    h = {"id": hosp["id"], "name": hosp["name"], "lat": hosp["lat"], "lng": hosp["lng"],
         "kind": "병원"}
    stops = [{"id": s["stop"], "name": s["stop_name"], "lat": STOPS[s["stop"]]["lat"],
              "lng": STOPS[s["stop"]]["lng"], "kind": "정류장", "planned": s["time"],
              "riders": [r["reservation_id"] for r in s["riders"]]} for s in trip["stops"]]
    if trip["direction"] == "가는편":
        h["planned"] = trip["arrive_time"]
        return stops + [h]
    h["planned"] = trip["depart_time"]
    return [h] + stops


def _find_trip(plan, trip_id):
    for t in plan["trips"]:
        if t["trip_id"] == trip_id:
            return t
    raise KeyError(f"없는 운행: {trip_id}")


# ---------------------------------------------------------------- 위치 판단

def _locate(seq, pos, now_min, passed):
    """차가 어디쯤인지. (다음에 도착할 곳 번호, 그곳까지 남은 분) 돌려줌.
    다음 번호가 len(seq)면 운행 끝."""
    pts = [(p["lat"], p["lng"]) for p in seq]

    if passed:                                     # 탑승 기록 등으로 지난 곳을 알면 그대로
        done = {x for x in passed}
        nxt = next((i for i, p in enumerate(seq) if p["id"] not in done), len(seq))
        if nxt == len(seq):
            return nxt, 0.0
        if _km(pos, pts[nxt]) <= NEAR_KM:
            return nxt, 0.0
        if nxt == 0:
            return 0, _drive_min(_km(pos, pts[0]))
        return nxt, _segment_left(seq, nxt, pos)

    for i, p in enumerate(pts):                    # 정류장(또는 병원) 바로 앞이면 거기
        if _km(pos, p) <= NEAR_KM:
            # 끝점에 있는데 계획상 이미 지났을 시각이면 운행 끝
            return i, 0.0

    best, best_cost = None, None                   # 어느 구간 위에 있나: 돌아가는 거리가 가장 적은 구간
    for k in range(1, len(pts)):
        cost = _km(pts[k - 1], pos) + _km(pos, pts[k]) - _km(pts[k - 1], pts[k])
        if best_cost is None or cost < best_cost:
            best, best_cost = k, cost
    if best is None or (best_cost > OFF_ROUTE_KM and now_min <= to_min(seq[0]["planned"])):
        return 0, _drive_min(_km(pos, pts[0]))     # 아직 첫 곳으로 가는 중
    return best, _segment_left(seq, best, pos)


def _segment_left(seq, k, pos):
    """구간 k-1 → k 위에 있을 때 k까지 남은 분 (실제 도로 시간 × 남은 비율)."""
    a, b = seq[k - 1], seq[k]
    da, db = _km((a["lat"], a["lng"]), pos), _km(pos, (b["lat"], b["lng"]))
    frac_left = db / (da + db) if da + db > 0 else 0
    return get_travel_time(a["id"], b["id"]) * frac_left


# ---------------------------------------------------------------- 입구 함수

def trip_live(plan, trip_id, lat, lng, now, passed=None):
    """운행 하나의 실시간 도착 예상.

    now: "HH:MM" (위치를 받은 시각)
    passed: 이미 지난 곳 id 목록 (예: ["S3"] 또는 병원 "WJSV"). 탑승 기록이 있으면 넣는 게 정확
    """
    trip = _find_trip(plan, trip_id)
    seq = _sequence(trip)
    now_min = to_min(now)
    nxt, left = _locate(seq, (lat, lng), now_min, passed)

    board = CONFIG["boarding_min"]
    out, t = [], None
    for i, p in enumerate(seq):
        row = {"id": p["id"], "name": p["name"], "kind": p["kind"], "lat": p["lat"], "lng": p["lng"],
               "planned": p["planned"], "passed": i < nxt, "eta": None}
        if p["kind"] == "정류장":
            row["riders"] = p["riders"]
        if i >= nxt:
            if i == nxt:
                arrive = now_min + left
            else:
                arrive = t + get_travel_time(seq[i - 1]["id"], p["id"])
            row["eta"] = to_hhmm(round(arrive))
            # 이곳을 떠나는 시각: 가는 편 정류장·오는 편 병원은 약속 시각 전에는 안 떠남
            wait_until = to_min(p["planned"]) if (
                (trip["direction"] == "가는편" and p["kind"] == "정류장")
                or (trip["direction"] == "오는편" and p["kind"] == "병원")) else arrive
            # 정류장에서 다음 정류장으로 갈 때만 승하차 시간 (planner와 같은 규칙)
            to_stop = i + 1 < len(seq) and seq[i + 1]["kind"] == "정류장"
            t = max(arrive, wait_until) + (board if p["kind"] == "정류장" and to_stop else 0)
        out.append(row)

    last = out[-1]
    delay = (to_min(last["eta"]) - to_min(last["planned"])) if last["eta"] else 0
    return {
        "trip_id": trip_id,
        "direction": trip["direction"],
        "vehicle": trip["vehicle"],
        "vehicle_label": vehicle_label(trip["vehicle"]),
        "position": {"lat": lat, "lng": lng, "time": now},
        "finished": nxt >= len(seq),
        "next": None if nxt >= len(seq) else {"id": out[nxt]["id"], "name": out[nxt]["name"],
                                               "eta": out[nxt]["eta"], "min_left": round(left)},
        "points": out,
        "delay_min": max(0, delay),
        "path": trip_path(trip),
    }


def _pick_trip(plan, reservation_id, now_min, direction):
    """그 어르신이 지금 타고 있거나 탈 운행."""
    mine = {}
    for t in plan["trips"]:
        for s in t["stops"]:
            for r in s["riders"]:
                if r["reservation_id"] == reservation_id:
                    mine[t["direction"]] = (t, s, r)
    if direction:
        return mine.get(direction, (None, None, None))
    ret = mine.get("오는편")
    out = mine.get("가는편")
    # 귀가는 '진료 끝' 호출로 확정된 뒤, 가는 편이 병원에 도착한 다음부터
    if ret and ret[2].get("confirmed") and (not out or now_min > to_min(out[0]["arrive_time"])):
        return ret
    return out or (None, None, None)


def rider_live(plan, reservation_id, lat, lng, now, passed=None, direction=None):
    """어르신 한 명 기준 실시간 상태 (보호자 지도 화면용).

    돌려주는 값: status, message, eta(병원 도착 또는 집 도착), pickup_eta(가는 편 탑승 전),
                 min_left, vehicle_label, trip(= trip_live 결과)
    """
    now_min = to_min(now)
    trip, stop, _ = _pick_trip(plan, reservation_id, now_min, direction)
    if not trip:
        return {"reservation_id": reservation_id, "status": "운행 없음",
                "message": "지금 확인할 수 있는 운행이 없어요."}
    live = trip_live(plan, trip["trip_id"], lat, lng, now, passed)
    pts = live["points"]
    my = next(i for i, p in enumerate(pts) if p["id"] == stop["stop"])
    nxt = len(pts) if live["finished"] else next(i for i, p in enumerate(pts) if not p["passed"])
    car = josa(live["vehicle_label"], "이가")          # "1호차가", "예비 차량이"

    def after(hhmm):
        m = max(0, to_min(hhmm) - now_min)
        return f"약 {m}분 뒤" if m > 0 else "곧"

    res = {"reservation_id": reservation_id, "direction": trip["direction"],
           "vehicle_label": live["vehicle_label"], "stop_name": stop["stop_name"], "trip": live}
    if trip["direction"] == "가는편":
        hosp = pts[-1]
        if nxt <= my:
            at_stop = nxt == my and live["next"]["min_left"] == 0
            res.update(status="차가 오는 중", pickup_eta=pts[my]["eta"], eta=hosp["eta"],
                       message=(f"{car} {stop['stop_name']}에 도착했어요." if at_stop else
                                f"{car} {stop['stop_name']}에 {short_time(pts[my]['eta'])}쯤 먼저 와서 기다려요. "
                                f"탑승은 {short_time(pts[my]['planned'])}예요."
                                if to_min(pts[my]["eta"]) < to_min(pts[my]["planned"]) else
                                f"{car} {stop['stop_name']}에 {after(pts[my]['eta'])} 도착해요 "
                                f"({short_time(pts[my]['eta'])}쯤)."))
        elif not live["finished"] and live["next"]["min_left"] > 0:
            res.update(status="병원 가는 중", eta=hosp["eta"],
                       message=f"병원에 {after(hosp['eta'])} 도착해요 ({short_time(hosp['eta'])}쯤).")
        else:
            res.update(status="병원 도착", eta=hosp["eta"] or hosp["planned"],
                       message="병원에 도착했어요.")
    else:
        home = pts[my]
        if nxt == 0:                                   # 아직 병원을 안 떠남
            res.update(status="출발 전", eta=home["eta"],
                       message=f"{car} 병원에서 {short_time(pts[0]['planned'])}에 출발해요. "
                               f"집에는 {short_time(home['eta'])}쯤 도착해요.")
        elif nxt <= my and not (nxt == my and live["next"]["min_left"] == 0):
            res.update(status="집 가는 중", eta=home["eta"],
                       message=f"집에 {after(home['eta'])} 도착해요 ({short_time(home['eta'])}쯤).")
        else:
            res.update(status="도착", eta=home["eta"] or home["planned"],
                       message=f"{stop['stop_name']}에 도착했어요.")
    res["min_left"] = max(0, to_min(res["eta"]) - now_min) if res.get("eta") else 0
    return res


# ---------------------------------------------------------------- 지도 선

def _load_paths():
    global _PATHS
    if _PATHS is None:
        f = DATA_DIR / "route_paths.json"
        _PATHS = json.loads(f.read_text(encoding="utf-8")) if f.exists() else {}
    return _PATHS


def trip_path(trip):
    """운행이 지나갈 도로 선 [[위도, 경도], ...].
    make_travel_table.py 로 받은 data/route_paths.json 이 있으면 실제 도로, 없으면 곧은 선."""
    paths = _load_paths()
    seq = _sequence(trip)
    line = []
    for a, b in zip(seq, seq[1:]):
        pa, pb = [a["lat"], a["lng"]], [b["lat"], b["lng"]]
        seg = paths.get(f"{a['id']}>{b['id']}") or []
        # 도로 좌표는 정류장에서 조금 떨어진 도로 위에서 시작하므로 정류장 점을 앞뒤로 이어 줌
        seg = ([pa] if not seg or seg[0] != pa else []) + seg + ([pb] if not seg or seg[-1] != pb else [])
        line.extend(seg if not line else seg[1:])
    if len(seq) == 1:
        line = [[seq[0]["lat"], seq[0]["lng"]]]
    return line
