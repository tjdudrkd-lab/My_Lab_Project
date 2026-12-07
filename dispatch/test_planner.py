"""배차 모듈 자동 테스트.

코드를 고친 뒤 이 파일을 실행해서 전부 OK가 나오면, 배차 규칙이 깨지지 않은 것이다.
실행: python test_planner.py      (또는 python -m unittest)
"""
import copy
import unittest

from fake_data import make_fake_reservations, pick_cases
from planner import confirm_return, make_plan, ready_min, replan, to_min
from travel import CONFIG
from views import driver_view, josa, operator_alerts, rider_view, vehicle_label
from live import _sequence, rider_live, trip_live, trip_path
from travel import STOPS

DATE = "2026-11-20"


def riders_of(plan, direction):
    return [rd["reservation_id"] for t in plan["trips"] if t["direction"] == direction
            for s in t["stops"] for rd in s["riders"]]


def one(rid, stop="S1", time="09:00", stay=1.5, **kw):
    r = {"reservation_id": rid, "user_id": "u" + rid[1:], "pickup_stop": stop,
         "hospital": "원주세브란스기독병원", "date": DATE, "time": time, "doc_type": "예약증",
         "prep": [], "need_companion": False, "stay_hours": stay, "confidence": 0.95, "status": "확정"}
    r.update(kw)
    return r


class PlanRules(unittest.TestCase):
    def setUp(self):
        self.reservations = make_fake_reservations()
        self.plan = make_plan(self.reservations)

    def test_same_input_same_result(self):
        self.assertEqual(make_plan(self.reservations), self.plan)

    def test_input_not_changed(self):
        before = copy.deepcopy(self.reservations)
        make_plan(self.reservations)
        self.assertEqual(before, self.reservations)

    def test_check_needed_excluded(self):
        excluded = {e["reservation_id"] for e in self.plan["excluded"]}
        last_two = {r["reservation_id"] for r in self.reservations[-2:]}   # 마지막 2명은 일부러 '확인 필요'
        self.assertEqual(excluded, last_two)
        for rid in last_two:
            self.assertNotIn(rid, riders_of(self.plan, "가는편"))

    def test_everyone_once_each_way(self):
        planned = {r["reservation_id"] for r in self.reservations if r["status"] == "확정"}
        out, ret = riders_of(self.plan, "가는편"), riders_of(self.plan, "오는편")
        fallback = {f["reservation_id"] for f in self.plan["fallback"]}
        self.assertEqual(sorted(out), sorted(planned))
        self.assertEqual(len(ret), len(set(ret)))
        self.assertEqual(set(ret) | fallback, planned)

    def test_capacity(self):
        for t in self.plan["trips"]:
            self.assertLessEqual(t["passenger_count"], CONFIG["vehicle_capacity"], t["trip_id"])

    def test_same_route_only(self):
        from travel import STOPS
        for t in self.plan["trips"]:
            for s in t["stops"]:
                self.assertEqual(STOPS[s["stop"]]["route"], t["route"], t["trip_id"])

    def test_arrive_before_appointment(self):
        for t in self.plan["trips"]:
            if t["direction"] == "가는편":
                first = min(to_min(rd["appointment"]) for s in t["stops"] for rd in s["riders"])
                self.assertLessEqual(to_min(t["arrive_time"]), first - CONFIG["arrival_margin_min"])

    def test_return_after_ready_and_within_wait(self):
        by_id = {r["reservation_id"]: r for r in self.plan["reservations"]}
        for t in self.plan["trips"]:
            if t["direction"] != "오는편":
                continue
            for s in t["stops"]:
                for rd in s["riders"]:
                    self.assertGreaterEqual(to_min(t["depart_time"]), ready_min(by_id[rd["reservation_id"]]))
                    if t.get("delay_min", 0) <= 0:      # 차가 있었으면 최대 대기를 넘지 않음
                        self.assertLessEqual(rd["idle_wait_min"], CONFIG["max_wait_min"], t["trip_id"])

    def test_no_vehicle_double_booked(self):
        busy = {}
        for t in self.plan["trips"]:
            self.assertIsNotNone(t["vehicle"], t["trip_id"])
            busy.setdefault(t["vehicle"], []).append(tuple(to_min(x) for x in t["vehicle_busy"]))
        for v, spans in busy.items():
            spans.sort()
            for (a1, b1), (a2, b2) in zip(spans, spans[1:]):
                self.assertLessEqual(b1, a2, f"{v} 겹침")

    def test_spare_only_when_regulars_busy(self):
        regular = [f"V{i}" for i in range(1, CONFIG["vehicles"] + 1)]
        for t in self.plan["trips"]:
            if t["vehicle"].startswith("예비"):
                a, b = (to_min(x) for x in t["vehicle_busy"])
                for v in regular:
                    overlap = any(not (b <= to_min(o["vehicle_busy"][0]) or a >= to_min(o["vehicle_busy"][1]))
                                  for o in self.plan["trips"] if o["vehicle"] == v)
                    self.assertTrue(overlap, f"{v}가 비어 있는데 예비 차량 사용: {t['trip_id']}")

    def test_split_when_over_capacity(self):
        rows = [one(f"r{i:03d}", time="09:00") for i in range(1, 21)]   # 같은 마을·시각 20명
        plan = make_plan(rows)
        outs = [t for t in plan["trips"] if t["direction"] == "가는편"]
        self.assertEqual(sorted(t["passenger_count"] for t in outs), [5, 15])


class CallsAndReplan(unittest.TestCase):
    """호출·재계획. 여러 데이터 세트에서 상황에 맞는 승객을 자동으로 골라 확인한다."""
    SEEDS = (42, 1, 2, 3, 4, 5)

    def cases(self):
        out = []
        for seed in self.SEEDS:
            plan = make_plan(make_fake_reservations(seed=seed))
            out.append((seed, plan, pick_cases(plan)))
        return out

    def test_early_call_not_later(self):
        for seed, plan, c in self.cases():
            with self.subTest(seed=seed):
                rid, done = c["early"]
                res = confirm_return(plan, rid, done)
                self.assertLessEqual(to_min(res["after_round"]), to_min(res["before_round"]))

    def test_late_call_waits_for_ready(self):
        for seed, plan, c in self.cases():
            with self.subTest(seed=seed):
                rid, done = c["late"]
                res = confirm_return(plan, rid, done)
                self.assertGreaterEqual(to_min(res["after_round"]), to_min(done) + CONFIG["after_done_min"])

    def test_only_caller_notified_on_call(self):
        """호출 전 승객은 안내받은 귀가 시각이 없으므로, 첫 호출 때 다시 안내할 사람은 호출한 본인뿐."""
        for seed, plan, c in self.cases():
            with self.subTest(seed=seed):
                rid, done = c["ontime"]
                res = confirm_return(plan, rid, done)
                self.assertTrue({x["reservation_id"] for x in res["changes"]} <= {rid})

    def test_promise_kept_after_other_events(self):
        """한 번 안내한 귀가 출발 시각은 다른 사람의 추가 검사·지연 때문에 바뀌지 않는다."""
        for seed, plan, c in self.cases():
            with self.subTest(seed=seed):
                rid, done = c["ontime"]
                plan = confirm_return(plan, rid, done)["plan"]
                promised = rider_view(plan, rid)["return"]["return_time"]
                for ev in [{"type": "추가검사", "reservation_id": c["extra_test"], "test": "CT"},
                           {"type": "진료지연", "minutes": 40, "reservation_ids": c["delay_group"]}]:
                    res = replan(plan, ev)
                    plan = res["plan"]
                    self.assertNotIn(rid, res["affected"])
                    self.assertEqual(rider_view(plan, rid)["return"]["return_time"], promised)

    def test_extra_test_not_earlier(self):
        for seed, plan, c in self.cases():
            with self.subTest(seed=seed):
                rid = c["extra_test"]
                before = to_min(rider_view(plan, rid)["return"]["return_time"])
                new = replan(plan, {"type": "추가검사", "reservation_id": rid, "test": "CT"})["plan"]
                self.assertGreaterEqual(to_min(rider_view(new, rid)["return"]["return_time"]), before)

    def test_outbound_cancel_goes_to_fallback(self):
        for seed, plan, c in self.cases():
            with self.subTest(seed=seed):
                trip = next(t for t in plan["trips"] if t["trip_id"] == c["cancel_outbound"])
                riders = [rd["reservation_id"] for s in trip["stops"] for rd in s["riders"]]
                res = replan(plan, {"type": "결행", "trip_id": trip["trip_id"]})
                for rid in riders:
                    self.assertIn(rid, res["affected"])
                    self.assertEqual(rider_view(res["plan"], rid)["status"], "대체 수단 필요")

    def test_return_cancel_moves_riders_later(self):
        for seed, plan, _ in self.cases():
            with self.subTest(seed=seed):
                trip = max((t for t in plan["trips"] if t["direction"] == "오는편"), key=lambda t: t["depart_time"])
                rid = trip["stops"][0]["riders"][0]["reservation_id"]
                new = replan(plan, {"type": "결행", "trip_id": trip["trip_id"]})["plan"]
                v = rider_view(new, rid)
                if v["return"]:
                    self.assertGreater(to_min(v["return"]["return_time"]), to_min(trip["depart_time"]))
                else:
                    self.assertEqual(v["status"], "대체 수단 필요")

    def test_round_cancel_rejected_in_call_mode(self):
        plan = make_plan(make_fake_reservations())
        with self.assertRaises(ValueError):
            replan(plan, {"type": "결행", "date": DATE, "round": "14:00"})


class Circular(unittest.TestCase):
    """순환 운행: 귀가 차가 마을에 내려 준 뒤 같은 노선 가는 편 승객을 바로 태움."""

    def plan_with(self, circular):
        old = CONFIG["circular"]
        CONFIG["circular"] = circular
        try:
            return make_plan(make_fake_reservations())
        finally:
            CONFIG["circular"] = old

    def test_links_happen_and_are_valid(self):
        from travel import get_travel_time
        plan = self.plan_with(True)
        trips = {t["trip_id"]: t for t in plan["trips"]}
        links = [t for t in plan["trips"] if t.get("chained_to")]
        self.assertGreater(len(links), 0)
        for ret in links:
            out = trips[ret["chained_to"]]
            self.assertEqual(out["chained_from"], ret["trip_id"])
            self.assertEqual(ret["route"], out["route"])
            self.assertEqual(ret["vehicle"], out["vehicle"])
            last, first = ret["stops"][-1], out["stops"][0]
            arrive = to_min(last["time"]) + CONFIG["boarding_min"] + get_travel_time(last["stop"], first["stop"])
            idle = to_min(first["time"]) - arrive
            self.assertGreaterEqual(idle, 0, "다음 승객 탑승 시각에 늦음")
            self.assertLessEqual(idle, CONFIG["chain_max_idle_min"], "마을에서 너무 오래 기다림")
            self.assertGreater(ret["chain_saved_min"], 0)

    def test_outbound_riders_not_affected(self):
        """순환을 켜도 가는 편 승객의 탑승 시각·차량은 그대로."""
        key = lambda p: sorted((t["trip_id"], t["vehicle"], [(s["stop"], s["time"]) for s in t["stops"]])
                               for t in p["trips"] if t["direction"] == "가는편")
        self.assertEqual(key(self.plan_with(True)), key(self.plan_with(False)))

    def test_off_means_no_links(self):
        plan = self.plan_with(False)
        self.assertEqual(plan["summary"]["circular_links"], 0)
        self.assertFalse(any(t.get("chained_to") for t in plan["trips"]))


class DedicatedVehicles(unittest.TestCase):
    """노선 전용 차량: 각 차는 자기 노선만 운행 (예비 차량은 어느 노선이나)."""

    def test_each_vehicle_stays_on_its_route(self):
        old = {k: CONFIG.get(k) for k in ("route_vehicles", "spare_vehicles")}
        CONFIG.update(route_vehicles={"R1": 2, "R2": 1, "R3": 1}, spare_vehicles=0)
        try:
            for seed in (42, 1, 2):
                plan = make_plan(make_fake_reservations(seed=seed))
                home = {"V1": "R1", "V2": "R1", "V3": "R2", "V4": "R3"}
                for trip in plan["trips"]:
                    self.assertIsNotNone(trip["vehicle"])
                    self.assertEqual(home[trip["vehicle"]], trip["route"], trip["trip_id"])
        finally:
            CONFIG.update(old)


class DetourPooling(unittest.TestCase):
    """우회 시간 제한 합승: 어떤 어르신도 혼자 곧장 갈 때보다 max_detour_min분 넘게 돌아가지 않는다."""

    def test_no_one_detours_too_much(self):
        from planner import _ORDER_CACHE
        from travel import get_travel_time
        old = {k: CONFIG.get(k) for k in ("return_grouping", "max_detour_min")}
        CONFIG.update(return_grouping="detour", max_detour_min=15)
        _ORDER_CACHE.clear()
        try:
            for seed in (42, 1, 2, 3):
                plan = make_plan(make_fake_reservations(seed=seed))
                for trip in plan["trips"]:
                    if trip["direction"] != "오는편":
                        continue
                    for s in trip["stops"]:
                        ride = to_min(s["time"]) - to_min(trip["depart_time"])
                        self.assertLessEqual(ride - get_travel_time("WJSV", s["stop"]), 15, trip["trip_id"])
        finally:
            CONFIG.update(old)
            _ORDER_CACHE.clear()


class FixedMode(unittest.TestCase):
    def test_fixed_rounds_still_work(self):
        old = CONFIG["return_mode"]
        CONFIG["return_mode"] = "fixed"
        try:
            plan = make_plan(make_fake_reservations())
        finally:
            CONFIG["return_mode"] = old
        for t in plan["trips"]:
            if t["direction"] == "오는편":
                self.assertIn(t["depart_time"], CONFIG["return_rounds"])


class Views(unittest.TestCase):
    def setUp(self):
        self.plan = make_plan(make_fake_reservations())

    def test_rider_view_matches_plan(self):
        rid = riders_of(self.plan, "오는편")[0]
        v = rider_view(self.plan, rid)
        trip = next(t for t in self.plan["trips"] if t["direction"] == "가는편"
                    and any(rd["reservation_id"] == rid for s in t["stops"] for rd in s["riders"]))
        self.assertEqual(v["outbound"]["hospital_arrive"], trip["arrive_time"])
        self.assertFalse(v["return"]["return_confirmed"])
        self.assertTrue(v["return"]["time_text"].endswith("쯤"))

    def test_confirmed_return_has_no_jjeum(self):
        rid, done = pick_cases(self.plan)["early"]
        plan = confirm_return(self.plan, rid, done)["plan"]
        r = rider_view(plan, rid)["return"]
        self.assertTrue(r["return_confirmed"])
        self.assertFalse(r["time_text"].endswith("쯤"))

    def test_driver_view_covers_all_trips(self):
        total = sum(len(driver_view(self.plan, v)["runs"])
                    for v in {t["vehicle"] for t in self.plan["trips"]})
        self.assertEqual(total, len(self.plan["trips"]))

    def test_labels(self):
        self.assertEqual(vehicle_label("V1"), "1호차")
        self.assertEqual(vehicle_label("예비1"), "예비 차량")
        self.assertEqual(josa("1호차", "을를"), "1호차를")
        self.assertEqual(josa("예비 차량", "이가"), "예비 차량이")


class Coordinates(unittest.TestCase):
    def test_views_have_coordinates(self):
        plan = make_plan(make_fake_reservations())
        for v in ("V1", "V2", "V3"):
            for run in driver_view(plan, v)["runs"]:
                for st in run["stops"]:
                    self.assertTrue(37 < st["lat"] < 38 and 127 < st["lng"] < 129, st)
        rid = plan["trips"][0]["stops"][0]["riders"][0]["reservation_id"]
        rv = rider_view(plan, rid)
        self.assertIn("lat", rv["outbound"]["pickup_xy"])


class Live(unittest.TestCase):
    """실시간 위치 → 도착 예상 (보호자 지도)."""

    def setUp(self):
        self.plan = make_plan(make_fake_reservations())
        self.out = next(t for t in self.plan["trips"]
                        if t["direction"] == "가는편" and len(t["stops"]) >= 2)

    def test_on_schedule_matches_plan(self):
        # 계획대로 정류장에 있으면 도착 예상 = 계획 시각
        for seed in (42, 1, 2):
            plan = make_plan(make_fake_reservations(seed=seed))
            for t in plan["trips"]:
                seq = _sequence(t)
                for i, p in enumerate(seq):
                    r = trip_live(plan, t["trip_id"], p["lat"], p["lng"], p["planned"])
                    self.assertEqual([q["eta"] for q in r["points"][i:]],
                                     [q["planned"] for q in r["points"][i:]])
                    self.assertEqual(r["delay_min"], 0)

    def test_late_car_shows_delay(self):
        first = self.out["stops"][0]
        s = STOPS[first["stop"]]
        late = f"{to_min(first['time']) + 20:d}"
        now = f"{int(late) // 60:02d}:{int(late) % 60:02d}"
        r = trip_live(self.plan, self.out["trip_id"], s["lat"], s["lng"], now)
        self.assertEqual(r["delay_min"], 20)

    def test_rider_status_flow(self):
        a, b = self.out["stops"][0], self.out["stops"][1]
        rid = b["riders"][0]["reservation_id"]
        A, B = STOPS[a["stop"]], STOPS[b["stop"]]
        mid = ((A["lat"] + B["lat"]) / 2, (A["lng"] + B["lng"]) / 2)
        self.assertEqual(rider_live(self.plan, rid, *mid, a["time"])["status"], "차가 오는 중")
        self.assertEqual(rider_live(self.plan, rid, B["lat"], B["lng"], b["time"],
                                    passed=[a["stop"], b["stop"]])["status"], "병원 가는 중")
        h = _sequence(self.out)[-1]
        self.assertEqual(rider_live(self.plan, rid, h["lat"], h["lng"],
                                    self.out["arrive_time"])["status"], "병원 도착")

    def test_return_only_after_call(self):
        rid = self.out["stops"][0]["riders"][0]["reservation_id"]
        h = _sequence(self.out)[-1]
        # 호출 전에는 가는 편 기준
        self.assertEqual(rider_live(self.plan, rid, h["lat"], h["lng"], "15:00")["direction"], "가는편")
        appt = next(r["appointment"] for s in self.out["stops"] for r in s["riders"]
                    if r["reservation_id"] == rid)
        done = to_min(appt) + 60
        plan = confirm_return(self.plan, rid, f"{done // 60:02d}:{done % 60:02d}")["plan"]
        ret = next(t for t in plan["trips"] if t["direction"] == "오는편"
                   and any(r["reservation_id"] == rid for s in t["stops"] for r in s["riders"]))
        r = rider_live(plan, rid, h["lat"], h["lng"], ret["depart_time"])
        self.assertEqual((r["direction"], r["status"]), ("오는편", "출발 전"))

    def test_path_starts_and_ends_at_points(self):
        seq = _sequence(self.out)
        line = trip_path(self.out)
        self.assertEqual(line[0], [seq[0]["lat"], seq[0]["lng"]])
        self.assertEqual(line[-1], [seq[-1]["lat"], seq[-1]["lng"]])


class SameDayCancel(unittest.TestCase):
    """당일 취소·안 나오심, 같은 시각을 약속받은 여러 명."""

    @staticmethod
    def _called(seed, n=4):
        plan = make_plan(make_fake_reservations(seed=seed))
        ids = [r["reservation_id"] for t in plan["trips"] if t["direction"] == "가는편"
               for s in t["stops"] for r in s["riders"]]
        for rid in ids[:n]:
            res = next(r for r in plan["reservations"] if r["reservation_id"] == rid)
            d = to_min(res["time"]) + 60
            plan = confirm_return(plan, rid, f"{d // 60:02d}:{d % 60:02d}")["plan"]
        return plan, ids

    @staticmethod
    def _seats(plan):
        return [(t["direction"], r["reservation_id"]) for t in plan["trips"]
                for s in t["stops"] for r in s["riders"]]

    @staticmethod
    def _outbound(plan, skip):
        return {r["reservation_id"]: (s["time"], t["vehicle"]) for t in plan["trips"]
                if t["direction"] == "가는편" for s in t["stops"] for r in s["riders"]
                if r["reservation_id"] != skip}

    def test_no_rider_twice(self):
        # 같은 노선에서 같은 출발을 약속받은 사람이 여럿이어도 한 번씩만 탄다 (버그 수정 확인)
        for seed in (42, 1, 2, 3, 4, 5):
            plan, _ = self._called(seed)
            seats = self._seats(plan)
            self.assertEqual(len(seats), len(set(seats)), seed)

    def test_cancel_and_no_show_keep_others(self):
        for seed in (42, 1, 2, 3):
            plan, ids = self._called(seed)
            promised = {r["reservation_id"]: r["promised"] for r in plan["reservations"] if r.get("promised")}
            for kind, rid in (("안나오심", ids[5]), ("취소", ids[0]), ("취소", ids[-1])):
                out = replan(plan, {"type": kind, "reservation_id": rid})
                new = out["plan"]
                self.assertEqual(self._outbound(plan, rid), self._outbound(new, rid))      # 다른 사람 탑승 시각·차 그대로
                self.assertNotIn(rid, {x[1] for x in self._seats(new)})                   # 본인은 어디에도 없음
                self.assertEqual(out["affected"], [rid])                                  # 다시 안내는 본인(보호자)만
                for other, when in promised.items():
                    if other != rid:
                        deps = [t["depart_time"] for t in new["trips"] if t["direction"] == "오는편"
                                for s in t["stops"] for r in s["riders"] if r["reservation_id"] == other]
                        self.assertEqual(deps, [when])                                    # 약속 그대로
                self.assertIn(rider_view(new, rid)["status"], ("취소", "안 나오심"))
                self.assertEqual(new["absent"][0]["reservation_id"], rid)

    def test_restore_after_mistake(self):
        # 잘못 누른 안 나오심을 되돌리면 원래 계획과 같아진다
        plan, ids = self._called(42)
        rid = ids[5]
        gone = replan(plan, {"type": "안나오심", "reservation_id": rid})["plan"]
        back = replan(gone, {"type": "복구", "reservation_id": rid})["plan"]
        self.assertEqual(self._outbound(plan, None), self._outbound(back, None))
        self.assertEqual(sorted(self._seats(plan)), sorted(self._seats(back)))
        self.assertEqual(back["absent"], [])
        with self.assertRaises(ValueError):
            replan(back, {"type": "복구", "reservation_id": rid})

    def test_whole_trip_cancelled(self):
        plan = make_plan(make_fake_reservations())
        t0 = next(t for t in plan["trips"] if t["direction"] == "가는편")
        for s in t0["stops"]:
            for r in s["riders"]:
                plan = replan(plan, {"type": "취소", "reservation_id": r["reservation_id"]})["plan"]
        self.assertNotIn(t0["trip_id"], [t["trip_id"] for t in plan["trips"]])

    def test_return_only_cancel(self):
        plan = make_plan(make_fake_reservations())
        rid = plan["trips"][0]["stops"][0]["riders"][0]["reservation_id"]
        new = replan(plan, {"type": "취소", "reservation_id": rid, "direction": "오는편"})["plan"]
        seats = self._seats(new)
        self.assertIn(("가는편", rid), seats)
        self.assertNotIn(("오는편", rid), seats)
        with self.assertRaises(ValueError):
            confirm_return(new, rid, "12:00")


class Alerts(unittest.TestCase):
    """운영자 알림: 차량 부족·지연·예비 차량·혼잡 시간."""

    def test_normal_day_has_no_urgent(self):
        plan = make_plan(make_fake_reservations())
        self.assertEqual(operator_alerts(plan)["counts"]["긴급"], 0)
        for a in plan["alerts"]:
            self.assertTrue(a["message"] and a["action"])

    def test_shortage_is_urgent_and_first(self):
        old = {k: CONFIG[k] for k in ("vehicles", "spare_vehicles")}
        CONFIG.update(vehicles=2, spare_vehicles=0)
        try:
            plan = make_plan(make_fake_reservations(n=50, seed=3))
        finally:
            CONFIG.update(old)
        alerts = plan["alerts"]
        self.assertEqual(alerts[0]["level"], "긴급")
        kinds = {a["type"] for a in alerts}
        self.assertIn("차량 부족", kinds)
        self.assertIn("차량 대수", kinds)
        missing = {t["trip_id"] for t in plan["trips"] if t["vehicle"] is None}
        self.assertEqual(missing, {a["trip_id"] for a in alerts if a["type"] == "차량 부족"})

    def test_delay_alert_matches_trip(self):
        plan = make_plan(make_fake_reservations())
        delayed = {t["trip_id"] for t in plan["trips"] if t.get("delay_min", 0) > 0}
        self.assertEqual(delayed, {a["trip_id"] for a in plan["alerts"] if a["type"] == "출발 지연"})


class EarlyArrival(unittest.TestCase):
    """서류에 "예약 40분 전까지 도착"이라고 있으면 병원 도착을 그만큼 앞당긴다."""

    def _one(self, prep, time="13:00"):
        r = {"reservation_id": "e1", "user_id": "u1", "pickup_stop": "S7", "hospital": "원주세브란스기독병원",
             "date": "2026-12-14", "time": time, "stay_hours": 2.0, "need_companion": False,
             "status": "확정", "prep": prep}
        return [t for t in make_plan([r])["trips"] if t["direction"] == "가는편"][0]

    def test_default_30(self):
        self.assertEqual(self._one([])["arrive_time"], "12:30")
        self.assertEqual(self._one(["예약 시간 30분 전까지 도착하십시오"])["arrive_time"], "12:30")

    def test_40_and_hour(self):
        self.assertEqual(self._one(["예약 시간 40분 전까지 도착하십시오"])["arrive_time"], "12:20")
        self.assertEqual(self._one(["검사 1시간 전까지 접수하세요"])["arrive_time"], "12:00")

    def test_fasting_hours_not_arrival(self):
        self.assertEqual(self._one(["검사 4시간 전부터 금식하십시오", "전날 밤 10시 이후 금식"])["arrive_time"], "12:30")

    def test_shared_trip_uses_earliest_need(self):
        base = {"hospital": "원주세브란스기독병원", "date": "2026-12-14", "stay_hours": 2.0,
                "need_companion": False, "status": "확정", "pickup_stop": "S7"}
        rows = [dict(base, reservation_id="a", user_id="a", time="13:00", prep=["예약 40분 전까지 도착"]),
                dict(base, reservation_id="b", user_id="b", time="13:10", prep=[])]
        out = [t for t in make_plan(rows)["trips"] if t["direction"] == "가는편"]
        self.assertEqual(len(out), 1)
        self.assertEqual(out[0]["arrive_time"], "12:20")


if __name__ == "__main__":
    unittest.main(verbosity=2)
