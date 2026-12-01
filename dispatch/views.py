"""화면용 데이터 함수.

운행 계획(plan)에서 화면 하나에 필요한 값만 골라 정리해 준다.
C(앱)는 plan 전체를 뒤질 필요 없이 이 결과를 그대로 화면에 넣으면 된다.

- rider_view(plan, reservation_id) : 어르신 홈·탑승권·보호자 화면 (한 사람의 하루)
- driver_view(plan, vehicle, date) : 기사 화면 (차 한 대의 하루 운행표)

시각 표시 규칙
- 가는 편 시각: 전날 확정 -> "9:00"
- 귀가 시각: '진료 끝' 호출 전에는 예상값 -> "13:30쯤" (return_confirmed = False)
             호출 후 안내한 시각 -> "13:30"   (return_confirmed = True)
"""
from datetime import date as _date

from travel import HOSPITAL_BY_NAME, STOPS

WEEKDAYS = "월화수목금토일"


def _hosp_xy(name):
    h = HOSPITAL_BY_NAME[name]
    return {"lat": h["lat"], "lng": h["lng"]}


def _stop_xy(stop_id):
    s = STOPS[stop_id]
    return {"lat": s["lat"], "lng": s["lng"]}


def vehicle_label(v):
    """V1 -> '1호차', 예비1 -> '예비 차량'."""
    if not v:
        return None
    if v.startswith("V"):
        return f"{v[1:]}호차"
    return "예비 차량"


def josa(word, pair):
    """받침에 맞는 조사를 붙인다. josa('1호차', '을를') -> '1호차를', josa('예비 차량', '이가') -> '예비 차량이'."""
    if not word:
        return word
    last = word[-1]
    has_final = "가" <= last <= "힣" and (ord(last) - 0xAC00) % 28 != 0
    return word + (pair[0] if has_final else pair[1])


def date_label(d):
    """'2026-11-20' -> '11월 20일 (금)'."""
    x = _date.fromisoformat(d)
    return f"{x.month}월 {x.day}일 ({WEEKDAYS[x.weekday()]})"


def short_time(hhmm):
    """'09:00' -> '9:00' (화면용)."""
    return hhmm[1:] if hhmm and hhmm.startswith("0") else hhmm


def _find(plan, reservation_id, direction):
    for t in plan["trips"]:
        if t["direction"] != direction:
            continue
        for s in t["stops"]:
            for rd in s["riders"]:
                if rd["reservation_id"] == reservation_id:
                    return t, s, rd
    return None, None, None


def rider_view(plan: dict, reservation_id: str) -> dict:
    """어르신·보호자 화면에 들어갈 값.

    반환 예
    {
      "reservation_id": "r011", "date": "2026-11-20", "date_label": "11월 20일 (금)",
      "hospital": "원주세브란스기독병원", "appointment": "10:30",
      "prep": ["전날 밤 9시 이후 금식"], "need_companion": true,
      "status": "정상" | "대체 수단 필요" | "배차 제외" | "취소" | "안 나오심",
      "outbound": {"vehicle_label": "1호차", "pickup_time": "09:00", "pickup_stop": "부론면 ...",
                   "hospital_arrive": "10:00"},
      "return":   {"return_time": "13:30", "return_confirmed": false, "time_text": "13:30쯤",
                   "vehicle_label": "2호차", "board_at": "병원 정문 앞",
                   "home_arrive": "14:30", "home_stop": "부론면 ..."},
      "timeline": [{"time": "9:00", "title": "마을회관 앞에서 차 타기", "detail": "..."}, ...],
      "message": "사정이 있으면 이유"
    }
    """
    res = next((r for r in plan["reservations"] if r.get("reservation_id") == reservation_id), None)
    if res is None:
        raise ValueError(f"없는 예약: {reservation_id}")
    hosp = HOSPITAL_BY_NAME.get(res["hospital"], {})
    board_at = hosp.get("pickup_point", "병원 정문 앞")

    view = {
        "reservation_id": reservation_id,
        "user_id": res.get("user_id"),
        "date": res["date"],
        "date_label": date_label(res["date"]),
        "hospital": res["hospital"],
        "appointment": res["time"],
        "prep": res.get("prep", []),
        "need_companion": res.get("need_companion", False),
        "status": "정상",
        "outbound": None,
        "return": None,
        "timeline": [],
        "message": "",
    }

    excluded = next((e for e in plan["excluded"] if e["reservation_id"] == reservation_id), None)
    if excluded:
        view.update(status="배차 제외", message=f"배차 전 확인이 필요해요 ({excluded['reason']})")
        return view

    if res.get("absent"):
        view.update(status=res["absent"],
                    message="정류장에 나오지 않으셔서 차가 먼저 출발했어요. 운영센터로 연락해 주세요."
                    if res["absent"] == "안 나오심" else "오늘 병원 가는 일정이 취소됐어요.")
        return view

    fb = [f for f in plan["fallback"] if f["reservation_id"] == reservation_id]
    if fb:
        view.update(status="대체 수단 필요", message=fb[0]["reason"])

    # 가는 편
    t, s, _ = _find(plan, reservation_id, "가는편")
    if t:
        view["outbound"] = {
            "vehicle_label": vehicle_label(t["vehicle"]),
            "pickup_time": s["time"],
            "pickup_stop": s["stop_name"],
            "pickup_xy": _stop_xy(s["stop"]),      # 지도·길안내용 좌표
            "hospital_arrive": t["arrive_time"],
        }
        view["timeline"] += [
            {"time": short_time(s["time"]), "title": f"{s['stop_name']}에서 차 타기",
             "detail": f"{vehicle_label(t['vehicle']) or '차량 배정 중'}"},
            {"time": short_time(t["arrive_time"]), "title": "병원 도착", "detail": res["hospital"]},
        ]
    view["timeline"].append({"time": short_time(res["time"]), "title": "병원 진료",
                             "detail": "보호자와 함께" if res.get("need_companion") else ""})

    # 오는 편
    t, s, rd = _find(plan, reservation_id, "오는편")
    if t:
        confirmed = bool(res.get("promised"))
        mark = "" if confirmed else "쯤"
        view["return"] = {
            "return_time": t["depart_time"],
            "return_confirmed": confirmed,
            "time_text": f"{short_time(t['depart_time'])}{mark}",
            "vehicle_label": vehicle_label(t["vehicle"]),
            "board_at": board_at,
            "home_arrive": s["time"],            # 예상값 (화면에는 '쯤'을 붙여 표시)
            "home_stop": s["stop_name"],
            "home_xy": _stop_xy(s["stop"]),
        }
        view["timeline"] += [
            {"time": f"{short_time(t['depart_time'])}{mark}", "title": "돌아오는 차 타기",
             "detail": board_at if confirmed else f"{board_at} · 진료가 끝나면 '진료 끝'을 눌러 주세요"},
            {"time": f"{short_time(s['time'])}쯤", "title": "집에 도착", "detail": s["stop_name"]},   # 도착은 항상 예상값
        ]
    return view


def driver_view(plan: dict, vehicle: str, date: str | None = None) -> dict:
    """기사 화면: 차 한 대의 하루 운행표 (시간 순서).

    반환 예
    {
      "vehicle": "V1", "vehicle_label": "1호차", "date": "2026-11-20",
      "runs": [
        {"trip_id": ..., "direction": "가는편", "route_name": "남부 (신림·귀래)",
         "start": "06:42", "end": "08:30", "passengers": 5,
         "stops": [{"time": "07:17", "place": "귀래면 ...", "lat": 37.17, "lng": 127.88, "action": "승차", "count": 1,
                    "riders": ["r001"], "notes": ["r018 동행 필요"]}, ...,
                   {"time": "08:30", "place": "원주세브란스기독병원", "action": "하차", "count": 5}]},
        ...
      ]
    }
    """
    trips = [t for t in plan["trips"] if t["vehicle"] == vehicle and (date is None or t["date"] == date)]
    runs = []
    for t in sorted(trips, key=lambda t: t["vehicle_busy"][0]):
        stops = []
        if t["direction"] == "오는편":
            stops.append({"time": t["depart_time"], "place": t["hospital"], "action": "승차",
                          "count": t["passenger_count"], "riders": [], "notes": [],
                          **_hosp_xy(t["hospital"])})
        for s in t["stops"]:
            stops.append({
                "time": s["time"],
                "place": s["stop_name"],
                **_stop_xy(s["stop"]),                 # 정류장 좌표 (길안내·지도용)
                "action": "승차" if t["direction"] == "가는편" else "하차",
                "count": len(s["riders"]),
                "riders": [rd["reservation_id"] for rd in s["riders"]],
                "names": [rd.get("name", "") for rd in s["riders"]],   # 예약에 이름이 있을 때만 채워짐
                "notes": [f"{rd.get('name') or rd['reservation_id']} {rd['note']}"
                          for rd in s["riders"] if rd.get("note")],
            })
        if t["direction"] == "가는편":
            stops.append({"time": t["arrive_time"], "place": t["hospital"], "action": "하차",
                          "count": t["passenger_count"], "riders": [], "notes": [],
                          **_hosp_xy(t["hospital"])})
        then = None
        if t.get("chained_to"):
            nxt = next(o for o in plan["trips"] if o["trip_id"] == t["chained_to"])
            then = (f"병원으로 돌아가지 말고 {nxt['stops'][0]['stop_name']}에서 대기 → "
                    f"{nxt['stops'][0]['time']} 가는 편 승객 태우기")
        runs.append({
            "then": then,                 # 순환 운행: 이 운행이 끝나면 바로 이어서 할 일
            "trip_id": t["trip_id"],
            "direction": t["direction"],
            "route_name": t["route_name"],
            "start": t["vehicle_busy"][0],
            "end": t["vehicle_busy"][1],
            "passengers": t["passenger_count"],
            "stops": stops,
        })
    return {"vehicle": vehicle, "vehicle_label": vehicle_label(vehicle),
            "date": date or (trips[0]["date"] if trips else None), "runs": runs}


def operator_alerts(plan: dict) -> dict:
    """운영자 화면 맨 위에 보여줄 알림 묶음.

    반환 {"headline": "긴급 2건 · 주의 1건", "counts": {"긴급": 2, "주의": 1, "참고": 3},
          "items": plan["alerts"]}  (긴급 → 주의 → 참고 순, 각 항목에 message·action)
    """
    items = plan.get("alerts", [])
    counts = {lv: sum(1 for a in items if a["level"] == lv) for lv in ("긴급", "주의", "참고")}
    shown = [f"{lv} {n}건" for lv, n in counts.items() if n and lv != "참고"]
    headline = " · ".join(shown) if shown else "급한 일 없음"
    return {"headline": headline, "counts": counts, "items": items}
