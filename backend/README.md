# backend (D: 백엔드·연결)

A·B의 함수를 불러서 결과를 창고(Firestore)에 넣어 주는 통로.

```
① 예약    글자 ──▶ A read_text() ──▶ 모양 맞추기 + 검증 ──▶ reservations
② 계획    날짜 ──▶ 그날 예약 ──▶ B make_plan() ──▶ plans (승인 대기 → 승인됨)
③ 영수증  진료 끝난 시각 ──▶ B confirm_return() ──▶ plans 갱신 ──▶ 바뀐 사람 안내문 다시
④ 재계획  추가검사·지연·결행 ──▶ B replan() ──▶ plans 갱신 ──▶ 바뀐 사람 안내문 다시
⑤ 안내물  계획 ──▶ A make_guide() · make_ticket_pdf() · make_voice() ──▶ notifications, files/
```

## A 결과 → B 입력 모양 맞추기 (`service.to_reservation`)
| A `read_text()` | 창고·B | 비고 |
|---|---|---|
| `visit_date`, `visit_time` | `date`, `time` | |
| `status` "정상" | `status` "확정" | 아니면 "확인 필요" |
| `issues` | `check_reasons` | + 백엔드 검사 (거점, 중복 예약, 배차 대상 병원) |
| `source` | `read_by` | llm / rule |
| `department`, `purpose`, `source_text` | **저장 안 함** | 민감정보. 대신 `sedation`(수면·마취 여부)만 |
| (없음) | `reservation_id`, `user_id`, `pickup_stop` | 백엔드가 채움 |

## 파일
| 파일 | 내용 |
|---|---|
| `main.py` | 서버 (FastAPI). 주소 목록 |
| `service.py` | 통로 5개의 실제 동작 |
| `store.py` | 저장소. 열쇠 파일이 있으면 Firestore, 없으면 `local_data.json` |
| `access.py` | 누가 무엇을 볼 수 있는지 (주소 잠그기) |
| `files_link.py` | 탑승권·음성 파일 서명 주소 (24시간) |
| `location.py` | 차량 위치 (최근 1건만, 운행 끝나면 삭제) |
| `notify.py` | 안내문 발송: 앱 알림함 + 휴대폰 푸시(FCM) |
| `test_*.py` | 서버 없이 시험 (아래 '시험 한 번에') |
| `firestore_structure.md` | 창고 구조 |
| `requirements.txt` | 설치할 패키지 목록 |

## 윈도우 + VS Code에서 실행하기

### 1. 처음 한 번만: 설치
1. Python 3.11 이상 (python.org). 설치 첫 화면에서 **"Add python.exe to PATH" 체크**
2. VS Code 확장(Extensions)에서 **Python** (Microsoft) 설치
3. VS Code로 저장소 폴더(`My_Lab_Project`) 열기 → 위 메뉴 **Terminal → New Terminal**
   ```
   cd backend
   py -m pip install -r requirements.txt
   ```

### 2. 서버 없이 시험 (Firebase 필요 없음)
```
py test_flow.py
```
마지막에 `모두 통과 ✅` 가 나오면 성공. (음성 패키지가 없으면 "참고"가 뜨는데 괜찮음)

### 3. Firebase 연결 (열쇠 파일)
1. Firebase 콘솔 → ⚙️ **프로젝트 설정 → 서비스 계정** 탭
2. **새 비공개 키 생성** → JSON 파일 다운로드
3. 파일 이름을 `serviceAccountKey.json` 으로 바꿔서 `backend` 폴더에 넣기

⚠️ 이 파일은 Firebase 관리자 열쇠. **절대 GitHub에 올리거나 단톡에 보내지 말 것.**
`.gitignore` 에 등록돼 있어서 VS Code의 변경 목록(Source Control)에 안 보이는 게 정상.

### 4. (선택) AI 판독을 LLM으로
키가 없으면 A의 규칙 기반 판독으로 동작함. 키가 있으면 터미널에서 서버 켜기 전에:
```
$env:ANTHROPIC_API_KEY="여기에 키"
```

### 5. 서버 켜기
```
py -m uvicorn main:app --reload
```
브라우저에서 **http://127.0.0.1:8000/docs** → 주소를 눌러 **Try it out → Execute**.

추천 순서:
1. `GET /` → `"store": "firestore"` 면 Firebase 연결 성공
2. (가짜 예약 넣기 주소는 12/1 삭제. 실제 서버에는 실제 가입·예약만 들어감. 시험 데이터는 `test_*.py` 가 따로 만듦)
3. `POST /reservations/text` → 예시 문장 그대로 Execute
4. `POST /plans/{date}` → date 칸에 `2026-11-20`
5. `POST /plans/{date}/guides` → 안내 문구 만들기
6. `POST /plans/{date}/receipt` → `{"reservation_id": "r001", "done_time": "13:10"}`
7. `POST /plans/{date}/events` → `{"event": {"type": "진료지연", "minutes": 40}}`
8. `POST /plans/{date}/tickets/{reservation_id}` → 결과의 주소를 `http://127.0.0.1:8000` 뒤에 붙여 열면 탑승권
9. Firebase 콘솔 Firestore 화면에서 `reservations`, `plans`, `notifications` 확인

서버 끄기: 터미널에서 `Ctrl + C`



## A 2주차: AI 운영 매니저 · 영수증 (재서 작성, `ai_reader/docs/for_D_server.md`)
| 주소 | 하는 일 |
|---|---|
| `POST /manager` `{"request": "내일 운행 계획 만들어줘"}` | 예약 모으기 → B 배차 → A 안내문 → **승인 대기** |
| `POST /manager/{date}/approve` | 운영자 승인 → 승인 대기 안내문 발송 (`notify.py` 의 `send_notification`, 없으면 "발송 기능 없음"으로 기록) |
| `POST /manager/{date}/reject` | 반려 |
| `POST /receipts/text` `{"text", "reservation_id" 또는 "user_id"}` | 영수증 → 진료 확인 → 귀가 확정(B confirm_return) → 다음 예약 자동 등록 |

- 매니저로 만든 계획은 **`/manager/{date}/approve`** 로 승인해야 안내문이 나간다 (`/plans/{date}/approve` 는 승인 기록만)
- B 규칙: "진료 끝" 호출(영수증) **전에는 귀가 시각을 안내문에 넣지 않음**. 영수증 뒤 약속된 시각으로 다시 안내(변경안내)
- 시험: `py -3.12 test_manager.py` → `모두 통과 ✅`

## 11/28 추가: 앱 연결 마무리
| 주소 | 하는 일 | 앱 화면 |
|---|---|---|
| `POST /reservations/{id}/edit` `{"date", "time", "prep", "need_companion", "stay_hours", ...}` | '확인 필요' 예약 고친 뒤 **확정**. 거점·중복·병원 검사에 걸리면 400 | 운영자 → 확인 필요 → 수정 |
| `GET /plans/{date}` | 이제 탑승자마다 `riders[].name` 이 붙어서 나감 (창고의 계획은 그대로) | 기사·운영자 운행표 |
| `GET /drivers` (로그인 필요) | 차량별 기사 `{V1: {name, phone}}` — 승인된 기사 + 차량 고른 사람만 | 보호자 → 기사님께 전화 |
| `POST /trip-logs` `{"date", "trip_id", "reservation_id", "event": "승차"}` | 기사 탑승 확인 → `trip_logs` 저장 + 보호자 알림(`notifications`, type `탑승알림`). 되돌리기는 `"취소"` | 기사 → 승객 누르기 |
| `GET /trip-logs?date=` | 그날 탑승 기록 | 기사 화면 다시 열 때 |
| `POST /plans/{date}/events` (원래 있던 주소) | 진료 지연·추가 검사·결행 → B replan | 운영자 → "지연·추가 검사·결행 생겼어요" (새 화면) |

- 시험: `py -3.12 test_connect.py` → `모두 통과 ✅ (18개 확인)`



## 주소 잠그기 (11/30, `access.py`)
`GET /`(상태 확인)와 `/auth/login`·`/auth/signup`·`/auth/stops` 말고는 **전부 로그인 필요**.

| 역할 | 할 수 있는 것 |
|---|---|
| 운영자 | 전부 (계획 만들기·승인, 매니저, 예약 확정·수정, 안내문, 가짜 데이터) |
| 기사 | 운행 계획·예약 목록 전체(승객 명단), 탑승 기록 남기기·보기, **기사용** 안내문 |
| 어르신 | **내 예약만**: 예약 넣기, 목록, 취소, 탑승권, 영수증, 내 안내문. 운행 계획은 **내 운행만, 다른 승객 이름 가림** |
| 보호자 | 어르신 권한을 **연결된 가족 전부**에 대해 (대신 예약·영수증 넣기 가능) |
| 심사 중 / 로그인 안 함 | 403 / 401 |

- `operator_id`, `driver_id` 처럼 **보낸 값은 무시하고 로그인한 사람**으로 기록
- 예약을 넣을 때 `user_id` 를 비우면 본인, `pickup_stop` 을 비우면 가입 때 고른 곳
- 앱은 로그인하면 열쇠를 자동으로 보내서 그대로 동작. "로그인 없이 둘러보기"는 가짜 데이터라 영향 없음
- 탑승권 파일 주소(`/files/...`)도 잠금 → 아래 '파일 잠그기'
- 시험: `py -3.12 test_access.py` → `모두 통과 ✅ (35개 확인)`

### `/docs` 에서 시험할 때 (잠근 뒤부터)
1. `POST /auth/login` → 내 번호·비밀번호 → Execute → 결과의 `"token"` 값 복사 (따옴표 빼고)
2. 화면 오른쪽 위 **Authorize** 🔒 → 칸에 토큰 붙여넣기 → **Authorize** → Close
3. 이제 다른 주소들을 누르면 그 사람 권한으로 실행됨 (운영자로 로그인하면 전부 가능)

## 사진 판독 · 안내문 발송 (11/28, A 요청)
| 주소 / 파일 | 하는 일 |
|---|---|
| `POST /reservations/photo` (form: `file`, `user_id`, `pickup_stop`) | 예약 문자·안내지 사진 → A `image_to_text` → 글자 판독 → 저장 |
| `POST /receipts/photo` (form: `file`, `reservation_id` 또는 `user_id`, `done_time`) | 영수증 사진 → 진료 확인 → 귀가 확정 → 다음 예약 등록 |
| `notify.py` `send_notification(note)` | 매니저 승인 때 안내문 발송 (앱 알림함) |

- 사진은 **`ANTHROPIC_API_KEY` 가 있어야** 동작. 없으면 422 + "사진 판독이 아직 켜져 있지 않아요. \"글자로 입력\"을 써 주세요." (앱은 그대로 보여 주기)
- 사진 업로드에 `python-multipart` 필요 (`requirements.txt` 에 추가됨 → `py -3.12 -m pip install -r requirements.txt` 다시)
- 발송 대상: 어르신 본인 / **연결이 활성인 보호자** / **그 차량을 맡은 기사 계정**. 받을 사람이 없으면 `실패` + 이유 (예: "연결된 보호자가 없어요 (운영센터에서 전화로 안내해 주세요)")
- 앱 보호자 알림 목록은 `send_status` 가 "보냄"이거나 없는 것(탑승알림·변경안내)만 보여 줌 → **승인 전 안내문이 미리 보이지 않음**
- 휴대폰 푸시(FCM)도 같이 보냄 → 아래 '휴대폰 푸시'. 문자(SMS)는 없음
- 시험: `py -3.12 test_notify.py` → `모두 통과 ✅`

## 로그인·회원가입 (`auth.py`, `auth_routes.py`)
| 누가 | 가입 | 승인 |
|---|---|---|
| 어르신 | 만 65세 이상, 탑승 거점, 비밀번호 숫자 6자리. 가족 대리 신청 가능 | 운영자 (신분증 대면 확인) |
| 보호자 | 관계 선택. 만 65세 이상이면 어르신 이용 추가 안내 | 운영자 (가족관계증명서 대면 확인) |
| 기사 · 운영자 | 운영자가 만든 초대 코드 | 운영자 |
| 첫 운영자 | `py -3.12 create_operator.py` | 바로 승인 |

- 한 사람이 역할 여러 개 가능 (보호자 → 어르신 이용 추가 신청)
- 보호자 연결: 어르신 6자리 번호(10분) → 보호자 입력 → 어르신 [예]
- 서류 사진은 저장하지 않음 (Storage 유료) → 운영자가 대면 확인 후 체크해야 승인 가능
- 로그인한 요청은 `Authorization: Bearer <토큰>` (앱은 `api.dart` 가 자동). `/docs` 에서는 오른쪽 위 **Authorize**
- 시험: `py -3.12 test_auth.py` → `모두 통과 ✅ (36개 확인)`
- 기사는 가입할 때 **운행 중 차량 위치 수집 동의**가 필수 (`location_consent: true`)

## 파일 잠그기 · 차량 위치 · 휴대폰 푸시 (11/30)

### 파일 잠그기 (`files_link.py`)
- 앱이 탑승권을 **브라우저 새 탭**으로 열어서 로그인 열쇠를 못 보냄 → 서버가 권한 확인 뒤 **24시간짜리 서명 주소**를 줌
  `/files/2026-11-30/r001/ticket.pdf?exp=…&sig=…`
- 서명이 없거나, 주소를 바꾸거나, 24시간이 지나면 403. 앱에서 다시 누르면 새 주소가 나옴 (앱 수정 필요 없음)
- 열 수 있는 파일 이름은 `ticket.pdf`, `ticket.html`, `voice.mp3` 만
- 서명용 비밀값: 환경변수 `HANGEOREUM_FILE_SECRET`, 없으면 `backend/.file_secret` 자동 생성 (GitHub 에 안 올라감)

### 차량 위치 (`location.py`)
| 주소 | 누가 | 하는 일 |
|---|---|---|
| `POST /vehicles/{차량}/location` `{"date", "trip_id", "lat", "lng"}` | **그 차 기사** | 지금 위치 1건 저장 (앞의 것 덮어씀) |
| `DELETE /vehicles/{차량}/location` | 그 차 기사 · 운영자 | **운행 끝** → 위치 지움 |
| `GET /locations/my-elder` | **보호자** | 연결된 어르신이 **지금 그 차에 타 있으면** 차 위치, 아니면 "지금은 탑승 중이 아니에요" |

개인정보 규칙
- 운행 중에만 받음: **오늘 · 승인된 계획 · 그 차의 운행 · 그 차 기사 본인 · 위치 동의한 기사**
- 기록을 쌓지 않음: `vehicle_locations/{차량}` 문서 **1개**만 계속 덮어씀
- 운행 끝(DELETE)에 지움. 깜빡해도 **20분** 새 위치가 없으면 볼 때 지움
- 보호자는 어르신의 오늘 마지막 탑승 기록(`trip_logs`)이 **그 운행의 '승차'** 일 때만 봄. 내리시면(하차) 안 보임
- 위도·경도는 우리나라 범위만 받음 (뒤바뀐 값 막기)

앱(C)에서 할 것: 기사 화면에서 운행 시작하면 1분마다 `POST`, [운행 끝]에 `DELETE` · 보호자 화면에서 `GET` 해서 지도에 표시.
가입 화면 기사 위치 동의 체크는 넣어 둠 (`signup_form_screen.dart`).

### 휴대폰 푸시 (`notify.py`)
| 주소 | 하는 일 |
|---|---|
| `POST /push-tokens` `{"token", "platform": "web"}` | 앱: 로그인 뒤 이 기기로 푸시 받기 등록 |
| `DELETE /push-tokens` `{"token"}` | 앱: 로그아웃할 때 끄기 |

- 매니저 승인 안내문(`send_notification`)과 **탑승 알림(승차·하차)** 을 등록된 기기로 푸시
- **Firebase 열쇠로 켰을 때만** 실제 발송 (연습 모드는 건너뜀). 푸시가 실패해도 앱 알림함 발송은 성공으로 기록
- 앱을 지운 기기 토큰은 FCM 이 알려 주면 바로 지움
- 앱(C)에서 할 것: `firebase_messaging` 패키지로 토큰 받기 → `POST /push-tokens`. 웹은 Firebase 콘솔 → 프로젝트 설정 → 클라우드 메시징 → **웹 푸시 인증서(VAPID 키)** 필요
- 1건 시험: 보호자 계정으로 앱에서 알림 허락 → 기사 계정으로 그 어르신 [승차] → 보호자 휴대폰(또는 브라우저)에 "…타셨어요" 알림

## A 기능 연결 (12/2): 다음 예약 요청 카드 · 남용 방지 ③

| 주소 | 누가 | 하는 일 |
|---|---|---|
| `POST /reservations/{예약}/next-visit-card` | 본인·가족·운영자 | 병원 접수창구용 **다음 예약 요청 카드** (A `card.py`). 이름은 가려서(김*자), 24시간 서명 주소 |
| `GET /receipt-flags` | 운영자 | '이용 제한 검토' 표시된 어르신 목록 |
| `GET /users/{uid}/receipt-check` | 운영자 | 영수증 불일치 기록 보기 |
| `POST /users/{uid}/receipt-check/clear` `{"note": "..."}` | 운영자 | 사정을 확인하고 표시 풀기 (푼 사람 = 로그인한 운영자) |

- 남용 방지 ③ (A `abuse.py`): 영수증은 또렷한데 병원·날짜가 예약과 60일 안에 3번 안 맞으면 '이용 제한 검토'
- 표시된 어르신이 **직접 넣은 예약**도 "확인 필요" → 운영자가 보고 확정. 병원 이용을 자동으로 막지는 않음
- 운영자가 예약을 고쳐 확정하는 것은 막지 않음
- 보호자 안내문에 "어르신이 차에 타시면 한걸음 앱에서 셔틀 위치를 볼 수 있어요." 한 줄 (A `guide.py`)
- 앱(C)에서 할 것: 어르신·보호자 탑승권 화면에 [다음 예약 카드] 버튼, 운영자 화면에 표시 목록·풀기

## 사진 판독 (API 없이, 12/2)

`/reservations/photo`, `/receipts/photo` 는 이제 **API 키가 없으면 무료 OCR(Tesseract)** 로 읽어요 (A `ocr.py` → `local_ocr.py`).
- 키가 있으면 AI(LLM) 판독, 없으면 OCR. 결과에 `read_by: "llm" | "ocr"`
- OCR 이 **자신 없게 읽은 숫자**(자신감 70점 미만)가 있으면 예약을 **'확인 필요'** 로 → 운영자가 보고 확정
  (영수증 사진이면 자동 등록된 다음 예약도 '확인 필요')
- 정확도 (`ai_reader/tests/run_photo_eval.py`, A 시험 서류 52장을 사진으로 만들어 측정):
  깨끗한 사진 98%, 휴대폰 사진(기울기·그림자·흐림) 93%, **틀린 값으로 바로 확정 0건**
- 노트북에서 쓰려면: [UB-Mannheim Tesseract 설치 파일](https://github.com/UB-Mannheim/tesseract/wiki) →
  설치 중 **Additional language data → Korean** 체크 → 기본 위치(`C:\Program Files\Tesseract-OCR`) 그대로.
  그다음 `py -3.12 -m pip install -r requirements.txt` (opencv 추가됨)
- 배포 서버: Docker 방식으로 바꿔야 함 → `docs/배포_안내.md` '사진 판독 켜기'

## 어르신이 올린 예약 → 운영자 알림 · 사진 · 접수 목록 · 미리 알림 (12/7)

**새 접수 알림 (사진 같이)**
- 어르신·보호자가 글자·사진으로 넣은 예약: **잘 읽히면 그대로 확정**(배차에 들어감), 애매하면 '확인 필요'
- 그리고 **운영자에게 알림**: 앱 할 일 "새로 접수된 예약 n건" + 운영자 휴대폰 푸시 "새 예약 접수: 김영감 님 2026-12-08 10:00 (사진 있음)"
- `GET /reservations/new` (운영자): 아직 안 본 새 접수 + 이름 + `photo_url` · `POST /reservations/{예약}/seen` [확인했어요]
- **예약증 사진**: `reservation_photos/{예약}` 에 긴 변 1600px JPEG(700KB 아래). `GET /photos/{예약}?exp=…&sig=…` (1시간 서명)
  - **예약 취소·진료일 지남·14일**이면 삭제 (진료 정보가 담긴 민감한 사진). 어르신 본인 목록에는 사진 주소 안 줌

**접수 목록 (운영 계획 승인 뒤)**
- `GET /reservations/{날짜}/received` 에 `photo_url`, `after_approval`(승인 뒤에 들어온 예약 → 계획 다시 짜기 필요)
- 앱: 계획을 승인하면 운행 계획 아래 '접수 목록' 카드 (배차/빠짐/승인 뒤 접수/사진 버튼)

**탑승 이틀 전·하루 전 미리 알림 (어르신·보호자)** — `reminders.py`
- 모레·내일 '확정' 예약 → 어르신 + 연결된 보호자에게 앱 알림함 + 휴대폰 푸시 (type `미리알림`)
- 계획이 승인돼 있으면 "오전 8:32에 문막읍 행정복지센터 앞에서 셔틀을 타세요", 아니면 "차 시간은 정해지면 알려 드려요". 하루 전에는 준비물·보호자 동행도
- 한 번씩만 (notifications/{날짜}_{예약}_D2_senior …). 한국 09~20시에만
- 언제 보내나: 서버에 요청이 오면 30분에 한 번 자동 확인 + `POST /reminders/run`(운영자) + `GET /reminders/run?key=…`(외부 예약 실행, 환경변수 `REMINDER_KEY`)
- 무료 서버는 잠들어서, **매일 아침 한 번 깨우는 예약 실행**을 걸어 두면 확실 → `docs/배포_안내.md` '미리 알림'

### 시험 한 번에 (backend 폴더에서)
```
py -3.12 test_auth.py
py -3.12 test_flow.py
py -3.12 test_connect.py
py -3.12 test_manager.py
py -3.12 test_notify.py
py -3.12 test_access.py
py -3.12 test_d_final.py
py -3.12 test_a_connect.py
py -3.12 test_photo_ocr.py
py -3.12 test_review_photo.py
py -3.12 test_reset.py
```
모두 `모두 통과 ✅` 이면 성공. 배포는 `../docs/배포_안내.md`.

## 정해야 할 것 / 다음 할 일
- [x] FCM 서버 쪽 (`/push-tokens`, 승인 안내문·탑승 알림 푸시) → [ ] 앱 쪽 토큰 등록(C) 후 1건 실제 발송
- [x] 앱에서 `user_id`·`pickup_stop` 을 `Session.uid`·`Session.pickupStop` 으로 보내기
- [ ] 사진 예약 주소 (`POST /reservations/photo`): A의 `read_document` 가 아직 가짜 결과만 줌 → A의 OCR 붙으면 연결
- [x] 기존 주소에 역할 확인 붙이기 (`access.py`)
- [x] 탑승권·음성 저장 위치: **서버 폴더 유지** (Storage 유료 안 씀). 누를 때마다 다시 만들어서 서버가 재시작돼도 문제 없음
- [x] 차량 위치 주소 + 개인정보 규칙 + 기사 위치 동의
- [ ] 서버 배포 (`docs/배포_안내.md`)
- [ ] 재승인 여부 (제안: 결행·차량 변경처럼 **차가 바뀌는 재계획만** 운영자 재승인, 지연·영수증 귀가 확정은 지금처럼 바로 반영 + history 기록) → 팀 결정

### 운영자 '접수 목록' 탭 (12/7, 달력)
- `GET /reservations/pending` (운영자): **배차가 아직 확정되지 않은** 예약만. 취소·지난 진료·승인된 '가는편' 운행에 탄 예약은 빠짐
  - `stage`: `계획 전` (그날 계획 없음) / `승인 전` (계획에 있는데 그 운행이 아직 승인 안 됨) / `배차 빠짐` (승인된 계획에 없음)
  - 줄마다 이름·올린 사람(`submitted_by`)·사진 주소(`photo_url`)
- 앱: 운영자 탭 줄 두 번째 [접수 목록] → 달력(늘 보임, 날짜 칸에 남은 건수) + 고른 날 목록 (`operator_received_calendar.dart`)
