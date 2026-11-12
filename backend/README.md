# backend (D: 백엔드·연결)

A·B의 함수를 불러서 결과를 창고(Firestore)에 넣어 주는 통로.

```
글자 입력 ──▶ read_text() (A, 지금은 임시) ──▶ 검증 ──▶ reservations 저장
날짜 입력 ──▶ 그날 예약 꺼내기 ──▶ make_plan() (B) ──▶ plans 저장 (승인 대기)
```

## 파일
| 파일 | 내용 |
|---|---|
| `main.py` | 서버 (FastAPI). 주소 목록 |
| `service.py` | 통로 2개의 실제 동작. **A 함수로 바꿀 곳: `READ_TEXT` 한 줄** |
| `store.py` | 저장소. 열쇠 파일이 있으면 Firestore, 없으면 `local_data.json` |
| `fake_ai_reader.py` | A의 `read_text()` 완성 전까지 쓰는 임시 판독기 (규칙 기반, LLM 없음) |
| `test_flow.py` | 서버 없이 통로 2개를 한 번에 시험 |
| `firestore_structure.md` | 창고 구조 |
| `requirements.txt` | 설치할 패키지 목록 |

## 검증 규칙 (하나라도 걸리면 `확인 필요` → 배차에서 빠지고 운영자 확인)
- 등록 병원 4곳이 아님 / 날짜·시간을 못 읽음 / 이미 지난 날짜
- 등록되지 않은 탑승 거점
- AI 신뢰도 0.8 미만
- 같은 사람이 같은 날 같은 병원에 중복 예약

## 윈도우에서 실행하기

### 1. 처음 한 번만: 설치
1. Python 3.11 이상 설치 (python.org). 설치 첫 화면에서 **"Add python.exe to PATH" 체크**
2. VS Code로 저장소 폴더(`My_Lab_Project`) 열기
3. VS Code 위 메뉴 **Terminal → New Terminal** 에서:
   ```
   cd backend
   py -m pip install -r requirements.txt
   ```

### 2. 서버 없이 시험 (Firebase 필요 없음)
```
py test_flow.py
```
마지막에 `모두 통과 ✅` 가 나오면 성공.

### 3. Firebase 연결 (열쇠 파일)
1. Firebase 콘솔 → ⚙️ **프로젝트 설정 → 서비스 계정** 탭
2. **새 비공개 키 생성** → JSON 파일 다운로드
3. 파일 이름을 `serviceAccountKey.json` 으로 바꿔서 `backend` 폴더에 넣기

⚠️ 이 파일은 Firebase 관리자 열쇠. **절대 GitHub에 올리거나 단톡에 보내지 말 것.**
`.gitignore` 에 이미 등록돼 있어서 GitHub Desktop 에서 안 보이는 게 정상.
열쇠 파일이 없으면 Firestore 대신 `local_data.json` 에 저장된다.

### 4. 서버 켜기
```
py -m uvicorn main:app --reload
```
브라우저에서 **http://127.0.0.1:8000/docs** 열기 → 각 주소를 눌러 **Try it out → Execute** 로 시험.

추천 순서:
1. `GET /` → `"store": "firestore"` 면 Firebase 연결 성공
2. `POST /reservations/fake` → B의 가짜 예약 30명 넣기
3. `POST /reservations/text` → 예시 문장 그대로 Execute
4. `POST /plans/{date}` → date 칸에 `2026-11-20`
5. Firebase 콘솔 Firestore 화면에서 `reservations`, `plans` 가 생겼는지 확인

서버 끄기: 터미널에서 `Ctrl + C`

## 다음에 할 일
- [ ] A의 `read_text()` 완성되면 `service.py` 의 `READ_TEXT` 교체
- [ ] A 안내물(PDF·음성) 저장 위치
- [ ] FCM 알림 1건 테스트
- [ ] 로그인 붙이면 `user_id`·`pickup_stop` 을 로그인 정보에서 가져오기
