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

## 정해야 할 것 / 다음 할 일
- [ ] FCM 알림 1건 테스트 (`notifications` 의 `sent`)
- [ ] 로그인 붙이면 `user_id`·`pickup_stop`·보호자/기사 id 를 로그인 정보에서 가져오기
- [ ] 탑승권·음성은 지금 서버 폴더(`backend/files/`)에 저장. 배포할 때 Storage(유료) 쓸지 결정
- [ ] 영수증·재계획 후 운행 계획을 운영자가 다시 승인해야 하는지 (지금은 승인 상태 유지 + history 기록)
