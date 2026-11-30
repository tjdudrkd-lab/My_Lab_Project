"""실제 도로 이동시간 표 만들기 (카카오모빌리티 길찾기 API).

장소가 8곳(마을 거점 7 + 병원 1)뿐이라 배차할 때마다 API를 부르지 않고,
이 파일을 가끔 한 번 실행해서 data/travel_time.csv 를 새로 만든다.
배차(planner.py)는 그 표만 읽으니까 API 키가 없는 팀원도 그대로 돌아간다.

준비
  1. developers.kakao.com → 내 애플리케이션 → 앱 키의 "REST API 키" 복사
     (카카오모빌리티 길찾기는 이 키로 부름. 무료 사용량 안에서 충분)
  2. dispatch 폴더에 .env 파일을 만들고 한 줄 쓰기:   KAKAO_REST_API_KEY=복사한키
     .env 는 .gitignore 에 있어서 깃허브에 안 올라감. 키를 코드에 직접 쓰지 말 것.

실행 (dispatch 폴더에서)
  py make_travel_table.py            → 56개 경로를 물어보고 travel_time.csv 덮어쓰기
  py make_travel_table.py --check    → 저장 안 하고 지금 표와 비교만
  py make_travel_table.py --time 08:00   → 오전 8시 출발 기준 (출퇴근 정체 반영, 미래 길찾기)
  py make_travel_table.py --paths-only   → 시간표는 그대로 두고 지도용 도로 선만 받기

도로 선은 data/route_paths.json 에 같이 저장된다 (live.py 의 trip_path 가 지도 선으로 씀).
"""
import argparse
import csv
import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date, timedelta
from pathlib import Path

from travel import DATA_DIR, HOSPITALS, STOPS, get_travel_time

URL_NOW = "https://apis-navi.kakaomobility.com/v1/directions"
URL_FUTURE = "https://apis-navi.kakaomobility.com/v1/future/directions"
CSV_PATH = DATA_DIR / "travel_time.csv"
PATHS_PATH = DATA_DIR / "route_paths.json"


def load_key():
    key = os.environ.get("KAKAO_REST_API_KEY")
    env = Path(__file__).parent / ".env"
    if not key and env.exists():
        for line in env.read_text(encoding="utf-8").splitlines():
            if line.strip().startswith("KAKAO_REST_API_KEY="):
                key = line.split("=", 1)[1].strip().strip('"').strip("'")
    if not key:
        sys.exit("카카오 REST API 키가 없어요. dispatch/.env 에 KAKAO_REST_API_KEY=키 를 넣어 주세요.")
    return key


def places():
    """id → (이름, 경도, 위도). 카카오는 '경도,위도' 순서."""
    out = {sid: (s["name"], s["lng"], s["lat"]) for sid, s in STOPS.items()}
    out.update({hid: (h["name"], h["lng"], h["lat"]) for hid, h in HOSPITALS.items()})
    return out


def ask(key, a, b, depart=None):
    """a → b 자동차 길찾기. (분, km) 돌려줌. 분은 올림 (늦는 것보다 일찍이 나음)."""
    q = {"origin": f"{a[1]},{a[2]}", "destination": f"{b[1]},{b[2]}", "priority": "RECOMMEND"}
    url = URL_NOW
    if depart:
        q["departure_time"] = depart          # YYYYMMDDHHMM
        url = URL_FUTURE
    req = urllib.request.Request(f"{url}?{urllib.parse.urlencode(q)}",
                                 headers={"Authorization": f"KakaoAK {key}"})
    try:
        with urllib.request.urlopen(req, timeout=10) as res:
            data = json.load(res)
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", "replace")[:200]
        if e.code in (401, 403):
            sys.exit(f"키가 거절됐어요 ({e.code}). REST API 키가 맞는지, 앱에서 카카오모빌리티 사용이 켜져 있는지 확인해 주세요.\n{body}")
        raise RuntimeError(f"HTTP {e.code}: {body}")
    except urllib.error.URLError as e:          # 인터넷 연결 문제면 56번 다 실패하니까 바로 멈춤
        sys.exit(f"카카오 서버에 연결하지 못했어요: {e.reason}\n인터넷 연결(학교·회사 와이파이 차단 등)을 확인해 주세요.")
    route = data["routes"][0]
    if route.get("result_code") != 0:
        raise RuntimeError(route.get("result_msg", "길찾기 실패"))
    s = route["summary"]
    pts = []                                    # 도로 좌표: vertexes = [경도, 위도, 경도, 위도, ...]
    for sec in route.get("sections", []):
        for road in sec.get("roads", []):
            v = road.get("vertexes", [])
            pts += [[round(v[i + 1], 5), round(v[i], 5)] for i in range(0, len(v) - 1, 2)]
    return math.ceil(s["duration"] / 60), round(s["distance"] / 1000, 1), simplify(pts)


def simplify(pts, tol=0.0002):
    """지도 선 점 줄이기 (더글러스-포이커). tol 0.0002도 ≈ 20m. 모양은 거의 그대로."""
    if len(pts) < 3:
        return pts
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        (y1, x1), (y2, x2) = pts[a], pts[b]
        best, far = 0.0, None
        for i in range(a + 1, b):
            y, x = pts[i]
            num = abs((x2 - x1) * (y1 - y) - (x1 - x) * (y2 - y1))
            den = math.hypot(x2 - x1, y2 - y1) or 1e-12
            d = num / den if (x1, y1) != (x2, y2) else math.hypot(x - x1, y - y1)
            if d > best:
                best, far = d, i
        if far is not None and best > tol:
            keep[far] = True
            stack += [(a, far), (far, b)]
    return [p for p, k in zip(pts, keep) if k]


def next_weekday_at(hhmm):
    d = date.today() + timedelta(days=1)
    while d.weekday() >= 5:                   # 주말 말고 평일
        d += timedelta(days=1)
    return d.strftime("%Y%m%d") + hhmm.replace(":", "")


def main():
    ap = argparse.ArgumentParser(description="카카오 길찾기로 이동시간 표 만들기")
    ap.add_argument("--check", action="store_true", help="저장하지 않고 비교만")
    ap.add_argument("--time", help="출발 시각 HH:MM (다음 평일 기준, 정체 반영)")
    ap.add_argument("--paths-only", action="store_true", help="시간표는 그대로, 지도 선만 저장")
    args = ap.parse_args()

    key = load_key()
    depart = next_weekday_at(args.time) if args.time else None
    pl = places()
    ids = list(pl)
    rows, fails, paths = [], [], {}
    print(f"{len(ids)}곳 → {len(ids) * (len(ids) - 1)}개 경로 물어보는 중"
          + (f" (출발 {depart[:8]} {args.time})" if depart else " (지금 교통 기준)"))
    for a in ids:
        for b in ids:
            if a == b:
                continue
            try:
                minutes, km, line = ask(key, pl[a], pl[b], depart)
            except Exception as e:                       # 한 경로가 실패해도 나머지는 계속
                fails.append(f"{a}→{b}: {e}")
                continue
            old = get_travel_time(a, b)
            rows.append({"from": a, "to": b, "minutes": minutes, "km": km, "source": "kakao"})
            if line:
                paths[f"{a}>{b}"] = line
            mark = "" if abs(minutes - old) < 5 else f"  (전 {old}분)"
            print(f"  {pl[a][0]} → {pl[b][0]}: {minutes}분 {km}km{mark}")
            time.sleep(0.1)                              # 너무 빨리 부르지 않기

    if fails:
        print("\n실패한 경로 (예전 값/추정값을 그대로 씀):\n  " + "\n  ".join(fails))
    if paths and not args.check:
        PATHS_PATH.write_text(json.dumps(paths, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        print(f"\n지도 선 저장: data/route_paths.json ({len(paths)}개 구간, 점 {sum(map(len, paths.values()))}개)")
    if args.paths_only:
        print("시간표(travel_time.csv)는 그대로 둠 (--paths-only)")
        return
    if args.check or not rows:
        print("\n저장 안 함" + (" (--check)" if args.check else ""))
        return
    with open(CSV_PATH, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=["from", "to", "minutes", "km", "source"])
        w.writeheader()
        w.writerows(rows)
    print(f"\n저장 완료: data/travel_time.csv ({len(rows)}개). py test_planner.py 로 확인해 주세요.")


if __name__ == "__main__":
    main()
