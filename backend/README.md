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
| `test_flow.py` | 서버 없이 ①~⑤를 한 번에 시험 |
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
2. `POST /reservations/fake` → B의 가짜 예약 30명 + 가짜 이름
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
- 탑승권 파일 주소(`/files/...`)는 아직 열려 있음 (예약 번호가 무작위라 추측은 어려움). 배포 전 검토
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
- 휴대폰 푸시(FCM)·문자는 아직 없음. 붙일 때 `send_notification` 안에서 recipients 에게 보내면 됨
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
- 시험: `py -3.12 test_auth.py` → `모두 통과 ✅ (32개 확인)`
- ⚠️ 아직 기존 예약·계획 주소(`/reservations`, `/plans`)는 로그인 없이 열려 있음 → 앱 연결이 끝나면 역할 확인을 붙일 것

## 정해야 할 것 / 다음 할 일
- [ ] FCM 알림 1건 테스트 (`notifications` 의 `sent`)
- [x] 앱에서 `user_id`·`pickup_stop` 을 `Session.uid`·`Session.pickupStop` 으로 보내기
- [ ] 사진 예약 주소 (`POST /reservations/photo`): A의 `read_document` 가 아직 가짜 결과만 줌 → A의 OCR 붙으면 연결
- [ ] 기존 주소에 역할 확인 붙이기 (어르신은 자기 예약만, 운영자만 승인 등)
- [ ] 탑승권·음성은 지금 서버 폴더(`backend/files/`)에 저장. 배포할 때 Storage(유료) 쓸지 결정
- [ ] 영수증·재계획 후 운행 계획을 운영자가 다시 승인해야 하는지 (지금은 승인 상태 유지 + history 기록)
