# dispatch (B: 배차)

예약 목록을 넣으면 운행 계획(가는 편/귀가 회차, 차량 배정)이 나오고, 영수증·추가 검사·지연·결행이 생기면 귀가 회차를 다시 잡는 모듈. Python 표준 라이브러리만 사용 (pip 설치 불필요).

**범위 (2주차 확정):** 목적지 원주세브란스기독병원 1곳 · 차량 3대 · 원주시 외곽 읍·면 6곳(노선 3개)

## 실행
```
cd dispatch
python run_demo.py
```
결과: 터미널 출력 + `output/` 폴더 (`plan_example.json` → `plan_after_receipts.json` → `plan_after_replan.json`)

시뮬레이션 (귀가 방식 3가지 비교):
```
python simulate.py
```
결과: `output/simulation_result.csv` (방식별 평균), `output/simulation_detail.csv` (데이터 세트별)

## 입구 함수 (`planner.py`)
| 함수 | 하는 일 | 누가 부르나 |
|---|---|---|
| `make_plan(reservations) -> dict` | 예약 목록 → 운행 계획 | A(AI 운영 매니저), D |
| `confirm_return(plan, reservation_id, done_time) -> dict` | 영수증 시각으로 귀가 회차 확정/조정. `{"plan", "status", "before_round", "after_round", "changes"}` | D (영수증 판독 후) |
| `replan(plan, event) -> dict` | 추가 검사·진료 지연·결행 반영. `{"plan", "changes", "affected", "message"}` | A(AI 운영 매니저), D |
| `diff_plans(old, new) -> list` | 두 계획 비교 → 탑승 시각·차량·회차가 바뀐 승객 목록 | A (안내문 다시 보낼 사람) |

`status`: `"확정"`(회차 그대로) / `"변경"`(앞·뒤 회차로 이동) / `"대체 수단 필요"`(막차 이후)

### replan 이벤트 형식
| 상황 | event |
|---|---|
| 추가 검사 | `{"type": "추가검사", "reservation_id": "r004", "test": "CT"}` → `test_minutes`만큼 늦춤 |
| 진료 지연 | `{"type": "진료지연", "minutes": 40, "reservation_ids": ["r005"]}` (ids 생략 = 영수증 안 낸 전원) |
| 운행 하나 결행 | `{"type": "결행", "trip_id": "2026-11-20_WJSV_R3_out_3"}` → 귀가편이면 같은 노선 다음 회차로, 가는 편이면 대체 수단 필요 |
| 회차 결행 (폭설 등) | `{"type": "결행", "date": "2026-11-20", "round": "16:00", "route": "R1"}` (route 생략 = 전 노선) |

`affected`가 안내문을 다시 보낼 사람 명단이다.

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
| `run_demo.py` | 데모 실행 (계획 생성 → 영수증 3건 → 재계획 4건) |
| `simulate.py` | 운행 효율 시뮬레이션 (즉시 출발 / 고정 회차 / AI 결정) |

## config.json 값
| 키 | 뜻 |
|---|---|
| `vehicles` | 차량 수 (3) |
| `vehicle_capacity` | 차 1대 정원 (15) |
| `arrival_margin_min` | 가장 이른 예약보다 몇 분 일찍 병원 도착 (30) |
| `boarding_min` | 거점마다 타고 내리는 시간 (3) |
| `outbound_window_min` | 가는 편에서 한 차로 묶을 예약시각 범위 (120) |
| `after_done_min` | 진료 끝나고 수납·약국에 걸리는 시간 (30) |
| `return_mode` | 귀가 방식: `fixed`(고정 회차, 기본) / `immediate`(즉시 출발) / `ai`(AI 결정) |
| `return_rounds` | 병원에서 출발하는 귀가 회차 시각. 다른 방식에서는 마지막 값이 운행 종료 시각 |
| `immediate_batch_min` | 즉시 출발: 이 시간 안에 준비된 사람끼리 함께 출발 (15) |
| `ai_window_min` | AI 결정: 이 시간 안에 끝나는 사람끼리 묶음 (60) |
| `test_minutes` | 추가 검사 종류별 소요시간(분). **가정값 — 병원·기관 인터뷰로 확인 필요** |

## 입력 (예약 1건)
```json
{"reservation_id": "r001", "user_id": "u001", "pickup_stop": "S1",
 "hospital": "원주세브란스기독병원", "date": "2026-11-20", "time": "10:30",
 "doc_type": "예약증", "prep": [], "need_companion": false,
 "stay_hours": 1.5, "confidence": 0.92, "status": "확정"}
```
영수증이 들어오면 `done_time: "HH:MM"`, 추가 검사·지연이 생기면 `extra_min`, 가는 편이 결행되면 `outbound_cancelled: true`가 추가된다 (`confirm_return`, `replan`이 넣음).

## 배차 규칙
1. `status`가 "확정"인 예약만 배차
2. 노선(서부·남부·북부)별로 따로 운행
3. 가는 편: 예약시각이 `outbound_window_min` 안인 사람끼리, 최대 15명. 먼 거점부터 태우고, 가장 이른 예약시각 − `arrival_margin_min`에 병원 도착
4. 귀가: 진료 종료 + `after_done_min` 이후 첫 `return_rounds` 회차 (결행된 회차는 건너뜀). 진료 종료 = (영수증 시각 또는 예약시각 + stay_hours) + `extra_min`
5. 차량: 시간 순서대로 비어 있는 차에 배정. 모자라면 `warnings`에 "차량 부족"

## 시뮬레이션 결과 (가짜 예약 30명 × 데이터 20세트, 실제 종료 = 예상 −20~+60분)

| 방식 | 평균 대기 | 최대 대기 | 귀가 운행 | 필요 차량(평균/최대) | 3대일 때 부족 운행 | 1대당 이송 인원 |
|---|---|---|---|---|---|---|
| 즉시 출발 | 32분 | 45분 | 19.9회 | 7.8 / 11대 | 7.7회 | 3.6명 |
| 고정 회차 (2시간) | 89분 | 145분 | 10.6회 | 4.1 / 5대 | 1.2회 | 7.0명 |
| AI 결정 (60분 묶음) | 47분 | 90분 | 12.1회 | 5.7 / 8대 | 3.4회 | 5.1명 |

대기 = 진료 끝 ~ 귀가차 출발 (수납·약국 30분 포함). 1:1 병원동행은 차량 1대가 하루 2~3명.

- 대기와 차량 수는 맞바꾸는 관계: 즉시 출발은 대기가 가장 짧지만 차가 8대 가까이 필요
- 차량 3대 조건에 가장 가까운 건 고정 회차 (평균 4.1대 필요, 하루 1.2회 부족)
- 고정 회차의 1대당 이송 인원 7.0명은 1:1 동행(2~3명)의 약 2.3~3.5배
- 한계: 즉시 출발·AI 결정은 실제 종료 시각을 미리 안다고 가정해 조금 유리하게 계산됨. 오전 진료가 몰린 가짜 데이터라 실제 수요 분포로 다시 확인 필요
- 다음 후보: 귀가 차가 마을에 내려 준 뒤 오후 진료자를 태워 오는 "순환 운행"으로 3대 부족 해소, 회차 간격(1.5시간 등) 비교
