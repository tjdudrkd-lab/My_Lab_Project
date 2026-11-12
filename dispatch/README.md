# dispatch (B: 배차)

예약 목록을 넣으면 운행 계획(가는 편/귀가 회차, 차량 배정)이 나오고, 영수증이 들어오면 귀가 회차를 확정·조정하는 모듈. Python 표준 라이브러리만 사용 (pip 설치 불필요).

**범위 (2주차 확정):** 목적지 원주세브란스기독병원 1곳 · 차량 3대 · 원주시 외곽 읍·면 6곳(노선 3개)

## 실행
```
cd dispatch
python run_demo.py
```
결과: 터미널 출력 + `output/plan_example.json`, `output/plan_after_receipts.json`, `output/fake_reservations.json`

## 입구 함수 (`planner.py`)
| 함수 | 하는 일 | 누가 부르나 |
|---|---|---|
| `make_plan(reservations) -> dict` | 예약 목록 → 운행 계획 | A(AI 운영 매니저), D |
| `confirm_return(plan, reservation_id, done_time) -> dict` | 영수증 시각으로 귀가 회차 확정/조정. `{"plan", "status", "before_round", "after_round", "changes"}` | D (영수증 판독 후) |
| `diff_plans(old, new) -> list` | 두 계획 비교 → 탑승 시각·차량·회차가 바뀐 승객 목록 | A (안내문 다시 보낼 사람) |

`status`: `"확정"`(회차 그대로) / `"변경"`(앞·뒤 회차로 이동) / `"대체 수단 필요"`(막차 이후)

## 파일
| 파일 | 내용 |
|---|---|
| `data/hospitals.json` | 원주세브란스기독병원 주소·좌표·외래시간 (확인 필요) |
| `data/stops.json` | 마을 거점 6곳 + 노선 3개 (서부·남부·북부) |
| `data/travel_time.csv` | 거점→병원 이동시간(분, 대략값) |
| `data/config.json` | 차량 수, 정원, 귀가 회차 시각 등 조정값 |
| `travel.py` | `get_travel_time()` — 경로 API로 바꿀 때 이 함수만 수정 |
| `fake_data.py` | 가짜 예약 30명 생성 |
| `planner.py` | 배차 로직 + 입구 함수 3개 |
| `run_demo.py` | 데모 실행 (계획 생성 → 영수증 3건 반영) |

## config.json 값
| 키 | 뜻 |
|---|---|
| `vehicles` | 차량 수 (3) |
| `vehicle_capacity` | 차 1대 정원 (15) |
| `arrival_margin_min` | 가장 이른 예약보다 몇 분 일찍 병원 도착 (30) |
| `boarding_min` | 거점마다 타고 내리는 시간 (3) |
| `outbound_window_min` | 가는 편에서 한 차로 묶을 예약시각 범위 (120) |
| `after_done_min` | 진료 끝나고 수납·약국에 걸리는 시간 (30) |
| `return_rounds` | 병원에서 출발하는 귀가 회차 시각 |

## 입력 (예약 1건)
```json
{"reservation_id": "r001", "user_id": "u001", "pickup_stop": "S1",
 "hospital": "원주세브란스기독병원", "date": "2026-11-20", "time": "10:30",
 "doc_type": "예약증", "prep": [], "need_companion": false,
 "stay_hours": 1.5, "confidence": 0.92, "status": "확정"}
```
영수증이 들어오면 `done_time: "HH:MM"`이 추가된다 (`confirm_return`이 넣음).

## 배차 규칙
1. `status`가 "확정"인 예약만 배차
2. 노선(서부·남부·북부)별로 따로 운행
3. 가는 편: 예약시각이 `outbound_window_min` 안인 사람끼리, 최대 15명. 먼 거점부터 태우고, 가장 이른 예약시각 − `arrival_margin_min`에 병원 도착
4. 귀가: 진료 종료 + `after_done_min` 이후 첫 `return_rounds` 회차. 진료 종료는 영수증이 있으면 실제 시각, 없으면 예상(예약시각 + stay_hours)
5. 차량: 시간 순서대로 비어 있는 차에 배정. 모자라면 `warnings`에 "차량 부족"

## 지금 결과에서 보이는 것 (가짜 예약 30명)
- 12시 귀가 회차에 노선 3개가 동시에 출발해야 하는데, 오후 진료자를 태우러 가는 차와 겹쳐 **차량 3대가 모자람** (3건)
- 귀가 대기 평균 약 80분, 최대 120분 (2시간 간격 회차라서)
- → 3번(시뮬레이션)에서 회차 방식·간격별로 비교, 귀가 차가 마을에 내려 주고 오후 진료자를 태워 오는 "순환 운행"도 검토 후보
