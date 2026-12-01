"""화면에 나가는 경고 문구를 사람이 읽는 말로 (운영자 화면용).

배차(B)·검사(D)가 만든 경고에는 프로그램 안의 번호가 그대로 들어 있다.
  차량 부족: 2026-11-20_WJSV_R2_ret_1200_1 (12:00~13:48)
  같은 날 같은 병원 중복 예약 (r788346ac)
→ 화면으로 보내기 직전에만 바꾼다 (창고에 저장된 값·B 코드는 그대로).
  차량 부족: 남부 (신림·귀래) 귀가 차 12:00 출발 (12:00~13:48)
  같은 날 같은 병원 중복 예약 (11월 20일 오전 10:30 예약)

바꾸는 칸: warnings, check_reasons 만. trip_id·reservation_id 칸 자체는 앱이 써야 해서 그대로 둔다.
"""
import json
import re
from pathlib import Path

from store import get_store

TRIP_RE = re.compile(r"(\d{4}-\d{2}-\d{2})_[A-Z0-9]+_(R\d+)_(out|ret)_([0-9_]+)")
RES_RE = re.compile(r"\br[0-9a-f]{8}\b")
TEXT_KEYS = ("warnings", "check_reasons")

_STOPS = Path(__file__).resolve().parent.parent / "dispatch" / "data" / "stops.json"
try:
    ROUTES = json.loads(_STOPS.read_text(encoding="utf-8")).get("routes", {})
except (OSError, ValueError):
    ROUTES = {}


def _hhmm(s):
    return f"{s[:2]}:{s[2:]}" if len(s) == 4 and s.isdigit() else s


def _ampm(hm):
    try:
        h, m = map(int, hm.split(":"))
    except (ValueError, AttributeError):
        return hm or ""
    return f"{'오전' if h < 12 else '오후'} {h if h <= 12 else h - 12}:{m:02d}"


class _Namer:
    """한 번의 응답 안에서 계획·예약을 한 번씩만 읽도록 기억."""

    def __init__(self):
        self.plans, self.res = {}, {}

    def trip(self, m):
        date, route, kind, rest = m.groups()
        tid = m.group(0)
        if date not in self.plans:
            self.plans[date] = {t.get("trip_id"): t for t in (get_store().get("plans", date) or {}).get("trips", [])}
        t = self.plans[date].get(tid)
        parts = rest.split("_")
        seq = parts[-1] if parts[-1].isdigit() else "1"
        if t:
            name = t.get("route_name") or ROUTES.get(route, route)
            what = "병원 가는 차" if t.get("direction") == "가는편" else "귀가 차"
            when = t.get("depart_time") or ""
        else:  # 계획에 없으면 번호에서 읽기
            name = ROUTES.get(route, route)
            what = "병원 가는 차" if kind == "out" else "귀가 차"
            when = _hhmm(parts[0]) if kind == "ret" and len(parts) > 1 else ""
        label = f"{name} {what}" + (f" {when} 출발" if when else "")
        return label + (f" · {seq}번째 차" if seq != "1" else "")

    def reservation(self, m):
        rid = m.group(0)
        if rid not in self.res:
            self.res[rid] = get_store().get("reservations", rid)
        r = self.res[rid]
        if not r:
            return rid
        try:
            _, mo, d = r.get("date", "").split("-")
            day = f"{int(mo)}월 {int(d)}일 "
        except ValueError:
            day = ""
        return f"{day}{_ampm(r.get('time'))} 예약".strip()

    def text(self, s):
        return RES_RE.sub(self.reservation, TRIP_RE.sub(self.trip, s))


def readable(data, _namer=None):
    """응답(dict·list) 안의 warnings·check_reasons 글자만 바꾼 복사본. 원본은 안 건드림."""
    n = _namer or _Namer()
    if isinstance(data, list):
        return [readable(x, n) for x in data]
    if not isinstance(data, dict):
        return data
    out = {}
    for k, v in data.items():
        if k in TEXT_KEYS and isinstance(v, list):
            out[k] = [n.text(x) if isinstance(x, str) else x for x in v]
        else:
            out[k] = readable(v, n)
    return out
