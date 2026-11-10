# dispatch (B: 배차 알고리즘)

예약 목록을 넣으면 운행 계획(가는 편/오는 편)이 나오는 모듈. Python 표준 라이브러리만 사용 (pip 설치 불필요).

## 실행
```
cd dispatch
python run_demo.py
```
결과: 터미널 출력 + `output/plan_example.json`, `output/fake_reservations.json`

## 파일
| 파일 | 내용 |
|---|---|
| `data/hospitals.json` | 병원 4곳 이름·주소·좌표·외래시간 (좌표·외래시간은 확인 필요) |
| `data/stops.json` | 가상 마을 거점 6곳 |
| `data/travel_time.csv` | 거점→병원 이동시간(분, 대략값) |
| `data/config.json` | 정원, 여유시간, 회차 범위 등 조정값 |
| `travel.py` | `get_travel_time()` — 경로 API로 바꿀 때 이 함수만 수정 |
| `fake_data.py` | 가짜 예약 30명 생성 |
| `planner.py` | **입구 함수 `make_plan(reservations) -> dict`** |
| `run_demo.py` | 데모 실행 |

## 입력 (예약 1건)
공통 스키마 + 배차에 필요한 필드 4개 추가 제안: `reservation_id`, `user_id`, `pickup_stop`, `status`
```json
{"reservation_id": "r001", "user_id": "u001", "pickup_stop": "S1",
 "hospital": "강릉아산병원", "date": "2026-11-20", "time": "10:30",
 "doc_type": "예약증", "prep": [], "need_companion": false,
 "stay_hours": 1.5, "confidence": 0.92, "status": "확정"}
```

## 출력
```json
{"dates": [...], "trips": [{"trip_id", "date", "direction", "hospital",
  "depart_time", "arrive_time", "passenger_count",
  "stops": [{"stop", "stop_name", "time", "riders": [...]}]}],
 "excluded": [{"reservation_id", "reason"}], "warnings": [...], "summary": {...}}
```

## 배차 규칙
1. `status`가 "확정"인 예약만 배차
2. 같은 날짜·같은 병원끼리 묶음
3. 가는 편: 예약시각이 `outbound_window_min` 안인 사람끼리, 최대 15명. 먼 거점부터 태우고, 가장 이른 예약시각 − `arrival_margin_min`에 병원 도착
4. 오는 편: 예상 종료시각(예약시각 + stay_hours)이 `return_window_min` 안인 사람끼리. 가장 늦게 끝나는 사람 + `return_buffer_min`에 출발

## 개선 후보
- 승차 순서가 "병원에서 먼 순"이라 경로가 돌아가는 경우가 있음 (예: 원주 가는 편 진부→주천→안흥)
- 춘천 병원 2곳(성심·강원대)은 한 차량으로 합칠 수 있음
- 1명짜리 운행이 많음 → 회차 범위 조정 또는 고정 회차 방식과 비교
