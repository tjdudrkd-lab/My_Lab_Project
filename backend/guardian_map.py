"""보호자 셔틀 지도 (C 작성). 차 위치 저장은 D 의 location.py 가 맡고, 여기는 '보여 주기'만.

- GET /locations/my-elder/map : D 의 location.my_elder (보호자 권한·탑승 중일 때만·20분 지나면 지움) 결과에
  지도용 정보를 더함 → 도착지(병원/집 앞 거점), 도착 예상·안내 문장(B live.rider_live), 실제 도로 선(B route_paths)
- GET /map : 카카오 지도 페이지. 앱(보호자 화면)이 화면 안에 띄움. ?demo=1 이면 체험용 가짜 차
- GET /locations/vehicles/{차량}/map : 운영자: 그 차가 지금 어디쯤인지 (기사가 [운행 시작]한 동안만). 같은 /map 페이지에
  #vehicle=V1 로 열면 이 주소를 씀
- GET /push-config : 앱(C)이 휴대폰 웹 푸시를 켤 때 쓰는 Firebase 웹 설정 + 웹 푸시 키 (서버 환경변수에서).
  FIREBASE_WEB_API_KEY · FIREBASE_WEB_PROJECT_ID · FIREBASE_WEB_SENDER_ID · FIREBASE_WEB_APP_ID · FIREBASE_VAPID_KEY
  (브라우저로 내려가는 공개용 값이지만 코드에 안 쓰고 Render Environment 에 둠). 실제 발송은 D notify.push
- GET /route-map : 기사 길안내 지도. 운행 하나의 정류장 순서대로 번호 + 지나갈 길을 점선으로
  (B 의 route_paths 도로 좌표, 없으면 곧은 점선). 주소 #seq=S1,S3,WJSV&times=09:00,09:20,10:00&title=...
  정류장 id·시각만 받아서 개인정보 없음 → 로그인 없이 열림

카카오 JavaScript 키: 환경 변수 또는 backend/.env 의 KAKAO_JS_KEY (깃허브에 올리지 않음)
         카카오 디벨로퍼스 > JavaScript SDK 도메인에 이 서버 주소(예: http://localhost:8000)를 등록해야 지도가 보임
"""
import json
import os
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException
try:
    from fastapi.responses import HTMLResponse
except ImportError:  # 시험용 FastAPI 흉내(_fake_fastapi.py)에는 없어서, 글자만 담는 대용품
    class HTMLResponse:  # noqa: D101
        def __init__(self, content="", **_):
            self.body = content.encode("utf-8")

import access  # D: 역할 확인
import auth
import location  # D: 차량 위치 저장·삭제·보호자 권한
from auth_routes import current_user
from service import get_plan
from store import BACKEND_DIR, get_store
from travel import HOSPITALS, STOPS  # B: 거점·병원 좌표

try:  # B: 실시간 위치 → 도착 예상·도로 선 (dispatch/live.py). 없거나 고장 나도 지도는 계속 보이게
    import live as _live
except Exception:  # noqa: BLE001
    _live = None

router = APIRouter(tags=["보호자 지도"])
KST = timezone(timedelta(hours=9))


def _trip(date, trip_id):
    plan = get_plan(date) or {}
    return next((t for t in plan.get("trips", []) if t.get("trip_id") == trip_id), None)


def _passed(trip, date):
    """탑승 기록으로 이미 지난 곳 (B live.py 의 passed). 가는 편: 누가 타거나 안 나온 정류장,
    오는 편: 누가 탄 병원 + 누가 내린 정류장"""
    logs = {l.get("reservation_id"): l.get("event")
            for l in get_store().find("trip_logs", date=date, trip_id=trip.get("trip_id"))}
    out = []
    if trip.get("direction") == "오는편" and any(e in ("승차", "하차") for e in logs.values()):
        out.append(trip.get("hospital_id") or _hospital_id(trip))
    for s in trip.get("stops", []):
        events = {logs.get(r.get("reservation_id")) for r in s.get("riders", [])}
        done = {"승차", "미탑승"} if trip.get("direction") == "가는편" else {"하차"}
        if events & done:
            out.append(s.get("stop"))
    return out


def _hospital_id(trip):
    name = trip.get("hospital", "")
    return next((k for k, h in HOSPITALS.items() if h.get("name") == name), next(iter(HOSPITALS)))


def _live_info(log, lat, lng, received):
    """B 의 rider_live 로 '병원에 약 12분 뒤 도착해요 (10:00쯤).' 같은 안내 + 도로 선. 실패하면 None"""
    if _live is None:
        return None
    try:
        plan = get_plan(log.get("date", "")) or {}
        trip = next((t for t in plan.get("trips", []) if t.get("trip_id") == log.get("trip_id")), None)
        if trip is None:
            return None
        hhmm = received.astimezone(KST).strftime("%H:%M")
        return _live.rider_live(plan, log.get("reservation_id"), lat, lng, hhmm,
                                passed=_passed(trip, log.get("date", "")) or None,
                                direction=log.get("leg"))
    except Exception:  # noqa: BLE001  계산이 안 되면 기본 안내로
        return None


def _hospital():
    h = next(iter(HOSPITALS.values()))
    return {"id": h["id"], "name": h["name"], "lat": h["lat"], "lng": h["lng"]}


def _today_log(elder_id, today):
    """그 어르신의 오늘 마지막 탑승 기록 (D location.my_elder 와 같은 기준)"""
    logs = sorted(get_store().find("trip_logs", date=today, user_id=elder_id), key=lambda x: x.get("time", ""))
    return logs[-1] if logs else None


def enrich(item, now):
    """D location.my_elder 결과 한 줄 → 지도용 정보를 더한 한 줄"""
    out = {**item, "elder_name": item.get("name", "")}
    if not item.get("riding") or "lat" not in item:
        return out  # 탑승 중이 아니거나 차 위치가 아직 없음 → D 안내 문장 그대로
    log = _today_log(item.get("elder_id"), now.strftime("%Y-%m-%d"))
    if not log:
        return out
    try:
        received = datetime.fromisoformat(item.get("updated_at", ""))
    except ValueError:
        received = now
    if received.tzinfo is None:
        received = received.replace(tzinfo=KST)
    minutes = max(0, int((now - received).total_seconds() // 60))

    trip = _trip(log.get("date", ""), log.get("trip_id", "")) or {}
    if log.get("leg") == "가는편":
        dest, eta, dest_label = _hospital(), trip.get("arrive_time", ""), "병원 도착"
    else:
        stop = next((s for s in trip.get("stops", [])
                     if any(r.get("user_id") == item.get("elder_id") for r in s.get("riders", []))), None)
        sp = STOPS.get((stop or {}).get("stop", ""), {})
        dest = {"name": (stop or {}).get("stop_name", ""), "lat": sp.get("lat"), "lng": sp.get("lng")}
        eta, dest_label = (stop or {}).get("time", ""), "집 앞 도착"

    eta_min = None
    if eta and log.get("date"):
        try:
            at = datetime.fromisoformat(f"{log['date']}T{eta}").replace(tzinfo=KST)
            left = int((at - now).total_seconds() // 60)
            if 0 < left <= 180:  # 곧 도착할 때만 "몇 분 뒤"
                eta_min = left
        except ValueError:
            pass

    info = _live_info(log, item["lat"], item["lng"], received)
    path = []
    if info and info.get("message") and info.get("status") != "운행 없음":
        path = (info.get("trip") or {}).get("path") or []
        if info.get("eta"):
            eta, eta_min = info["eta"], info.get("min_left")
        message = info["message"]
    else:
        message = (f"{dest_label} 약 {eta_min}분 뒤 ({eta})" if eta_min is not None
                   else f"{dest_label} 예정 {eta}" if eta else item.get("message", "이동 중이에요"))
    out.update(trip_id=log.get("trip_id"), minutes_ago=minutes, destination=dest, eta=eta,
               eta_minutes=eta_min, message=message,
               path=path)  # 이 운행이 지나갈 실제 도로 선 [[위도, 경도], ...]
    return out


def elder_map(user, now=None):
    """보호자: 연결된 어르신마다 지도용 상태 {"elders": [...]}"""
    now = now or datetime.now(KST)
    items = location.my_elder(user, now=now)  # D: 보호자 확인·탑승 중일 때만·오래된 위치 지움
    return {"elders": [enrich(i, now) for i in items if i.get("elder_id")]}


@router.get("/locations/my-elder/map", summary="보호자: 셔틀 지도용 (차 위치 + 도착지·도착 예상·도로 선) [보호자]")
def get_elder_map(user=Depends(current_user)):
    try:
        return elder_map(user)
    except auth.AuthError as e:
        raise HTTPException(e.status, e.message)


def vehicle_map(user, vehicle, now=None):
    """운영자: 차 한 대의 지금 위치 (보호자 지도와 같은 모양 {"elders": [...]}, 이름은 비움).
    위치는 D 의 location 규칙 그대로: 기사가 운행 시작한 동안만 · 20분 넘게 멈추면 지움"""
    access.need_role(user, "operator")
    now = location._now(now)
    car = location._car(vehicle)
    loc = location._fresh(vehicle, now)
    if loc is None:
        return {"elders": [{"riding": False, "vehicle": vehicle, "elder_name": "",
                            "message": f"{car}는 지금 위치가 없어요. 기사님이 [운행 시작]을 누르면 보여요"}]}
    trip = _trip(loc.get("date", ""), loc.get("trip_id", "")) or {}
    try:
        received = datetime.fromisoformat(loc.get("updated_at", ""))
    except ValueError:
        received = now
    if received.tzinfo is None:
        received = received.replace(tzinfo=KST)
    minutes = max(0, int((now - received).total_seconds() // 60))
    out_leg = trip.get("direction", loc.get("leg")) != "오는편"
    if out_leg:
        dest, eta, word = _hospital(), trip.get("arrive_time", ""), "병원 도착"
    else:
        last = (trip.get("stops") or [{}])[-1]
        sp = STOPS.get(last.get("stop", ""), {})
        dest = {"name": last.get("stop_name", ""), "lat": sp.get("lat"), "lng": sp.get("lng")}
        eta, word = last.get("time", ""), "마지막 정류장 도착"
    path = []
    if _live is not None and trip:
        try:
            path = _live.trip_path(trip) or []
        except Exception:  # noqa: BLE001
            path = []
    return {"elders": [{
        "riding": True, "vehicle": vehicle, "elder_name": "", "lat": loc["lat"], "lng": loc["lng"],
        "updated_at": loc.get("updated_at"), "minutes_ago": minutes, "trip_id": loc.get("trip_id"),
        "leg": "가는편" if out_leg else "오는편", "destination": dest, "eta": eta, "eta_minutes": None,
        "message": f"{word} 예정 {eta}" if eta else "운행 중이에요", "path": path,
    }]}


@router.get("/locations/vehicles/{vehicle}/map", summary="운영자: 차 한 대의 지금 위치 (운행 중일 때만) [운영자]")
def get_vehicle_map(vehicle: str, user=Depends(current_user)):
    try:
        return vehicle_map(user, vehicle)
    except auth.AuthError as e:
        raise HTTPException(e.status, e.message)


# ---------- 지도 페이지 (카카오) ----------
def _env(name):
    """서버 환경변수 (Render Environment), 없으면 backend/.env 에서"""
    key = os.environ.get(name)
    if key:
        return key.strip()
    env = BACKEND_DIR / ".env"
    if env.exists():
        for line in env.read_text(encoding="utf-8-sig", errors="ignore").splitlines():  # 메모장 BOM도 괜찮게
            if line.strip().startswith(name + "="):
                return line.split("=", 1)[1].strip().strip('"').strip("'")
    return ""


PUSH_ENV = {"apiKey": "FIREBASE_WEB_API_KEY", "projectId": "FIREBASE_WEB_PROJECT_ID",
            "messagingSenderId": "FIREBASE_WEB_SENDER_ID", "appId": "FIREBASE_WEB_APP_ID",
            "vapidKey": "FIREBASE_VAPID_KEY"}


def push_config():
    """웹 푸시 설정. 다 있어야 enabled=True (하나라도 없으면 앱이 '서버 설정이 아직 없어요' 안내)"""
    out = {k: _env(v) for k, v in PUSH_ENV.items()}
    out["enabled"] = all(out.values())
    out["missing"] = [v for k, v in PUSH_ENV.items() if not out[k]]
    return out


@router.get("/push-config", summary="앱: 휴대폰 웹 푸시 켜기용 Firebase 웹 설정 (공개 값, 서버 환경변수)")
def get_push_config():
    return push_config()


def kakao_key():
    key = _env("KAKAO_JS_KEY")
    if key:
        return key
    return ""


def _demo_path():
    try:
        return (_live._load_paths().get("S1>WJSV") or []) if _live else []
    except Exception:  # noqa: BLE001
        return []


def map_points():
    return {
        "demo_path": _demo_path(),
        "hospital": _hospital(),
        "stops": [{"id": s["id"], "name": s["name"], "lat": s["lat"], "lng": s["lng"]} for s in STOPS.values()],
    }


@router.get("/map", response_class=HTMLResponse, summary="지도 페이지: 정류장·병원·셔틀 위치 (앱 화면 안에 띄움)")
def map_page():
    # token·elder·demo 는 브라우저 주소의 ?뒤에서 페이지가 직접 읽음 (서버 기록에 남기지 않음)
    html = (MAP_HTML
            .replace("__KAKAO_KEY__", json.dumps(kakao_key()))
            .replace("__POINTS__", json.dumps(map_points(), ensure_ascii=False)))
    return HTMLResponse(html)


def _all_paths():
    try:
        return _live._load_paths() if _live else {}
    except Exception:  # noqa: BLE001
        return {}


@router.get("/route-map", response_class=HTMLResponse, summary="기사 길안내 지도: 운행 정류장 순서 + 점선 길 (앱 화면 안에 띄움)")
def route_map_page():
    points = {**map_points(), "paths": _all_paths()}
    points.pop("demo_path", None)
    html = (ROUTE_HTML
            .replace("__KAKAO_KEY__", json.dumps(kakao_key()))
            .replace("__POINTS__", json.dumps(points, ensure_ascii=False)))
    return HTMLResponse(html)


MAP_HTML = r"""<!doctype html>
<html lang="ko"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>셔틀 위치</title>
<style>
  html,body{margin:0;height:100%;font-family:system-ui,-apple-system,"Malgun Gothic",sans-serif;background:#F1F4F9}
  #map{position:absolute;inset:0}
  #info{position:absolute;left:10px;right:10px;bottom:10px;z-index:10;background:#fff;border-radius:18px;
        padding:12px 14px;box-shadow:0 6px 20px rgba(11,31,58,.18);color:#0B1F3A}
  #info b{font-size:17px;display:block} #info .s{margin-top:4px;font-size:15px;color:#4A5568}
  #where{margin-top:6px;font-size:15px;font-weight:800;color:#0B3D91}
  #fit{position:absolute;top:10px;left:10px;z-index:10;border:0;border-radius:14px;background:#0B3D91;color:#fff;
       font-size:14px;font-weight:800;padding:9px 12px;box-shadow:0 3px 10px rgba(0,0,0,.25);display:none;cursor:pointer}
  .pin{display:flex;flex-direction:column;align-items:center;filter:drop-shadow(0 3px 5px rgba(0,0,0,.35))}
  .pin .bubble{font-weight:900;padding:7px 12px;border-radius:16px;border:3px solid #fff;white-space:nowrap}
  .pin .tail{width:0;height:0;border-left:10px solid transparent;border-right:10px solid transparent;margin-top:-3px}
  .pin.car .bubble{background:#0B3D91;color:#FFC800;font-size:15px}
  .pin.car .tail{border-top:14px solid #0B3D91}
  .pin.dest .bubble{background:#FFC800;color:#0B1F3A;font-size:14px;padding:6px 10px}
  .pin.dest .tail{border-top:12px solid #FFC800}
  .spot{width:14px;height:14px;border-radius:50%;border:3px solid #fff;box-shadow:0 1px 4px rgba(0,0,0,.4);position:relative}
  .spot.car{background:#0B3D91} .spot.dest{background:#E0A800}
  .spot.car::after{content:"";position:absolute;left:50%;top:50%;width:14px;height:14px;margin:-7px 0 0 -7px;border-radius:50%;
       background:rgba(11,61,145,.35);animation:pulse 1.8s ease-out infinite}
  @keyframes pulse{from{transform:scale(1);opacity:1}to{transform:scale(4);opacity:0}}
  .stop{background:#fff;color:#4A5568;font-size:11px;font-weight:700;padding:2px 6px;border-radius:8px;
        border:1px solid #D5DDE8;white-space:nowrap;opacity:.85}
  #msg{position:absolute;inset:0;display:flex;align-items:center;justify-content:center;text-align:center;
       padding:24px;color:#4A5568;font-size:16px;line-height:1.6}
</style></head>
<body>
<div id="map"></div><div id="msg">지도를 불러오는 중…</div>
<button id="fit">↺ 화면 맞춤</button>
<div id="info"><b id="title">셔틀 위치</b><div class="s" id="sub"></div><div id="where"></div></div>
<script>
const KEY = __KAKAO_KEY__;
const POINTS = __POINTS__;
const Q = new URLSearchParams(location.search);
const H = new URLSearchParams(location.hash.slice(1));  // 앱은 #token=... 으로 넘김 (서버 기록에 안 남게)
const TOKEN = H.get('token') || Q.get('token') || '';
const ELDER = H.get('elder') || Q.get('elder') || '';
const NAME = H.get('name') || Q.get('name') || '';
const VEHICLE = H.get('vehicle') || Q.get('vehicle') || '';   // 운영자: 차 한 대 보기
const DEMO = Q.get('demo') === '1';
const $ = (id) => document.getElementById(id);
const short = (name) => (name || '').replace(' 행정복지센터 앞', '');

function say(title, sub) { $('title').textContent = title; $('sub').textContent = sub || ''; }

if (!KEY) {
  $('msg').textContent = '카카오 지도 키가 없어요. 서버의 backend/.env 에 KAKAO_JS_KEY 를 넣어 주세요.';
} else {
  const s = document.createElement('script');
  s.src = 'https://dapi.kakao.com/v2/maps/sdk.js?autoload=false&libraries=services&appkey=' + encodeURIComponent(KEY);
  s.onload = () => kakao.maps.load(start);
  s.onerror = () => { $('msg').textContent = '카카오 지도를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.'; };
  document.head.appendChild(s);
}

function label(lat, lng, cls, text, z) {
  const el = document.createElement('div'); el.className = cls; el.textContent = text;
  return new kakao.maps.CustomOverlay({position: new kakao.maps.LatLng(lat, lng), content: el, yAnchor: 1.2, zIndex: z || 1});
}

/* 지도 앱처럼: 정확한 지점에 점, 그 위에 꼬리 달린 말풍선이 점을 가리킴 */
function pin(lat, lng, kind, text, z) {
  const pos = new kakao.maps.LatLng(lat, lng);
  const box = document.createElement('div'); box.className = 'pin ' + kind;
  const bubble = document.createElement('div'); bubble.className = 'bubble'; bubble.textContent = text;
  const tail = document.createElement('div'); tail.className = 'tail';
  box.append(bubble, tail);
  const spotEl = document.createElement('div'); spotEl.className = 'spot ' + kind;
  const spot = new kakao.maps.CustomOverlay({position: pos, content: spotEl, xAnchor: 0.5, yAnchor: 0.5, zIndex: z});
  const tag = new kakao.maps.CustomOverlay({position: pos, content: box, xAnchor: 0.5, yAnchor: 1.15, zIndex: z + 1});
  return {
    setMap(m) { spot.setMap(m); tag.setMap(m); },
    setPosition(p) { spot.setPosition(p); tag.setPosition(p); },
  };
}

let map, car, dest, destKey = '', line, road, roadKey = '', geocoder;
let follow = true;  // 보호자가 지도를 직접 움직이면 자동 맞춤을 멈춤 → "화면 맞춤" 버튼으로 다시 켬
let last = null;

function start() {
  $('msg').style.display = 'none';
  const h = POINTS.hospital;
  map = new kakao.maps.Map($('map'), {center: new kakao.maps.LatLng(h.lat, h.lng), level: 10});
  map.addControl(new kakao.maps.ZoomControl(), kakao.maps.ControlPosition.RIGHT);
  POINTS.stops.forEach(p => label(p.lat, p.lng, 'stop', short(p.name)).setMap(map));
  try { geocoder = new kakao.maps.services.Geocoder(); } catch (e) { geocoder = null; }
  const stopFollow = () => { follow = false; $('fit').style.display = 'block'; };
  kakao.maps.event.addListener(map, 'dragstart', stopFollow);
  kakao.maps.event.addListener(map, 'zoom_start', () => { if (!fitting) stopFollow(); });
  $('fit').onclick = () => { follow = true; $('fit').style.display = 'none'; fit(); };
  window.addEventListener('resize', () => { map.relayout(); if (follow) fit(); });
  showDest(h, '병원');
  refresh();
  setInterval(refresh, 10000);
}

/* 도착지(병원 또는 집 앞 거점)는 노란 큰 표시, 나머지 거점은 작게 */
function showDest(d, word) {
  if (!d || d.lat == null) return;
  const key = d.lat + ',' + d.lng;
  if (key === destKey) return;
  if (dest) dest.setMap(null);
  dest = pin(d.lat, d.lng, 'dest', (word === '병원' ? '🏥 ' : '🏠 ') + short(d.name) + ' (도착)', 4);
  dest.setMap(map); destKey = key; dest.p = d;
}

let fitting = false;
function fit() {
  if (!map) return;
  const b = new kakao.maps.LatLngBounds();
  if (last) b.extend(new kakao.maps.LatLng(last.lat, last.lng));
  if (dest) b.extend(new kakao.maps.LatLng(dest.p.lat, dest.p.lng));
  if (b.isEmpty()) return;
  fitting = true;
  if (last && dest) map.setBounds(b, 90, 110, 160, 110);  // 위·오른쪽·아래(안내 칸)·왼쪽 여백 (이름표가 안 잘리게)
  else map.setCenter(b.getSouthWest());
  if (map.getLevel() < 5) map.setLevel(5);  // 너무 가까우면 동네가 안 보임
  setTimeout(() => { fitting = false; }, 300);
}

let whereKey = '';
function whereText(lat, lng) {
  if (!geocoder) return;
  const key = lat.toFixed(3) + ',' + lng.toFixed(3);
  if (key === whereKey) return;
  whereKey = key;
  geocoder.coord2RegionCode(lng, lat, (res, status) => {
    if (status !== kakao.maps.services.Status.OK || !res.length) return;
    const r = res.find(x => x.region_type === 'H') || res[0];
    $('where').textContent = '📍 지금 위치: ' + [r.region_2depth_name, r.region_3depth_name].filter(Boolean).join(' ') + ' 근처';
  });
}

function showCar(d) {
  last = d;
  const pos = new kakao.maps.LatLng(d.lat, d.lng);
  const text = (d.vehicle || '').replace(/^V/, '') + '호차';
  if (!car) { car = pin(d.lat, d.lng, 'car', '🚌 ' + text, 6); car.setMap(map); }
  else { car.setPosition(pos); }
  if (d.destination) showDest(d.destination, d.leg === '오는편' ? '집' : '병원');
  if (line) { line.setMap(null); line = null; }
  if (d.path && d.path.length > 1) {
    // 실제 도로 선 (B 가 받은 카카오 길찾기 좌표). 운행이 바뀔 때만 다시 그림
    const key = (d.trip_id || '') + d.path.length;
    if (key !== roadKey) {
      if (road) road.setMap(null);
      road = new kakao.maps.Polyline({path: d.path.map(p => new kakao.maps.LatLng(p[0], p[1])),
        strokeWeight: 6, strokeColor: '#0B3D91', strokeOpacity: 0.55, strokeStyle: 'solid'});
      road.setMap(map); roadKey = key;
    }
  } else if (dest) {
    // 도로 선이 없으면 차 → 도착지 점선
    line = new kakao.maps.Polyline({path: [pos, new kakao.maps.LatLng(dest.p.lat, dest.p.lng)],
      strokeWeight: 4, strokeColor: '#0B3D91', strokeOpacity: 0.7, strokeStyle: 'shortdash'});
    line.setMap(map);
  }
  if (follow) fit();
  whereText(d.lat, d.lng);
  const ago = d.minutes_ago === 0 ? '방금' : d.minutes_ago + '분 전';
  say(VEHICLE ? text + ' 운행 중' : (d.elder_name ? d.elder_name + ' 님 · ' : '') + text + '에 타고 이동 중',
      d.message + ' · ' + ago + ' 위치');
}

function hideCar() {
  last = null;
  if (car) { car.setMap(null); car = null; }
  if (line) { line.setMap(null); line = null; }
  if (road) { road.setMap(null); road = null; roadKey = ''; }
  $('where').textContent = '';
}

/* 체험용: 문막 → 병원으로 실제 도로를 따라 움직이는 가짜 차 (도로 좌표가 없으면 대략 길) */
const DEMO_PATH = (POINTS.demo_path && POINTS.demo_path.length > 1) ? POINTS.demo_path : [[37.311, 127.816], [37.318, 127.845], [37.328, 127.872], [37.336, 127.900], [37.343, 127.925], [37.348462, 127.945172]];
let demoStep = 0;
function demoPoint(t) {
  const n = DEMO_PATH.length - 1, x = Math.min(n - 1e-9, t * n), i = Math.floor(x), f = x - i;
  const [a, b] = [DEMO_PATH[i], DEMO_PATH[i + 1]];
  return [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f];
}

async function refresh() {
  if (DEMO) {
    const t = Math.min(1, demoStep++ / 18), [lat, lng] = demoPoint(t);
    showCar({vehicle: 'V1', elder_name: '김순자', minutes_ago: 0, leg: '가는편', lat, lng,
             destination: POINTS.hospital, trip_id: 'demo', path: DEMO_PATH,
             message: (t < 1 ? '병원 도착 약 ' + Math.round(25 * (1 - t)) + '분 뒤' : '병원에 도착했어요') + ' (체험용 가짜 위치)'});
    return;
  }
  try {
    const url = VEHICLE ? '/locations/vehicles/' + encodeURIComponent(VEHICLE) + '/map' : '/locations/my-elder/map';
    const r = await fetch(url, {headers: {Authorization: 'Bearer ' + TOKEN}});
    const data = await r.json();
    if (!r.ok) { say('위치를 볼 수 없어요', data.detail || ''); return; }
    const list = data.elders || [];
    const d = list.find(e => ELDER && e.elder_id === ELDER) || list.find(e => NAME && e.elder_name === NAME)
           || list.find(e => e.riding) || list[0];
    if (!d) { say('연결된 어르신이 없어요', '"어르신 연결하기"를 먼저 해 주세요'); return; }
    if (!d.riding) {
      hideCar();
      say((d.elder_name ? d.elder_name + ' 님' : '셔틀'), d.message);
      return;
    }
    showCar(d);
  } catch (e) {
    say('위치를 불러오지 못했어요', '잠시 후 다시 시도해요');
  }
}
</script>
</body></html>
"""


ROUTE_HTML = r"""<!doctype html>
<html lang="ko"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>운행 길안내</title>
<style>
  html,body{margin:0;height:100%;font-family:system-ui,-apple-system,"Malgun Gothic",sans-serif;background:#F1F4F9}
  #map{position:absolute;inset:0}
  #info{position:absolute;left:10px;right:10px;bottom:10px;z-index:10;background:#fff;border-radius:18px;
        padding:12px 14px;box-shadow:0 6px 20px rgba(11,31,58,.18);color:#0B1F3A;max-height:38%;overflow:auto}
  #info b{font-size:17px;display:block}
  #list{margin-top:6px;font-size:14px;line-height:1.7;color:#4A5568}
  #list .n{display:inline-block;min-width:20px;height:20px;line-height:20px;border-radius:10px;background:#0B3D91;
           color:#fff;font-size:12px;font-weight:900;text-align:center;margin-right:6px}
  #list .n.h{background:#FFC800;color:#0B1F3A}
  #list .t{font-weight:900;color:#0B1F3A;margin-right:6px}
  #fit{position:absolute;top:10px;left:10px;z-index:10;border:0;border-radius:14px;background:#0B3D91;color:#fff;
       font-size:14px;font-weight:800;padding:9px 12px;box-shadow:0 3px 10px rgba(0,0,0,.25);cursor:pointer}
  .pin{display:flex;flex-direction:column;align-items:center;filter:drop-shadow(0 3px 5px rgba(0,0,0,.35))}
  .pin .bubble{font-weight:900;padding:5px 10px;border-radius:14px;border:3px solid #fff;white-space:nowrap;
               background:#0B3D91;color:#fff;font-size:13px}
  .pin .tail{width:0;height:0;border-left:8px solid transparent;border-right:8px solid transparent;margin-top:-3px;
             border-top:11px solid #0B3D91}
  .pin.h .bubble{background:#FFC800;color:#0B1F3A} .pin.h .tail{border-top-color:#FFC800}
  .spot{width:14px;height:14px;border-radius:50%;border:3px solid #fff;box-shadow:0 1px 4px rgba(0,0,0,.4);background:#0B3D91}
  .spot.h{background:#E0A800}
  #msg{position:absolute;inset:0;display:flex;align-items:center;justify-content:center;text-align:center;
       padding:24px;color:#4A5568;font-size:16px;line-height:1.6}
</style></head>
<body>
<div id="map"></div><div id="msg">지도를 불러오는 중…</div>
<button id="fit">↺ 화면 맞춤</button>
<div id="info"><b id="title">운행 길안내</b><div id="list"></div></div>
<script>
const KEY = __KAKAO_KEY__;
const POINTS = __POINTS__;
const H = new URLSearchParams(location.hash.slice(1));
const Q = new URLSearchParams(location.search);
const get = (k) => H.get(k) || Q.get(k) || '';
const SEQ = get('seq').split(',').filter(Boolean);
const TIMES = get('times').split(',');
const $ = (id) => document.getElementById(id);
const short = (name) => (name || '').replace(' 행정복지센터 앞', '');

const PLACES = {};
POINTS.stops.forEach(p => { PLACES[p.id] = p; });
PLACES[POINTS.hospital.id] = {...POINTS.hospital, hospital: true};
const route = SEQ.map((id, i) => ({...(PLACES[id] || {}), id, time: TIMES[i] || ''})).filter(p => p.lat != null);

if (get('title')) $('title').textContent = get('title');
$('list').innerHTML = route.map((p, i) =>
  '<div><span class="n' + (p.hospital ? ' h' : '') + '">' + (p.hospital ? 'H' : i + 1 - route.slice(0, i).filter(x => x.hospital).length) +
  '</span><span class="t">' + p.time + '</span>' + p.name + '</div>').join('');

if (!route.length) {
  $('msg').textContent = '정류장 정보가 없어요.';
} else if (!KEY) {
  $('msg').textContent = '카카오 지도 키가 없어요. 서버의 backend/.env 에 KAKAO_JS_KEY 를 넣어 주세요.';
} else {
  const s = document.createElement('script');
  s.src = 'https://dapi.kakao.com/v2/maps/sdk.js?autoload=false&appkey=' + encodeURIComponent(KEY);
  s.onload = () => kakao.maps.load(start);
  s.onerror = () => { $('msg').textContent = '카카오 지도를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.'; };
  document.head.appendChild(s);
}

let map;
function start() {
  $('msg').style.display = 'none';
  map = new kakao.maps.Map($('map'), {center: new kakao.maps.LatLng(route[0].lat, route[0].lng), level: 9});
  map.addControl(new kakao.maps.ZoomControl(), kakao.maps.ControlPosition.RIGHT);

  // 지나갈 길: 정류장 사이마다 B 의 도로 좌표(없으면 곧게) → 점선
  const line = [];
  for (let i = 0; i + 1 < route.length; i++) {
    const a = route[i], b = route[i + 1];
    const seg = (POINTS.paths || {})[a.id + '>' + b.id] || [];
    const pts = [[a.lat, a.lng], ...seg, [b.lat, b.lng]];
    (line.length ? pts.slice(1) : pts).forEach(p => line.push(new kakao.maps.LatLng(p[0], p[1])));
  }
  if (line.length > 1) {
    new kakao.maps.Polyline({path: line, strokeWeight: 9, strokeColor: '#FFFFFF', strokeOpacity: 0.9,
                             strokeStyle: 'solid'}).setMap(map);
    new kakao.maps.Polyline({path: line, strokeWeight: 5, strokeColor: '#0B3D91', strokeOpacity: 0.95,
                             strokeStyle: 'shortdash'}).setMap(map);
  }

  let n = 0;
  route.forEach((p, i) => {
    const pos = new kakao.maps.LatLng(p.lat, p.lng);
    const kind = p.hospital ? 'h' : '';
    const text = p.hospital ? '🏥 ' + (p.time ? p.time + ' ' : '') + '병원'
                            : (++n) + '. ' + (p.time ? p.time + ' ' : '') + short(p.name);
    const spot = document.createElement('div'); spot.className = 'spot ' + kind;
    new kakao.maps.CustomOverlay({position: pos, content: spot, xAnchor: 0.5, yAnchor: 0.5, zIndex: 3}).setMap(map);
    const box = document.createElement('div'); box.className = 'pin ' + kind;
    const bubble = document.createElement('div'); bubble.className = 'bubble'; bubble.textContent = text;
    const tail = document.createElement('div'); tail.className = 'tail';
    box.append(bubble, tail);
    new kakao.maps.CustomOverlay({position: pos, content: box, xAnchor: 0.5, yAnchor: 1.15, zIndex: 4 + i}).setMap(map);
  });

  $('fit').onclick = fit;
  window.addEventListener('resize', () => { map.relayout(); fit(); });
  fit();
}

function fit() {
  const b = new kakao.maps.LatLngBounds();
  route.forEach(p => b.extend(new kakao.maps.LatLng(p.lat, p.lng)));
  if (route.length > 1) map.setBounds(b, 70, 60, 200, 60);   // 위·오른쪽·아래(안내 칸)·왼쪽
  else map.setCenter(new kakao.maps.LatLng(route[0].lat, route[0].lng));
}
</script>
</body></html>
"""
