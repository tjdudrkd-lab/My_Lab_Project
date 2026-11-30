"""마을 거점 좌표 확인 (카카오 장소 검색).

stops.json 의 좌표는 처음에 '읍·면 소재지 부근 대략값'으로 넣었다.
이 파일은 각 행정복지센터를 카카오 지도에서 검색해 실제 좌표와 비교한다.
키는 make_travel_table.py 와 같은 dispatch/.env 의 KAKAO_REST_API_KEY 를 쓴다.

실행 (dispatch 폴더에서)
  py check_stops.py          → 비교만 (파일 안 바꿈)
  py check_stops.py --save   → stops.json 좌표를 검색 결과로 바꿈
그 다음 좌표가 바뀌었으면 이동시간 표와 지도 선도 다시 받기:
  py make_travel_table.py --time 08:00
"""
import argparse
import json
import sys
import urllib.error
import urllib.parse
import urllib.request

from make_travel_table import load_key
from travel import DATA_DIR, HOSPITALS
from live import _km

URL = "https://dapi.kakao.com/v2/local/search/keyword.json"
STOPS_PATH = DATA_DIR / "stops.json"


def search(key, query):
    req = urllib.request.Request(f"{URL}?{urllib.parse.urlencode({'query': query, 'size': 5})}",
                                 headers={"Authorization": f"KakaoAK {key}"})
    try:
        with urllib.request.urlopen(req, timeout=10) as res:
            return json.load(res)["documents"]
    except urllib.error.HTTPError as e:
        sys.exit(f"검색 실패 ({e.code}): {e.read().decode('utf-8', 'replace')[:200]}")
    except urllib.error.URLError as e:
        sys.exit(f"카카오 서버에 연결하지 못했어요: {e.reason}")


def town(stop_name):
    """'흥업면 행정복지센터 앞' → '흥업면'."""
    return stop_name.split()[0]


def main():
    ap = argparse.ArgumentParser(description="마을 거점 좌표를 카카오 장소 검색과 비교")
    ap.add_argument("--save", action="store_true", help="stops.json 좌표를 검색 결과로 바꾸기")
    args = ap.parse_args()
    key = load_key()

    data = json.loads(STOPS_PATH.read_text(encoding="utf-8"))
    changed = 0
    print("거점            지금 좌표 → 카카오 검색 결과 (차이)")
    for s in data["stops"]:
        t = town(s["name"])
        docs = search(key, f"원주시 {t} 행정복지센터")
        # 이름에 면·읍 이름과 '행정복지센터'가 같이 들어간 곳을 고름
        hit = next((d for d in docs if t in d["place_name"] and "행정복지센터" in d["place_name"]), None)
        if not hit:
            print(f"  {s['id']} {t}: 검색 결과 없음 → 그대로 둠")
            continue
        lat, lng = round(float(hit["y"]), 6), round(float(hit["x"]), 6)
        diff = _km((s["lat"], s["lng"]), (lat, lng))
        addr = hit.get("road_address_name") or hit.get("address_name")
        flag = "  ← 확인" if diff > 0.5 else ""
        print(f"  {s['id']} {t}: ({s['lat']}, {s['lng']}) → ({lat}, {lng}) {diff:.1f}km{flag}")
        print(f"       {hit['place_name']} · {addr}")
        if args.save and diff > 0.05:
            s["lat"], s["lng"] = lat, lng
            changed += 1

    for h in HOSPITALS.values():                 # 병원은 확인만 (구글 지도에서 받은 정확한 값)
        docs = search(key, h["name"])
        if docs:
            d = docs[0]
            diff = _km((h["lat"], h["lng"]), (float(d["y"]), float(d["x"])))
            print(f"  {h['id']} 병원: {d['place_name']} 차이 {diff:.1f}km (병원 좌표는 바꾸지 않음)")

    if args.save and changed:
        data["_note"] = data["_note"].replace(
            "좌표는 읍·면 소재지 부근 대략값.",
            "좌표는 각 행정복지센터 (카카오 장소 검색, check_stops.py).")
        STOPS_PATH.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"\nstops.json 좌표 {changed}곳 바꿈 → 이제 `py make_travel_table.py --time 08:00` 실행")
    elif args.save:
        print("\n바꿀 좌표 없음")
    else:
        print("\n비교만 했어요. 바꾸려면 `py check_stops.py --save`")


if __name__ == "__main__":
    main()
