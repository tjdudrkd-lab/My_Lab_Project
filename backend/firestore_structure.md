# Firestore 구조 (초안)

## users — 사용자
| 필드 | 예시 | 설명 |
|---|---|---|
| role | "elder" | elder(어르신) / guardian(보호자) / driver(기사) / operator(운영자) |
| name | "김순자" | 가짜 이름만 |
| phone | "010-0000-0000" | 가짜 번호만 |
| village_stop | "마을회관A" | 탑승 거점 (어르신만) |
| linked_elder_id | "user_001" | 보호자가 연결된 어르신 (보호자만) |
| registered | true | 사전 등록 확인 여부 |
| created_at | 시간 | 가입 시각 |

## reservations — 예약 (shared/schema.json 기준)
| 필드 | 예시 | 설명 |
|---|---|---|
| elder_id | "user_001" | 예약한 어르신 |
| hospital | "강릉아산병원" | 등록 병원 4곳 중 하나 |
| date | "2026-11-20" | 진료 날짜 |
| time | "10:30" | 진료 시각 |
| doc_type | "예약증" | 서류 종류 |
| prep | ["전날 밤 9시 이후 금식"] | 준비사항 |
| need_companion | true | 보호자 동행 필요 |
| stay_hours | 2.5 | 예상 체류시간 |
| confidence | 0.92 | AI 판독 신뢰도 |
| status | "확정" | 확정 / 확인 필요 / 취소 |
| created_at | 시간 | 등록 시각 |

※ 진료과 등 민감정보와 서류 원문은 저장하지 않음 (계획서 리스크 대응 항목)

## plans — 운행 계획 (B의 make_plan() 결과)
| 필드 | 예시 | 설명 |
|---|---|---|
| date | "2026-11-20" | 운행 날짜 |
| vehicles | [ ... ] | 차량별 승차 순서·출발 시각·귀가 회차 |
| status | "승인 대기" | 승인 대기 / 승인됨 |
| created_at | 시간 | 생성 시각 |

※ vehicles 안쪽 형식은 B와 11/11 회의에서 확정

## notifications — 알림·안내물
| 필드 | 예시 | 설명 |
|---|---|---|
| target_user_id | "user_002" | 받는 사람 |
| type | "전날안내" | 전날안내 / 탑승 / 귀가 |
| message | "내일 아침 8시에..." | A가 만든 안내 문구 |
| file_url | "" | 탑승권 PDF·음성 파일 주소 |
| sent | false | 발송 여부 |
| created_at | 시간 | 생성 시각 |

## trip_logs — 운행 기록 (기사 앱 승차/하차 버튼)
| 필드 | 예시 | 설명 |
|---|---|---|
| plan_id | "2026-11-20_1호차" | 어느 운행인지 |
| elder_id | "user_001" | 누가 |
| event | "승차" | 승차 / 하차 / 미탑승 |
| leg | "가는편" | 가는편 / 오는편 |
| place | "마을회관A" | 거점 또는 병원 |
| time | 시간 | 버튼 누른 시각 |
| driver_id | "user_010" | 기록한 기사 |
