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

## reservations — 예약 (shared/schema.json 기준, 문서 이름 = reservation_id)
※ 11/12 B의 dispatch 코드에 맞춰 수정: elder_id → user_id, reservation_id·pickup_stop·check_reasons 추가
※ 11/13 A의 read_text 연결: visit_date/visit_time → date/time, A "정상" → "확정", need_fasting·sedation·read_by 추가

| 필드 | 예시 | 설명 |
|---|---|---|
| reservation_id | "r3fa9c2d1" | 예약 번호 |
| user_id | "u001" | 예약한 어르신 |
| pickup_stop | "S1" | 탑승 거점 id (dispatch/data/stops.json) |
| hospital | "원주세브란스기독병원" | 등록 병원 (2주차: 1곳) |
| date | "2026-11-20" | 진료 날짜 (A의 visit_date) |
| time | "10:30" | 진료 시각 (A의 visit_time) |
| doc_type | "예약 문자" | 서류 종류 |
| prep | ["전날 밤 9시 이후 금식"] | 준비사항 |
| need_companion | true | 보호자 동행 필요 |
| need_fasting | true | 금식 필요 |
| sedation | true | 수면·마취 여부 (기사 안내 "거동 주의"용). 검사 이름 대신 이것만 저장 |
| stay_hours | 3.0 | 예상 체류시간 |
| confidence | 0.85 | AI 판독 신뢰도 |
| read_by | "llm" | 판독 방식: llm / rule |
| status | "확정" | 확정 / 확인 필요 / 취소 |
| check_reasons | ["신뢰도 낮음 (0.45)"] | '확인 필요'인 이유 = A의 issues + 백엔드 검사(거점, 중복) |
| checked_by, checked_at | "op001", 시간 | 운영자가 직접 확정/취소한 기록 |
| created_at | 시간 | 등록 시각 |

※ 진료과(department)·진료 이름(purpose)·서류 원문(source_text)은 저장하지 않음 (계획서 리스크 대응 항목)

## plans — 운행 계획 (B의 make_plan() 결과, 문서 이름 = 날짜)
※ 11/12 B의 make_plan() 출력에 맞춰 수정: vehicles → trips 등

| 필드 | 예시 | 설명 |
|---|---|---|
| date | "2026-11-20" | 운행 날짜 |
| status | "승인 대기" | 승인 대기 / 승인됨 |
| trips | [ ... ] | 운행 목록. 1건 = trip_id, direction(가는편/오는편), route, round(귀가 회차), vehicle(V1~V3), depart_time, arrive_time, stops[거점별 time·riders] |
| excluded | [{"reservation_id", "reason"}] | 배차에서 빠진 예약 ('확인 필요' 등) |
| fallback | [{"reservation_id", "direction", "reason"}] | 대체 수단 필요 (막차 이후, 결행) |
| warnings | ["차량 부족: ..."] | 주의 사항 |
| summary | {planned, vehicles_needed, return_wait_avg_min, ...} | 요약 숫자 |
| reservations, cancelled | [ ... ] | B가 영수증·재계획 때 다시 쓰려고 보관하는 값 (건드리지 않기) |
| history | [{"at", "message"}] | 영수증·재계획으로 바뀐 기록 |
| created_at, updated_at | 시간 | 생성·변경 시각 |
| approved_by, approved_at | "op001", 시간 | 운영자 승인 기록 |

※ trips 안쪽 형식은 dispatch/README.md 와 dispatch/output/plan_example.json 참고

## notifications — 알림·안내물 (문서 이름 = 날짜_예약번호_대상)
| 필드 | 예시 | 설명 |
|---|---|---|
| reservation_id, date | "r001", "2026-11-20" | 어느 예약 |
| target | "senior" | senior(어르신) / guardian(보호자) / driver(기사) |
| target_user_id | "u001" | 지금은 어르신 id. 보호자·기사 id는 로그인 붙일 때 채움 |
| type | "전날안내" | 전날안내 / 변경안내 (영수증·재계획으로 바뀐 사람) / 탑승알림 (기사 탑승 확인, 보호자용) |
| message | "김순자 어르신, ..." | A가 만든 안내 문구 |
| written_by | "template" | llm / template |
| file_url, voice_url | "/files/2026-11-20/r001/ticket.pdf" | 탑승권·음성 파일 주소 (백엔드 서버 폴더. Storage는 유료라 대신 사용) |
| sent | false | 발송 여부 (FCM 붙이면 true) |
| created_at | 시간 | 생성 시각 |

## trip_logs — 운행 기록 (기사 앱 탑승 확인, 문서 이름 = 날짜_운행id_예약번호)
※ 11/28 실제 구현에 맞춰 수정: 한 운행·한 승객당 문서 1개 (마지막 상태만), plan_id → date + trip_id
| 필드 | 예시 | 설명 |
|---|---|---|
| log_id | "2026-11-20_..._r001" | 문서 이름과 같음 |
| date, trip_id | "2026-11-20", plans.trips[].trip_id | 어느 운행인지 |
| reservation_id, user_id | "r001", "u001" | 누가 |
| event | "승차" | 승차 / 하차 / 미탑승 / 취소(잘못 누른 것 되돌림) |
| leg | "가는편" | 가는편 / 오는편 |
| place, vehicle | "부론면 행정복지센터 앞", "V1" | 거점, 차량 |
| time | 시간 | 버튼 누른 시각 |
| driver_id | "u010" | 기록한 기사 (로그인 토큰에서) |

※ 승차·하차를 누르면 `notifications` 에 보호자용 알림이 생김: type `탑승알림`, 문서 이름 = log_id_승차

---

# 로그인·회원가입 (11/19 추가, backend/auth.py)

## users — 사용자 (문서 이름 = uid)
| 필드 | 예시 | 설명 |
|---|---|---|
| uid | "u3fa9c2d1" | |
| name, phone, birth_date | "김말순", "01011112222", "1952-03-14" | phone = 로그인 아이디 (숫자만) |
| pw_hash | "pbkdf2$200000$..." | 비밀번호 원문은 저장 안 함 |
| roles | {"elder": "approved", "guardian": "pending"} | 역할별 상태: pending / approved / rejected. 여러 역할 가능 |
| pickup_stop, proxy_signup | "S1", true | 어르신: 탑승 거점, 가족 대리 신청 |
| relation | "자녀" | 보호자 |
| org, vehicle | "원주시 노인복지관", "V1" | 기사·운영자 (초대 코드에서 자동) |

## sessions — 로그인 토큰 (문서 이름 = 토큰의 sha256, 원문 저장 안 함)
uid, created_at, expires_at (30일)

## signup_requests — 가입·역할 추가 신청 (운영자 심사)
request_id, uid, role, type(new / add_role), summary, status(pending/approved/rejected), docs_checked(서류 대면 확인), reject_reason, reviewed_by, reviewed_at

## invite_codes — 기사·운영자 초대 코드 (문서 이름 = 코드, 7일, 1회)
code, role, org, created_by, expires_at, used_by

## link_codes — 보호자 연결 번호 (문서 이름 = 6자리, 10분, 1회)
elder_id, expires_at, used

## links — 보호자 ↔ 어르신 연결 (문서 이름 = 어르신uid_보호자uid)
elder_id, guardian_id, elder_name, guardian_name, relation, status(requested / active / ended)

## vehicle_locations — 차량 위치 (문서 이름 = 차량 V1, **차 1대당 1개만**)
vehicle, date, trip_id, leg(가는편/오는편), lat, lng, driver_id, updated_at
- 기록을 쌓지 않음: 새 위치가 오면 덮어씀. 운행 끝(DELETE) 또는 20분 동안 새 위치가 없으면 삭제

## push_tokens — 휴대폰 푸시 기기 (문서 이름 = 토큰의 sha256 앞 24자)
uid, token, platform(web/android/ios), updated_at

## users 에 추가된 칸 (기사)
location_consent(true), location_consent_at — 가입 때 '운행 중 차량 위치 수집' 동의

## reservation_photos — 어르신이 올린 예약증 사진 (문서 이름 = 예약 번호)
reservation_id, user_id, content_type("image/jpeg"), data(base64, 700KB 아래), created_at
- 운영자 확인용. 예약 취소·진료일 지남·14일이면 삭제. reservations 에 has_photo: true

## reservations 에 추가된 칸
submitted_by("family": 어르신·보호자가 넣음), seen(운영자가 [확인했어요] 누르면 true), seen_by, seen_at

## notifications type "미리알림" — 탑승 이틀 전(remind D2)·하루 전(D1), 문서 이름 {날짜}_{예약}_D2_senior
