"""배차 모듈.

입구 함수
- make_plan(reservations) -> plan          : 예약 목록 -> 운행 계획
- confirm_return(plan, reservation_id, done_time) -> {"plan", "status", "changes", ...}
                                           : "진료 끝" 호출(영수증 사진)이 들어오면 귀가편 배정
- replan(plan, event) -> {"plan", "changes", "affected", "message"}
                                           : 추가 검사·진료 지연·결행이 생기면 다시 짜기
- diff_plans(old_plan, new_plan) -> list   : 두 계획을 비교해 바뀐 승객 목록 (안내문 다시 보낼 사람)

가는 편과 오는 편은 성격이 다른 문제다.
- 가는 편 = 정적 문제: 예약 시각이 서류에 있으므로 전날 한 번에 계획한다.
- 오는 편 = 동적 문제: 진료가 언제 끝날지 모르므로 "진료 끝" 호출이 들어올 때마다 결정한다.

규칙
1. status가 '확정'인 예약만 배차 (그 외는 excluded에 사유와 함께)
2. 노선(서부·남부·북부)별로 따로 운행. 같은 노선 마을끼리만 한 차에 탐
3. 가는 편 (정적): 예약시각이 outbound_window_min 안에 드는 사람끼리, 최대 vehicle_capacity명
   - 승차 순서: 병원에서 먼 거점부터 / 병원 도착 = 가장 이른 예약시각 - arrival_margin_min
     (서류에 "예약 40분 전까지 도착"처럼 더 일찍 오라고 적혀 있으면 그 사람은 그만큼 일찍: arrive_before_min)
4. 오는 편 (동적) - return_mode로 선택
   call  (호출형 합승, 기본)
     - 어르신이 진료가 끝나면 "진료 끝" 호출(영수증 사진)을 보낸다
     - 탑승 가능 = 호출 + after_done_min (수납·약국)
     - 같은 노선에서 첫 사람이 탑승 가능해진 뒤 max_wait_min이 지나면 출발.
       그 사이 탑승 가능해진 같은 노선 사람은 함께 탄다(합승). 정원이 차면 바로 출발
     - 출발할 때 정규 차량이 모두 운행 중이면 예비 차량, 예비도 없으면 차가 돌아올 때까지 출발 지연
       (기다리는 동안 탑승 가능해진 사람도 함께 탐)
     - 호출 전에는 예상 종료 시각(예약시각 + stay_hours)으로 미리 계산해 둔다 (안내하지 않는 내부 예상값)
     - 호출해서 안내받은 출발 시각(promised)은 약속이므로, 다른 사람 사정으로 바꾸지 않고 차량을 먼저 확보한다
   fixed (고정 회차, 비교용)
     - return_rounds 중 탑승 가능 시각 이후 첫 회차
   진료 종료 = 호출이 들어왔으면 그 시각(done_time), 아니면 예상 + 추가 검사·지연(extra_min)
   운행 종료(return_rounds 마지막) 이후에 탑승 가능하면 fallback(대체 귀가 수단 필요)
5. 차량: 정규 vehicles대 + 예비 spare_vehicles대. 정규를 먼저 쓰고 모자랄 때만 예비
   route_vehicles를 정하면 노선 전용 차량 (예: {"R1": 2, "R2": 1, "R3": 1} -> V1·V2는 서부만, V3는 남부만 ...).
   이때 vehicles는 무시하고, 예비 차량(spare_vehicles)은 어느 노선이나 탈 수 있다
7. 오는 편 묶는 방식 (return_grouping, 호출형 합승에서)
   route  (기본) : 같은 노선 어르신끼리만 합승
   detour        : 노선이 달라도 함께 태우되, 어르신마다 차 안 시간이 혼자 곧장 갈 때보다
                   max_detour_min분 넘게 늘어나면 안 된다 (우회 시간 제한 합승).
                   내려 주는 순서는 이 조건을 지키면서 가장 덜 돌아가는 순서
6. 순환 운행 (circular = true)
   귀가 차가 마지막 마을에 내려 준 뒤 병원으로 빈 차로 돌아가지 않고, 같은 노선의 가는 편 첫 정류장으로
   바로 가서 오후 진료자를 태운다. 그 가는 편을 맡은 차가 귀가 운행을 먼저 하는 방식.
   - 조건: 같은 노선, 마지막 하차 후 이동해 첫 승차 시각 전에 도착, 마을에서 기다리는 시간 <= chain_max_idle_min
   - 가능하면 순환을 먼저 쓰고(빈 차 이동이 줄어듦), 안 되면 정규 -> 예비 순서
   - 가는 편 승객의 탑승 시각·차량은 바뀌지 않는다
"""
import re
from copy import deepcopy

from travel import CONFIG, HOSPITAL_BY_NAME, ROUTES, STOPS, get_travel_time


# ---------- 시간 도우미 ----------
def to_min(hhmm):
    h, m = hhmm.split(":")
    return int(h) * 60 + int(m)


# 서류 안내(prep) 속 "예약 시간 40분 전까지 도착", "1시간 전까지 오세요" 같은 문장
_EARLY = re.compile(r"(?:(\d+)\s*시간\s*)?(?:(\d+)\s*분\s*)?전(?:까지|에)?\s*(?:도착|오|내원|접수|방문)")
EARLY_MAX_MIN = 120  # 잘못 읽은 숫자로 새벽 출발이 되지 않게


def arrive_before_min(r):
    """이 어르신이 예약 시각보다 몇 분 먼저 병원에 있어야 하나.

    기본 arrival_margin_min(30분). 예약 정보에 arrive_before_min 이 있거나, 안내(prep)에
    "N분 전까지 도착" 같은 말이 있으면 그 값과 기본값 중 큰 쪽 (최대 EARLY_MAX_MIN).
    """
    base = CONFIG["arrival_margin_min"]
    want = r.get("arrive_before_min") or 0
    for line in r.get("prep") or []:
        for m in _EARLY.finditer(str(line)):
            if m.group(1) or m.group(2):
                want = max(want, int(m.group(1) or 0) * 60 + int(m.group(2) or 0))
    return max(base, min(int(want), EARLY_MAX_MIN))


def to_hhmm(minutes):
    minutes = round(minutes)
    return f"{minutes // 60:02d}:{minutes % 60:02d}"


def expected_done(r):
    """예상 진료 종료 시각(분)."""
    return to_min(r["time"]) + round(r["stay_hours"] * 60)


def done_min(r):
    """진료 종료 시각(분). 호출(영수증)이 들어왔으면 실제 시각, 아니면 예상. 추가 검사·지연 시간을 더한다."""
    base = to_min(r["done_time"]) if r.get("done_time") else expected_done(r)
    return base + r.get("extra_min", 0)


def ready_min(r):
    """탑승 가능 시각(분) = 진료 종료 + 수납·약국. 결행 등으로 not_before가 있으면 그 이후."""
    t = done_min(r) + CONFIG["after_done_min"]
    if r.get("not_before"):
        t = max(t, to_min(r["not_before"]))
    return t


def pick_round(ready, skip=()):
    """고정 회차 방식: 탑승 가능 시각 이후 첫 귀가 회차(결행된 회차 skip은 건너뜀). 없으면 None."""
    for t in CONFIG["return_rounds"]:
        if to_min(t) >= ready and t not in skip:
            return t
    return None


def _skipped_rounds(r, cancelled):
    """이 예약자의 날짜·노선에서 결행된 귀가 회차."""
    route = STOPS[r["pickup_stop"]]["route"]
    return {c["round"] for c in cancelled
            if c["date"] == r["date"] and c.get("route") in (None, route)}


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
    info = {
        "reservation_id": r["reservation_id"],
        "user_id": r["user_id"],
        "appointment": r["time"],
        "need_companion": r["need_companion"],
        "note": "동행 필요" if r["need_companion"] else "",
    }
    if r.get("name"):  # 예약에 이름이 있으면 기사 화면용으로 그대로 전달
        info["name"] = r["name"]
    return info


def _by_stop(group, order_ids):
    rows = {}
    for r in group:
        rows.setdefault(r["pickup_stop"], []).append(r)
    return [(sid, rows[sid]) for sid in order_ids]


def _route(r):
    return STOPS[r["pickup_stop"]]["route"]


_ORDER_CACHE = {}


def _drop_order(hid, stops):
    """우회 제한 합승: 모든 마을이 '혼자 곧장 갈 때 + max_detour_min분' 안에 도착하는 하차 순서 중
    차 안 시간 합이 가장 짧은 순서. 그런 순서가 없으면 None."""
    from itertools import permutations
    limit = CONFIG.get("max_detour_min", 15)
    key = (hid, frozenset(stops), limit)
    if key not in _ORDER_CACHE:
        best = None
        for perm in permutations(sorted(stops)):
            t, prev, total, ok = 0, hid, 0, True
            for sid in perm:
                t += get_travel_time(prev, sid) + (CONFIG["boarding_min"] if prev != hid else 0)
                if t > get_travel_time(hid, sid) + limit:
                    ok = False
                    break
                total += t
                prev = sid
            if ok and (best is None or (total, perm) < best):
                best = (total, perm)
        _ORDER_CACHE[key] = list(best[1]) if best else None
    return _ORDER_CACHE[key]


# ---------- 가는 편 / 오는 편 운행 만들기 ----------
def _outbound(date, hosp, route, group, seq):
    hid = hosp["id"]
    stop_ids = sorted({r["pickup_stop"] for r in group},
                      key=lambda s: (-get_travel_time(s, hid), s))  # 먼 곳부터 (같으면 거점 번호 순)
    arrive = min(to_min(r["time"]) - arrive_before_min(r) for r in group)

    times = [0] * len(stop_ids)
    times[-1] = arrive - get_travel_time(stop_ids[-1], hid)
    for i in range(len(stop_ids) - 2, -1, -1):
        times[i] = times[i + 1] - get_travel_time(stop_ids[i], stop_ids[i + 1]) - CONFIG["boarding_min"]

    # 당일 취소·안 나오심(absent)인 사람도 시각 계산에는 그대로 넣는다 → 다른 어르신에게
    # 이미 안내한 탑승 시각·차량이 바뀌지 않음. 명단에서만 빼고, 아무도 안 남은 정류장은 들르지 않음.
    stops = [{"stop": sid, "stop_name": STOPS[sid]["name"], "time": to_hhmm(t),
              "riders": [_rider(r) for r in rows if not r.get("absent")]}
             for (sid, rows), t in zip(_by_stop(group, stop_ids), times)]
    stops = [st for st in stops if st["riders"]]
    if not stops:
        return None                       # 전원 취소 → 운행 없음 (차는 비워 둠)
    return {
        "trip_id": f"{date}_{hid}_{route}_out_{seq}",
        "date": date,
        "direction": "가는편",
        "hospital": hosp["name"],
        "route": route,
        "route_name": ROUTES[route],
        "depart_time": stops[0]["time"],
        "arrive_time": to_hhmm(arrive),
        "passenger_count": sum(len(st["riders"]) for st in stops),
        "stops": stops,
        # 차량이 병원(차고지)에서 첫 거점까지 빈 차로 가는 시간까지 포함
        "_busy": (times[0] - get_travel_time(hid, stop_ids[0]), arrive),
    }


def _return(date, hosp, route, group, depart, seq, pooled=False, order=None):
    """병원에서 depart(분)에 출발해 가까운 마을부터 내려 주는 귀가 운행.
    order를 주면 그 순서로 내려 준다 (우회 제한 합승). 여러 노선이 섞이면 route는 마지막 마을의 노선."""
    hid = hosp["id"]
    depart_str = to_hhmm(depart)
    if order:
        stop_ids = list(order)
    else:
        stop_ids = sorted({r["pickup_stop"] for r in group},
                          key=lambda s: (get_travel_time(hid, s), s))  # 가까운 곳부터 (같으면 거점 번호 순)
    routes_in = list(dict.fromkeys(STOPS[s]["route"] for s in stop_ids))
    if len(routes_in) > 1 or route not in ROUTES:
        route = STOPS[stop_ids[-1]]["route"]
    route_name = ROUTES[route] if len(routes_in) == 1 else "+".join(ROUTES[r].split()[0] for r in routes_in)

    t, prev, times = depart, hid, []
    for sid in stop_ids:
        t += get_travel_time(prev, sid) + (CONFIG["boarding_min"] if prev != hid else 0)
        times.append(t)
        prev = sid

    stops = []
    for (sid, rows), t in zip(_by_stop(group, stop_ids), times):
        riders = []
        for r in sorted(rows, key=lambda r: r["reservation_id"]):
            info = _rider(r)
            info["done_time"] = to_hhmm(done_min(r))
            info["ready_time"] = to_hhmm(ready_min(r))
            info["confirmed"] = bool(r.get("done_time"))       # 호출(영수증)로 확정됐는지
            info["wait_min"] = depart - done_min(r)             # 진료 끝 ~ 출발 (수납·약국 포함)
            info["idle_wait_min"] = depart - ready_min(r)       # 약까지 받은 뒤 순수 대기
            riders.append(info)
        stops.append({"stop": sid, "stop_name": STOPS[sid]["name"], "time": to_hhmm(t), "riders": riders})

    return {
        "trip_id": f"{date}_{hid}_{route}_ret_{depart_str.replace(':', '')}_{seq}",
        "date": date,
        "direction": "오는편",
        "hospital": hosp["name"],
        "route": route,
        "route_name": route_name,
        "mixed": len(routes_in) > 1,      # 여러 노선 마을을 함께 태운 운행 (우회 제한 합승)
        "round": depart_str,
        "pooled": pooled,                 # True = 호출형 합승, False = 고정 회차
        "depart_time": depart_str,
        "arrive_time": stops[-1]["time"],
        "passenger_count": len(group),
        "stops": stops,
        # 마지막 거점에서 병원(차고지)으로 돌아오는 시간까지 포함
        "_busy": (depart, times[-1] + get_travel_time(stop_ids[-1], hid)),
    }


# ---------- 차량 ----------
class _Fleet:
    """하루 동안 차량별 운행 시간표. 정규 차량을 먼저, 모자랄 때 예비 차량을 쓴다."""

    def __init__(self):
        per_route = CONFIG.get("route_vehicles")        # 예: {"R1": 2, "R2": 1, "R3": 1} -> 노선 전용 차량
        self.home = {}                                  # 차량 -> 맡은 노선 (None = 아무 노선이나)
        if per_route:
            self.regular, i = [], 0
            for route, count in per_route.items():
                for _ in range(count):
                    i += 1
                    self.regular.append(f"V{i}")
                    self.home[f"V{i}"] = route
        else:
            self.regular = [f"V{i}" for i in range(1, CONFIG["vehicles"] + 1)]
        self.spare = [f"예비{i}" for i in range(1, CONFIG.get("spare_vehicles", 0) + 1)]
        self.busy = {v: [] for v in self.regular + self.spare}

    def _free(self, v, start, end):
        return all(end <= a or start >= b for a, b in self.busy[v])

    def can_serve(self, v, route):
        return self.home.get(v) in (None, route)

    def find(self, start, end, route=None):
        for v in self.regular + self.spare:
            if route is not None and not self.can_serve(v, route):
                continue
            if self._free(v, start, end):
                return v
        return None

    def take(self, v, start, end):
        self.busy[v].append((start, end))

    def next_free_times(self, after):
        """after 이후에 어떤 차가 돌아오는 시각들 (출발을 미룰 후보)."""
        return sorted({b for v in self.busy for _, b in self.busy[v] if b > after})

    # ---- 순환 운행 ----
    outs = ()            # 이 날의 가는 편 운행 (차량 배정이 끝난 것)

    def chain_option(self, trip):
        """귀가 운행 trip을 같은 노선 가는 편 앞에 이어 붙일 수 있으면 (가는편, 차량, 마을 도착 시각, 원래 구간)."""
        if not CONFIG.get("circular"):
            return None
        hid = HOSPITAL_BY_NAME[trip["hospital"]]["id"]
        depart = trip["_busy"][0]
        last = trip["stops"][-1]
        drop_done = to_min(last["time"]) + CONFIG["boarding_min"]          # 마지막 하차 끝
        for o in sorted(self.outs, key=lambda o: o["stops"][0]["time"]):
            if o["route"] != trip["route"] or o.get("chained_from") or not o["vehicle"]:
                continue
            first = o["stops"][0]
            link_arrive = drop_done + get_travel_time(last["stop"], first["stop"])
            idle = to_min(first["time"]) - link_arrive                     # 마을에서 기다리는 시간
            if idle < 0 or idle > CONFIG["chain_max_idle_min"]:
                continue
            v = o["vehicle"]
            old = tuple(to_min(x) for x in o["vehicle_busy"])
            others = [iv for iv in self.busy[v] if iv != old]
            if all(link_arrive <= a or depart >= b for a, b in others):
                saved = (get_travel_time(last["stop"], hid) + get_travel_time(hid, first["stop"])
                         - get_travel_time(last["stop"], first["stop"]))
                return {"out": o, "vehicle": v, "link_arrive": link_arrive, "old": old,
                        "idle": idle, "saved": saved}
        return None

    def chain(self, trip, opt):
        """순환 연결 확정: 귀가 운행 -> (빈 차 이동 없이) -> 가는 편."""
        o, v = opt["out"], opt["vehicle"]
        self.busy[v].remove(opt["old"])
        trip["_busy"] = (trip["_busy"][0], opt["link_arrive"])
        self.take(v, *trip["_busy"])
        self.take(v, opt["link_arrive"], opt["old"][1])
        o["vehicle_busy"] = [to_hhmm(opt["link_arrive"]), to_hhmm(opt["old"][1])]
        o["chained_from"] = trip["trip_id"]
        trip["chained_to"] = o["trip_id"]
        trip["chain_idle_min"] = opt["idle"]          # 마을에서 다음 승객을 기다리는 시간
        trip["chain_saved_min"] = opt["saved"]        # 줄어든 빈 차 이동 시간
        return v


def _assign(fleet, trip, warnings):
    if trip["direction"] == "오는편":
        opt = fleet.chain_option(trip)
        if opt:
            v = fleet.chain(trip, opt)
            trip["vehicle"] = v
            trip["vehicle_busy"] = [to_hhmm(x) for x in trip["_busy"]]
            return
    start, end = trip["_busy"]
    v = fleet.find(start, end, trip["route"])
    if v:
        fleet.take(v, start, end)
    else:
        warnings.append(f"차량 부족: {trip['trip_id']} ({to_hhmm(start)}~{to_hhmm(end)})")
    trip["vehicle"] = v
    trip["vehicle_busy"] = [to_hhmm(start), to_hhmm(end)]


def _vehicles_needed(trips):
    """하루 중 동시에 움직이는 차량 수의 최댓값."""
    need = 0
    for date in {t["date"] for t in trips}:
        points = []
        for t in trips:
            if t["date"] == date:
                a, b = (to_min(x) for x in t["vehicle_busy"])
                points += [(a, 1), (b, -1)]
        cur = 0
        for _, d in sorted(points):   # 같은 시각이면 도착(-1) 먼저
            cur += d
            need = max(need, cur)
    return need


def _no_return(r):
    return {"reservation_id": r["reservation_id"], "direction": "오는편",
            "reason": f"탑승 가능 {to_hhmm(ready_min(r))} - 운행 종료 이후, 대체 귀가 수단 필요"}


# ---------- 오는 편: 호출형 합승 ----------
def _pool_returns(date, hosp, riders, fleet, trips, warnings):
    """호출형 합승. 노선별 대기열에서 시간 순서대로 출발을 정하고 차량을 배정한다.

    1) 이미 안내한 출발(약속)은 그 승객만으로 먼저 차량을 확보한다
    2) 나머지 승객은 시간 순서대로 처리한다. 출발 시각이 되면
       - 같은 노선의 약속된 차가 최대 대기 안에 출발하면 그 차에 합류(합승)
       - 아니면 새 차를 보낸다. 차가 없으면 차가 돌아올 때까지 미루고, 그 사이 준비된 사람도 함께 탄다
    """
    cap, wait = CONFIG["vehicle_capacity"], CONFIG["max_wait_min"]
    detour = CONFIG.get("return_grouping", "route") == "detour"
    hid = hosp["id"]
    qkey = (lambda r: "ALL") if detour else _route         # 우회 제한 합승은 노선 구분 없이 한 줄로 대기
    queues = {}
    for r in sorted(riders, key=lambda r: (ready_min(r), r["reservation_id"])):
        queues.setdefault(qkey(r), []).append(r)
    seq = {}

    def compatible(cands, start=()):
        """우회 제한을 지키며 함께 탈 수 있는 사람만 앞에서부터 골라 담는다."""
        group = list(start)
        for r in cands:
            if len(group) >= cap:
                break
            if r in group:
                continue
            if _drop_order(hid, {g["pickup_stop"] for g in group} | {r["pickup_stop"]}) is not None:
                group.append(r)
        return group

    def order_of(group):
        return _drop_order(hid, {r["pickup_stop"] for r in group}) if detour else None

    def build(route, group, depart):
        seq[route] = seq.get(route, 0) + 1
        return _return(date, hosp, route, group, depart, seq[route], pooled=True, order=order_of(group))

    def book(trip, v, group, planned):
        if isinstance(v, dict):                    # 순환 연결
            v = fleet.chain(trip, v)
        else:
            fleet.take(v, *trip["_busy"])
        trip["vehicle"] = v
        trip["vehicle_busy"] = [to_hhmm(x) for x in trip["_busy"]]
        trip["delay_min"] = to_min(trip["depart_time"]) - planned     # +: 차가 없어 늦어짐, -: 순환 연결로 일찍 출발
        trip["_riders"] = list(group)

    def members(route, depart):
        ready = [r for r in queues[route] if ready_min(r) <= depart]
        return compatible(ready) if detour else ready[:cap]

    def chain_times(route, group, ref):
        """순환 연결이 되는 출발 시각 후보. 같은 노선 가는 편마다
        가장 늦게(마을 대기 0분) / 가장 일찍(마을 대기 최대) 출발할 수 있는 시각 두 개."""
        if not CONFIG.get("circular"):
            return []
        g = group if group is not None else members(route, ref)
        if not g:
            return []
        probe = _return(date, hosp, route, g, ref, 0, pooled=True)
        dur = to_min(probe["stops"][-1]["time"]) + CONFIG["boarding_min"] - ref
        out = []
        for o in fleet.outs:
            if o["route"] == route and not o.get("chained_from"):
                first = o["stops"][0]
                latest = to_min(first["time"]) - dur - get_travel_time(probe["stops"][-1]["stop"], first["stop"])
                out += [latest, latest - CONFIG["chain_max_idle_min"]]
        return out

    def place(route, group, planned):
        """출발 시각과 차량 정하기.
        1) (자연 그룹만) 최대 대기 전이라도 순환 연결되는 차가 있으면 일찍 출발
        2) 계획 시각에 순환 연결 -> 빈 차
        3) 차가 없으면 차가 돌아오거나 순환 연결이 되는 시각까지 미룸 (그 사이 준비된 사람도 함께)"""
        if group is None:
            head = ready_min(queues[route][0])
            # 순환이 되는 범위에서 가장 늦게 출발해야 더 많이 합승 -> 늦은 시각부터 확인
            for depart in sorted({t for t in chain_times(route, None, planned) if head <= t < planned},
                                 reverse=True):
                trip = build(route, members(route, depart), depart)
                opt = fleet.chain_option(trip)
                if opt:
                    return trip, opt, members(route, depart)
                seq[route] -= 1
        later = sorted({t for t in fleet.next_free_times(planned) + chain_times(route, group, planned)
                        if t > planned})
        for depart in [planned] + later:
            g = group if group is not None else members(route, depart)
            trip = build(route, g, depart)
            v = fleet.chain_option(trip) or fleet.find(*trip["_busy"], trip["route"])   # 순환 먼저, 안 되면 빈 차
            if v:
                return trip, v, g
            seq[route] -= 1
        raise RuntimeError("차량을 찾을 수 없음")

    # 1) 약속된 출발: 그 승객만으로 먼저 차량 확보
    promised_trips = {}
    groups = {}
    for r in riders:
        if r.get("promised"):
            groups.setdefault((to_min(r["promised"]), qkey(r)), []).append(r)
    for (p, route), fixed in sorted(groups.items()):
        fixed = sorted(fixed, key=lambda r: r["reservation_id"])
        while fixed:
            part = compatible(fixed) if detour else list(fixed)  # 우회 조건이 안 맞으면 차를 나눔
            # (list 복사: 아래에서 fixed를 지우면서 돌기 때문에 같은 목록이면 사람이 빠짐 → 두 차에 중복 배정되던 버그)
            trip, v, g = place(route, part, p)
            if to_min(trip["depart_time"]) != p:
                warnings.append(f"약속한 출발 {to_hhmm(p)}을 지킬 차량이 없어 {trip['depart_time']}에 출발: {trip['trip_id']}")
            book(trip, v, g, p)
            promised_trips.setdefault(route, []).append(trip)
            for r in list(g):
                queues[route].remove(r)
                fixed.remove(r)

    def planned_depart(q):
        """대기열 첫 사람 기준: 최대 대기가 끝나는 시각, 또는 정원이 차는 시각 중 빠른 쪽."""
        deadline = ready_min(q[0]) + wait
        if len(q) >= cap and ready_min(q[cap - 1]) <= deadline:
            return ready_min(q[cap - 1])
        return deadline

    def try_join(route, q, limit):
        """새 차가 출발할 수 있는 시각(limit)보다 먼저 떠나는 같은 노선의 약속된 차가 있으면 합류시킨다."""
        head = ready_min(q[0])
        for t in sorted(promised_trips.get(route, []), key=lambda t: t["depart_time"]):
            p = to_min(t["depart_time"])
            room = cap - len(t["_riders"])
            if not (head <= p <= limit) or room <= 0 or t.get("chained_to"):   # 순환 연결된 차는 그대로
                continue
            cands = [r for r in q if ready_min(r) <= p]
            extra = compatible(cands, t["_riders"])[len(t["_riders"]):] if detour else cands[:room]
            if not extra:
                continue
            v = t["vehicle"]
            old = (to_min(t["vehicle_busy"][0]), to_min(t["vehicle_busy"][1]))
            fleet.busy[v].remove(old)
            merged = _return(date, hosp, t["route"], t["_riders"] + extra, p,
                             int(t["trip_id"].rsplit("_", 1)[1]), pooled=True, order=order_of(t["_riders"] + extra))
            if fleet._free(v, *merged["_busy"]):
                fleet.take(v, *merged["_busy"])
                merged.update(vehicle=v, vehicle_busy=[to_hhmm(x) for x in merged["_busy"]],
                              delay_min=t["delay_min"], _riders=t["_riders"] + extra)
                promised_trips[route][promised_trips[route].index(t)] = merged
                for r in extra:
                    q.remove(r)
                return True
            fleet.take(v, *old)            # 합류하면 운행이 길어져 다음 운행과 겹침 -> 원래대로
        return False

    # 2) 나머지: 시간 순서대로
    done_trips = []
    while any(queues.values()):
        route = min((rt for rt in queues if queues[rt]), key=lambda rt: (planned_depart(queues[rt]), rt))
        q = queues[route]
        planned = planned_depart(q)
        trip, v, g = place(route, None, planned)          # 새 차를 보내면 언제 출발할 수 있나
        if try_join(route, q, to_min(trip["depart_time"])):
            seq[route] -= 1
            continue
        book(trip, v, g, planned)
        for r in g:
            q.remove(r)
        done_trips.append(trip)

    for t in done_trips + [t for ts in promised_trips.values() for t in ts]:
        for r in t.pop("_riders"):
            r["return_round"] = t["round"]
        if t["delay_min"] > 0:
            warnings.append(f"차량 대기로 출발 {t['delay_min']}분 지연: {t['trip_id']}")
        trips.append(t)



# ---------- 운영자 알림 (차량 부족·지연 등) ----------
_LEVELS = {"긴급": 0, "주의": 1, "참고": 2}


def _ids(t):
    return [r["reservation_id"] for s in t["stops"] for r in s["riders"]]


def _busy_windows(trips, total):
    """차량 total대가 모두 운행 중인 시간대 [(시작, 끝)] (분)."""
    points = []
    for t in trips:
        if t["vehicle"]:
            a, b = map(to_min, t["vehicle_busy"])
            points += [(a, 1), (b, -1)]
    out, cur, start = [], 0, None
    for m, d in sorted(points):              # 같은 시각이면 끝(-1) 먼저
        cur += d
        if cur >= total and start is None:
            start = m
        elif cur < total and start is not None:
            if m > start:
                out.append((start, m))
            start = None
    merged = []                               # 10분 안에 다시 꽉 차면 한 덩어리로
    for a, b in out:
        if merged and a - merged[-1][1] <= 10:
            merged[-1] = (merged[-1][0], b)
        else:
            merged.append((a, b))
    return [(a, b) for a, b in merged if b - a >= 10]   # 10분 미만은 알릴 필요 없음


def _alerts(trips, fallback, rows):
    """운영자가 바로 알아보고 움직일 수 있는 알림 목록.

    [{"level": "긴급"|"주의"|"참고", "type", "date", "time", "message", "action",
      "trip_id"(있으면), "reservation_ids"}]  긴급 → 주의 → 참고, 같은 등급은 시각 순
    """
    by_id = {r.get("reservation_id"): r for r in rows}
    total = CONFIG["vehicles"] + CONFIG.get("spare_vehicles", 0)
    if CONFIG.get("route_vehicles"):
        total = sum(CONFIG["route_vehicles"].values()) + CONFIG.get("spare_vehicles", 0)
    out = []

    def add(level, kind, date, time, message, action, trip=None, ids=()):
        out.append({"level": level, "type": kind, "date": date, "time": time, "message": message,
                    "action": action, "trip_id": trip["trip_id"] if trip else None,
                    "reservation_ids": list(ids)})

    for t in trips:
        n = t["passenger_count"]
        when = t["depart_time"]
        what = f"{t['route_name']} {'병원 가는 차' if t['direction'] == '가는편' else '귀가 차'}"
        if t["vehicle"] is None:
            add("긴급", "차량 부족", t["date"], when,
                f"{when} {what}에 배정할 차가 없어요 (어르신 {n}명, {t['vehicle_busy'][0]}~{t['vehicle_busy'][1]})",
                "차를 1대 더 구하거나, 어르신께 연락해 시간을 바꾸거나 대체 이동을 안내하세요", t, _ids(t))
            continue
        if t["direction"] != "오는편":
            continue
        broken = [i for i in _ids(t) if by_id.get(i, {}).get("promised")
                  and by_id[i]["promised"] != t["depart_time"]]
        if broken:
            add("긴급", "약속 지연", t["date"], when,
                f"안내한 귀가 출발 시각을 못 지켜요: {what} {when} 출발 (어르신 {len(broken)}명)",
                "어르신·보호자에게 바뀐 출발 시각을 바로 알려 주세요", t, broken)
        elif t.get("delay_min", 0) > 0:
            planned = to_hhmm(to_min(when) - t["delay_min"])
            add("주의" if t["delay_min"] >= 15 else "참고", "출발 지연", t["date"], planned,
                f"차가 모두 운행 중이라 {what}가 {t['delay_min']}분 늦게 출발해요 ({planned} → {when}, 어르신 {n}명)",
                "예비 기사님을 미리 대기시키면 줄일 수 있어요", t, _ids(t))

    for date in sorted({t["date"] for t in trips if t["vehicle"] is None}):
        day = [t for t in trips if t["date"] == date]
        need = _vehicles_needed(day)
        add("긴급", "차량 대수", date, None,
            f"이 날은 동시에 차가 최대 {need}대 필요한데 지금 {total}대예요 ({need - total}대 부족)",
            f"차를 {need - total}대 더 구하거나 예약 시간을 나눠 주세요")

    spare = [t for t in trips if t["vehicle"] and t["vehicle"].startswith("예비")]
    for date in sorted({t["date"] for t in spare}):
        ts = [t for t in spare if t["date"] == date]
        times = ", ".join(t["depart_time"] for t in ts)
        add("참고", "예비 차량", date, ts[0]["depart_time"],
            f"예비 차량이 {len(ts)}번 운행해요 ({times})",
            "예비 기사님께 출근 시간을 미리 알려 주세요", None,
            [i for t in ts for i in _ids(t)])

    for date in sorted({t["date"] for t in trips}):
        for a, b in _busy_windows([t for t in trips if t["date"] == date], total):
            add("참고", "혼잡 시간", date, to_hhmm(a),
                f"{to_hhmm(a)}~{to_hhmm(b)} 차 {total}대가 모두 운행 중이에요",
                "이때 진료가 끝나는 어르신은 귀가 차를 더 기다릴 수 있어요")

    fb = [f for f in fallback if f.get("reservation_id")]
    if fb:
        add("긴급", "대체 이동", by_id.get(fb[0]["reservation_id"], {}).get("date"), None,
            f"셔틀로 모실 수 없는 어르신 {len(fb)}명 (" + "; ".join(sorted({f["reason"] for f in fb})) + ")",
            "보호자에게 연락해 가족 차·택시 등 대체 이동을 안내하세요", None,
            [f["reservation_id"] for f in fb])

    out.sort(key=lambda x: (_LEVELS[x["level"]], x["date"] or "", x["time"] or "99:99"))
    return out

# ---------- 입구 함수 ----------
def make_plan(reservations: list[dict]) -> dict:
    return _build(reservations, cancelled=[])


def _build(reservations, cancelled):
    """예약 목록 -> 운행 계획.

    반환 형식
    {
      "dates": [...],
      "trips": [가는편/오는편 운행 목록, 각 운행에 vehicle],
      "excluded": [{"reservation_id", "reason"}],
      "fallback": [{"reservation_id", "direction", "reason"}],   # 운행 종료 이후, 결행 등 대체 수단 필요
      "warnings": [문자열],
      "summary": {...},
      "reservations": [입력 예약 + return_round],  # confirm_return/replan에서 다시 쓰기 위해 보관
      "cancelled": [{"date", "round", "route"}]     # 결행된 귀가 회차 (고정 회차 방식)
    }
    """
    rows = deepcopy(reservations)
    mode = CONFIG.get("return_mode", "call")
    last = to_min(CONFIG["return_rounds"][-1])        # 운행 종료 시각
    cap = CONFIG["vehicle_capacity"]
    ok, excluded, fallback, warnings = [], [], [], []

    for r in rows:
        reason = _check(r)
        if reason:
            excluded.append({"reservation_id": r.get("reservation_id"), "reason": reason})
            continue
        r["return_round"] = None
        if r.get("outbound_cancelled"):
            fallback.append({"reservation_id": r["reservation_id"], "direction": "가는편",
                             "reason": "가는 편 결행 - 예약 변경 또는 대체 이동 필요"})
            continue
        ok.append(r)

    trips = []
    days = {}
    for r in ok:
        days.setdefault((r["date"], r["hospital"]), []).append(r)

    for (date, hosp_name), day in sorted(days.items()):
        hosp = HOSPITAL_BY_NAME[hosp_name]
        fleet = _Fleet()

        # 1) 가는 편 (정적): 전날 계획 -> 먼저 차량 배정
        outs = []
        for route in ROUTES:
            group = sorted((r for r in day if _route(r) == route), key=lambda r: to_min(r["time"]))
            for i, g in enumerate(_chunk(group, lambda r: to_min(r["time"]),
                                         CONFIG["outbound_window_min"], cap), 1):
                t = _outbound(date, hosp, route, g, i)
                if t:
                    outs.append(t)
        for t in sorted(outs, key=lambda t: t["_busy"][0]):
            _assign(fleet, t, warnings)
        fleet.outs = outs
        trips += outs

        # 2) 오는 편 (동적)
        riders = []
        for r in day:
            if r.get("absent") or r.get("return_cancelled"):
                continue                  # 당일 취소·안 나오심 → 귀가 차 필요 없음
            if ready_min(r) > last:
                fallback.append(_no_return(r))
            else:
                riders.append(r)

        if mode == "call":
            _pool_returns(date, hosp, riders, fleet, trips, warnings)
        else:   # fixed
            rets = []
            for route in ROUTES:
                by_round = {}
                for r in riders:
                    if _route(r) != route:
                        continue
                    r["return_round"] = pick_round(ready_min(r), _skipped_rounds(r, cancelled))
                    if r["return_round"] is None:
                        fallback.append(_no_return(r))
                    else:
                        by_round.setdefault(r["return_round"], []).append(r)
                for rd in sorted(by_round, key=to_min):
                    group = sorted(by_round[rd], key=lambda r: r["reservation_id"])
                    for i in range(0, len(group), cap):
                        rets.append(_return(date, hosp, route, group[i:i + cap], to_min(rd), i // cap + 1))
            for t in sorted(rets, key=lambda t: t["_busy"][0]):
                _assign(fleet, t, warnings)
            trips += rets

    for t in trips:
        t.pop("_busy", None)
    trips.sort(key=lambda t: (t["date"], t["direction"] != "가는편", t["depart_time"], t["route"]))

    alerts = _alerts(trips, fallback, rows)
    rets = [t for t in trips if t["direction"] == "오는편"]
    riders_out = [rd for t in rets for s in t["stops"] for rd in s["riders"]]
    waits = [rd["wait_min"] for rd in riders_out]
    idle = [rd["idle_wait_min"] for rd in riders_out]
    summary = {
        "reservations_in": len(reservations),
        "planned": len(ok),
        "excluded": len(excluded),
        "fallback": len(fallback),
        "return_mode": mode,
        "outbound_trips": len(trips) - len(rets),
        "return_trips": len(rets),
        "avg_riders_per_return": round(len(riders_out) / len(rets), 1) if rets else 0,   # 합승 인원
        "vehicles_used": len({t["vehicle"] for t in trips if t["vehicle"]}),
        "spare_trips": sum(1 for t in trips if t["vehicle"] and t["vehicle"].startswith("예비")),
        "circular_links": sum(1 for t in rets if t.get("chained_to")),                    # 순환 연결 횟수
        "deadhead_saved_min": sum(t.get("chain_saved_min", 0) for t in rets),             # 줄어든 빈 차 이동(분)
        "vehicle_shortage": sum(t["vehicle"] is None for t in trips),
        "delayed_departures": sum(1 for t in rets if t.get("delay_min", 0) > 0),
        "vehicles_needed": _vehicles_needed([t for t in trips if t["vehicle"]]),
        "absent": sum(1 for r in ok if r.get("absent") or r.get("return_cancelled")),
        "alerts_urgent": sum(1 for a in alerts if a["level"] == "긴급"),
        "return_wait_avg_min": round(sum(waits) / len(waits), 1) if waits else 0,   # 진료 끝 ~ 출발
        "return_wait_max_min": max(waits) if waits else 0,
        "idle_wait_avg_min": round(sum(idle) / len(idle), 1) if idle else 0,        # 약 받은 뒤 순수 대기
        "idle_wait_max_min": max(idle) if idle else 0,
    }
    return {
        "dates": sorted({r["date"] for r in ok}),
        "trips": trips,
        "excluded": excluded,
        "fallback": fallback,
        "warnings": warnings,
        "alerts": alerts,                 # 운영자용 알림 (긴급·주의·참고, 할 일 포함)
        "summary": summary,
        "reservations": rows,
        "cancelled": deepcopy(cancelled),
        # 당일 취소·안 나오심: [{"reservation_id", "type", "direction", "time"}]
        "absent": [{"reservation_id": r["reservation_id"], "type": r.get("absent") or "귀가 취소",
                    "direction": "오는편" if not r.get("absent") else "전체",
                    "time": r.get("absent_time")}
                   for r in ok if r.get("absent") or r.get("return_cancelled")],
    }


def _rider_index(plan):
    """(예약번호, 방향) -> 그 사람이 타는 차·시각·출발."""
    idx = {}
    for t in plan["trips"]:
        for s in t["stops"]:
            for rd in s["riders"]:
                idx[(rd["reservation_id"], t["direction"])] = {
                    "vehicle": t["vehicle"], "stop_time": s["time"], "round": t.get("round"),
                    # 안내받은 시각인가: 가는 편·고정 회차는 미리 안내, 호출형은 호출한 뒤에만 안내
                    "notified": t["direction"] == "가는편" or not t.get("pooled") or rd.get("confirmed", False)}
    for f in plan.get("fallback", []):
        dirs = ["가는편", "오는편"] if f.get("direction") == "가는편" else ["오는편"]
        for d in dirs:
            idx[(f["reservation_id"], d)] = {"vehicle": None, "stop_time": None, "round": "대체 수단",
                                             "notified": True}   # 대체 수단은 항상 안내
    return idx


def diff_plans(old_plan: dict, new_plan: dict) -> list[dict]:
    """두 계획을 비교해 어르신·보호자에게 다시 안내해야 할 승객 목록을 돌려준다.

    - 차량 번호만 바뀐 경우는 넣지 않는다 (어르신이 할 일이 같음, 기사 운행표에서만 갱신)
    - 귀가편은 병원 출발 시각이 바뀔 때만 (집 도착은 '쯤'으로 안내하는 예상값)
    - 호출형 합승의 귀가편은 '진료 끝' 호출 전에는 안내하지 않은 내부 예상값이므로 넣지 않는다
      (이미 호출해서 출발 시각을 안내받은 사람만 넣음)
    """
    a, b = _rider_index(old_plan), _rider_index(new_plan)

    def when(x, direction):
        """어르신이 지켜야 할 시각: 가는 편은 마을에서 타는 시각, 귀가편은 병원 출발 시각.
        (귀가편 집 도착 시각은 '쯤'으로 안내하는 예상값이라 바뀌어도 다시 안내하지 않음)"""
        if not x:
            return None
        return x["stop_time"] if direction == "가는편" else x["round"]
    notified = lambda x: bool(x and x["notified"])
    changes = []
    for key in sorted(set(a) | set(b)):
        if when(a.get(key), key[1]) != when(b.get(key), key[1]) and (notified(a.get(key)) or notified(b.get(key))):
            changes.append({"reservation_id": key[0], "direction": key[1],
                            "before": a.get(key), "after": b.get(key)})
    return changes


def confirm_return(plan: dict, reservation_id: str, done_time: str) -> dict:
    """'진료 끝' 호출(영수증 사진)이 들어왔을 때 귀가편을 배정한다.

    done_time: 진료가 끝난 시각 "HH:MM"
    반환: {"plan": 새 계획, "status": "확정"|"변경"|"대체 수단 필요",
           "before_round"/"after_round": 귀가 출발 시각, "changes": [바뀐 승객]}
    """
    rows = deepcopy(plan["reservations"])
    target = next((r for r in rows if r.get("reservation_id") == reservation_id), None)
    if target is None or _check(target):
        raise ValueError(f"배차된 예약이 아님: {reservation_id}")
    if target.get("absent") or target.get("return_cancelled"):
        raise ValueError(f"당일 취소된 예약: {reservation_id}")

    before = target.get("return_round")
    target["done_time"] = done_time
    target.pop("promised", None)
    new_plan = _build(rows, plan.get("cancelled", []))
    row = next(r for r in new_plan["reservations"] if r["reservation_id"] == reservation_id)
    after = row["return_round"]
    if after:
        row["promised"] = after          # 이 시각을 어르신에게 안내 -> 이후 재계획에서 지킴

    if after is None:
        status = "대체 수단 필요"
    elif after == before:
        status = "확정"
    else:
        status = "변경"
    return {"plan": new_plan, "status": status, "before_round": before, "after_round": after,
            "changes": diff_plans(plan, new_plan)}


# ---------- 재계획 ----------
def replan(plan: dict, event: dict) -> dict:
    """추가 검사·진료 지연·결행이 생겼을 때 운행 계획을 다시 짠다.

    event 종류
      {"type": "추가검사", "reservation_id": "r005", "test": "CT"}
          -> config의 test_minutes만큼 진료 종료를 늦추고 귀가편 재배정
      {"type": "진료지연", "minutes": 40, "reservation_ids": ["r001", ...]}
          -> 해당 사람들(생략하면 그날 호출 안 한 전원) 진료 종료를 늦춤
      {"type": "결행", "trip_id": "..."}
          -> 그 운행 취소. 가는 편이면 대체 이동 필요로,
             귀가편이면 그 승객들은 원래 출발 시각 이후 다음 차로 (호출형 합승이면 다시 합승 대기열로)
      {"type": "결행", "date": "2026-11-20", "round": "14:00", "route": "R1"(생략하면 전 노선)}
          -> 고정 회차 방식 전용: 그 귀가 회차 취소 (예: 폭설)
      {"type": "취소", "reservation_id": "r005", "time": "07:30"(선택), "direction": "전체"(기본)|"오는편"}
          -> 당일 취소. 전체: 가는 편·귀가 모두 빠짐 / 오는편: 병원에 갔지만 가족 차로 귀가 등
      {"type": "안나오심", "reservation_id": "r005", "time": "07:52"(선택)}
          -> 기사가 정류장에서 기다렸는데 안 나오심. 가는 편·귀가 모두 빠짐 (보호자에게 알림 필요)
         두 경우 모두 다른 어르신의 탑승 시각·차량은 바뀌지 않는다 (이미 안내한 시각).
      {"type": "복구", "reservation_id": "r005"}
          -> 취소·안 나오심을 잘못 눌렀을 때 되돌림 (원래 자리·시각으로 돌아감)

    반환: {"plan": 새 계획, "changes": [바뀐 승객], "affected": [예약번호], "message": 설명}
    """
    rows = deepcopy(plan["reservations"])
    cancelled = deepcopy(plan.get("cancelled", []))
    by_id = {r.get("reservation_id"): r for r in rows}
    kind = event.get("type")

    if kind == "추가검사":
        r = by_id.get(event["reservation_id"])
        if r is None or _check(r):
            raise ValueError(f"배차된 예약이 아님: {event['reservation_id']}")
        test = event.get("test", "기타")
        minutes = CONFIG["test_minutes"].get(test, CONFIG["test_minutes"]["기타"])
        r["extra_min"] = r.get("extra_min", 0) + minutes
        r.pop("promised", None)          # 본인 일정이 바뀌었으니 새로 안내
        message = f"{r['reservation_id']} 추가 검사({test}) {minutes}분 반영"

    elif kind == "진료지연":
        ids = event.get("reservation_ids")
        targets = [by_id[i] for i in ids] if ids else [r for r in rows if not _check(r) and not r.get("done_time")]
        for r in targets:
            r["extra_min"] = r.get("extra_min", 0) + event["minutes"]
            r.pop("promised", None)
        message = f"진료 지연 {event['minutes']}분 반영 ({len(targets)}명)"

    elif kind == "결행":
        if "trip_id" in event:
            trip = next((t for t in plan["trips"] if t["trip_id"] == event["trip_id"]), None)
            if trip is None:
                raise ValueError(f"없는 운행: {event['trip_id']}")
            for s in trip["stops"]:
                for rd in s["riders"]:
                    r = by_id[rd["reservation_id"]]
                    if trip["direction"] == "가는편":
                        r["outbound_cancelled"] = True
                    else:
                        r["not_before"] = to_hhmm(to_min(trip["depart_time"]) + 1)
                        r.pop("promised", None)
            if trip["direction"] == "오는편" and not trip.get("pooled"):
                cancelled.append({"date": trip["date"], "round": trip["round"], "route": trip["route"]})
            message = f"{trip['route_name']} {trip['direction']} {trip['depart_time']} 운행 결행"
        else:
            if CONFIG.get("return_mode", "call") == "call":
                raise ValueError("호출형 합승에는 정해진 회차가 없어요. 운행 하나를 결행하려면 trip_id를 쓰세요.")
            cancelled.append({"date": event["date"], "round": event["round"], "route": event.get("route")})
            where = ROUTES[event["route"]] if event.get("route") else "전 노선"
            message = f"{event['date']} {event['round']} 귀가 회차 결행 ({where})"
    elif kind in ("취소", "안나오심"):
        r = by_id.get(event.get("reservation_id"))
        if r is None or _check(r):
            raise ValueError(f"배차된 예약이 아님: {event.get('reservation_id')}")
        if kind == "취소" and event.get("direction") == "오는편":
            r["return_cancelled"] = True
            message = f"{r['reservation_id']} 귀가 차 취소 (가족 차 등)"
        else:
            r["absent"] = "안 나오심" if kind == "안나오심" else "취소"
            message = f"{r['reservation_id']} {'정류장에 안 나오심' if kind == '안나오심' else '당일 취소'}"
        if event.get("time"):
            r["absent_time"] = event["time"]
        r.pop("promised", None)
    elif kind == "복구":
        r = by_id.get(event.get("reservation_id"))
        if r is None or not (r.get("absent") or r.get("return_cancelled")):
            raise ValueError(f"취소·안 나오심 상태가 아닌 예약: {event.get('reservation_id')}")
        for k in ("absent", "absent_time", "return_cancelled"):
            r.pop(k, None)
        message = f"{r['reservation_id']} 취소·안 나오심 되돌림"
    else:
        raise ValueError(f"모르는 이벤트: {kind}")

    new_plan = _build(rows, cancelled)
    changes = diff_plans(plan, new_plan)
    affected = sorted({c["reservation_id"] for c in changes})
    return {"plan": new_plan, "changes": changes, "affected": affected, "message": message}
