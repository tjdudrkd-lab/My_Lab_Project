"""이동시간 조회.

나중에 카카오맵/T map 경로 API로 바꿀 때는 get_travel_time() 안쪽만 고치면 된다.
지금은 travel_time.csv(거점->병원)를 먼저 보고, 표에 없는 조합(거점->거점 등)은
좌표 직선거리로 대충 추정한다.
"""
import csv
import json
import math
from pathlib import Path

DATA_DIR = Path(__file__).parent / "data"


def _load_json(name):
    with open(DATA_DIR / name, encoding="utf-8") as f:
        return json.load(f)


HOSPITALS = {h["id"]: h for h in _load_json("hospitals.json")["hospitals"]}
HOSPITAL_BY_NAME = {h["name"]: h for h in HOSPITALS.values()}
_STOPS_FILE = _load_json("stops.json")
STOPS = {s["id"]: s for s in _STOPS_FILE["stops"]}
ROUTES = _STOPS_FILE["routes"]
CONFIG = _load_json("config.json")

_TABLE = {}
with open(DATA_DIR / "travel_time.csv", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        _TABLE[(row["from"], row["to"])] = int(row["minutes"])


def _place(place_id):
    return STOPS.get(place_id) or HOSPITALS[place_id]


def _estimate(a, b):
    """좌표 직선거리 x 도로 보정계수 / 평균속도 -> 분."""
    pa, pb = _place(a), _place(b)
    lat1, lng1, lat2, lng2 = map(math.radians, [pa["lat"], pa["lng"], pb["lat"], pb["lng"]])
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lng2 - lng1) / 2) ** 2
    km = 2 * 6371 * math.asin(math.sqrt(h)) * CONFIG["fallback_road_factor"]
    return round(km / CONFIG["fallback_speed_kmh"] * 60)


def get_travel_time(from_id, to_id):
    """두 장소(거점 id 또는 병원 id) 사이 이동시간(분)."""
    if from_id == to_id:
        return 0
    if (from_id, to_id) in _TABLE:
        return _TABLE[(from_id, to_id)]
    if (to_id, from_id) in _TABLE:
        return _TABLE[(to_id, from_id)]
    return _estimate(from_id, to_id)
