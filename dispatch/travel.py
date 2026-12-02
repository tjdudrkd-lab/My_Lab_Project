"""이동시간 조회.

travel_time.csv 를 먼저 보고, 표에 없는 조합은 좌표 직선거리로 대충 추정한다.
실제 도로 시간으로 바꾸려면 make_travel_table.py (카카오 길찾기)를 한 번 실행하면
표가 모든 장소 쌍(56개)으로 새로 만들어진다. 배차할 때는 API를 부르지 않는다.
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
_KM = {}
with open(DATA_DIR / "travel_time.csv", encoding="utf-8") as f:
    for row in csv.DictReader(f):
        _TABLE[(row["from"], row["to"])] = int(row["minutes"])
        if row.get("km"):
            _KM[(row["from"], row["to"])] = float(row["km"])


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


def get_distance_km(from_id, to_id):
    """두 장소 사이 도로 거리(km). 카카오 표에 있으면 그 값, 없으면 직선거리 × 도로 보정계수."""
    if from_id == to_id:
        return 0.0
    if (from_id, to_id) in _KM:
        return _KM[(from_id, to_id)]
    if (to_id, from_id) in _KM:
        return _KM[(to_id, from_id)]
    pa, pb = _place(from_id), _place(to_id)
    lat1, lng1, lat2, lng2 = map(math.radians, [pa["lat"], pa["lng"], pb["lat"], pb["lng"]])
    h = math.sin((lat2 - lat1) / 2) ** 2 + math.cos(lat1) * math.cos(lat2) * math.sin((lng2 - lng1) / 2) ** 2
    return round(2 * 6371 * math.asin(math.sqrt(h)) * CONFIG["fallback_road_factor"], 1)
