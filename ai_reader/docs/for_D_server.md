# D에게 전달: 서버 주소 추가 코드 (선택)

A의 2주차 기능을 앱(운영자 화면 등)에서 부르려면 D의 `backend/main.py` 맨 끝에 아래 코드를 붙이면 돼요.
A는 D 파일을 직접 고치지 않았어요. 넣을지, 주소 이름을 바꿀지는 D가 정해 주세요.

| 주소 | 하는 일 |
|---|---|
| `POST /manager` `{"request": "내일 운행 계획 만들어줘"}` | AI 운영 매니저: 예약 모으기 → B 배차 → A 안내문 → 승인 대기 |
| `POST /manager/{date}/approve` · `/reject` | 승인(→ 발송) / 반려 |
| `POST /receipts/text` `{"text", "reservation_id" 또는 "user_id"}` | 영수증 글자 → 진료 확인 → 귀가 확정(③) → 다음 예약 자동 등록 |

승인할 때 `backend/notify.py`의 `send_notification(note) -> {"ok": bool, "detail": str}`가 있으면 그걸로 발송해요.
없으면 승인만 기록해요 (`send_status: "승인됨-발송 기능 없음"`).

```python
# ---------- A 2주차: AI 운영 매니저 · 영수증 판독 ----------
# (A가 추가. service를 import한 뒤라 ai_reader 경로가 잡혀 있음)
from ai_reader import after_visit, run_manager  # noqa: E402
from ai_reader.manager import approve as manager_approve, reject as manager_reject  # noqa: E402


class ManagerIn(BaseModel):
    request: str

    model_config = {"json_schema_extra": {"examples": [{"request": "내일 운행 계획 만들어줘"}]}}


class ReceiptTextIn(BaseModel):
    text: str
    reservation_id: str | None = None
    user_id: str | None = None
    done_time: str | None = None   # 영수증에 수납 시각이 없을 때 (사진 올린 시각 등)

    model_config = {"json_schema_extra": {"examples": [{
        "text": "원주세브란스기독병원 진료비 영수증\n진료일자 2026-11-20 소화기내과\n수납일시 2026-11-20 13:42\n"
                "다음 진료 예약: 2026-12-03(목) 오전 10:30",
        "user_id": "u_test",
    }]}}


@app.post("/manager", summary="A: AI 운영 매니저 - 요청 한 줄로 계획·안내문을 승인 대기로")
def manager(body: ManagerIn):
    r = run_manager(body.request)
    r.pop("log", None)
    return r


@app.post("/manager/{date}/approve", summary="A: 매니저 계획 승인 → 승인 대기 안내 발송")
def manager_approve_api(date: str, operator_id: str = "operator"):
    try:
        return manager_approve(date, operator_id)
    except (LookupError, ValueError) as e:
        _not_found(e)


@app.post("/manager/{date}/reject", summary="A: 매니저 계획 반려")
def manager_reject_api(date: str, reason: str = "", operator_id: str = "operator"):
    try:
        return manager_reject(date, reason, operator_id)
    except LookupError as e:
        _not_found(e)


@app.post("/receipts/text", summary="A: 영수증 글자 → 진료 확인 → 귀가 확정 → 다음 예약 자동 등록")
def receipt_text(body: ReceiptTextIn):
    return after_visit(body.text, reservation_id=body.reservation_id, user_id=body.user_id,
                       done_time=body.done_time)
```

---

## 추가 (2026-11-28): 사진 판독 주소

C 앱이 사진을 보낼 수 있게 하는 주소예요. A의 `image_to_text()`가 사진 속 글자를 옮겨 적고,
그 글자를 지금 쓰는 글자 판독 흐름(`add_reservation_from_text`, `after_visit`)에 그대로 넣어요.

- **LLM 키(`ANTHROPIC_API_KEY`)가 있어야 동작**해요. 없으면 422와 함께 `"사진 판독이 아직 켜져 있지 않아요. \"글자로 입력\"을 써 주세요."`를 돌려줘요. C 앱은 이 메시지를 그대로 보여 주면 돼요.
- FastAPI 파일 업로드에 **`python-multipart`** 가 필요해요 → `requirements.txt`에 한 줄 추가.
- C 앱에서는 사진을 긴 변 1600px 정도로 줄여 JPG로 보내 주세요 (5MB 한도, 아이폰 HEIC는 못 읽음).

```python
# ---------- A: 사진 판독 (LLM 키가 있을 때만 동작) ----------
from fastapi import File, Form, UploadFile  # noqa: E402
from ai_reader import PhotoReadingUnavailable, image_to_text  # noqa: E402


@app.post("/reservations/photo", summary="① 예약 문자·안내지 사진 → 글자 → 판독 → 저장")
async def add_by_photo(file: UploadFile = File(...), user_id: str = Form(...), pickup_stop: str = Form("S1")):
    try:
        text = image_to_text(await file.read())
    except PhotoReadingUnavailable as e:
        raise HTTPException(422, str(e))
    return service.add_reservation_from_text(text, user_id, pickup_stop)


@app.post("/receipts/photo", summary="A: 영수증 사진 → 진료 확인 → 귀가 확정 → 다음 예약 자동 등록")
async def receipt_photo(file: UploadFile = File(...), user_id: str | None = Form(None),
                        reservation_id: str | None = Form(None), done_time: str | None = Form(None)):
    try:
        text = image_to_text(await file.read())
    except PhotoReadingUnavailable as e:
        raise HTTPException(422, str(e))
    return after_visit(text, reservation_id=reservation_id, user_id=user_id, done_time=done_time)
```

---

## 추가 (2026-12-02): 남용 방지 ③ — 영수증 불일치 반복

A가 하는 일 (이미 들어 있음): `after_visit()`이 영수증을 확인할 때, 영수증은 또렷한데 병원·날짜가 예약과 안 맞으면
`users/{uid}.receipt_checks`에 기록해요. 60일 안에 3번이면 `users/{uid}.receipt_flag`를 붙여요
(`{"status": "이용 제한 검토", "count", "since", "reasons", "at"}`). A가 자동 등록하는 다음 예약은 이 표시가 있으면 "확인 필요"가 돼요.

D에 부탁 (선택): 어르신이 직접 넣는 예약도 같은 규칙을 따르게, 그리고 운영자가 보고 풀 수 있게.

**1) `service.add_reservation_from_text` 안, `check_reasons`를 정한 바로 뒤에 2줄**
```python
    flag = (store.get("users", user_id) or {}).get("receipt_flag")
    if flag:
        r["check_reasons"].append(f"영수증 불일치 반복({flag.get('count')}회): 운영자 확인 후 확정")
```
(그 뒤에 status를 정하는 줄이 있으면 "확인 필요"가 돼요. 병원 이용을 막지는 않고 운영자가 보고 확정해요.)

**2) `main.py`에 운영자용 주소 2개**
```python
from ai_reader.abuse import abuse_status, clear_flag  # noqa: E402


@app.get("/users/{user_id}/receipt-check", summary="A: 영수증 불일치 기록·이용 제한 검토 표시 보기 (운영자)")
def receipt_check(user_id: str):
    return abuse_status(user_id)


@app.post("/users/{user_id}/receipt-check/clear", summary="A: 운영자가 사정을 확인하고 표시 풀기")
def receipt_check_clear(user_id: str, note: str = "", operator_id: str = "operator"):
    try:
        return clear_flag(user_id, operator_id, note)
    except LookupError as e:
        _not_found(e)
```
역할 확인(운영자만)은 D가 쓰는 방식대로 붙여 주세요.

---

## 추가 (2026-12-07): 서버에서 탑승권·다음 예약 요청서 PDF 만들기 — **D가 할 일 없음**

**원인**: `backend/Dockerfile`에 브라우저가 없어 HTML → PDF 변환이 안 됐어요. 그래서 서버가 `.html`을 돌려주고,
휴대폰에서 열면 종이 크기(A5)로 고정된 페이지라 잘려 보였어요.

**A가 고친 것 (A 파일만, D 코드·Dockerfile 그대로)**
- A 코드가 **PDF를 직접 그려요** (`ai_reader/pdf_draw.py`, 파이썬 기본 기능만, 추가 설치 없음).
  한글 글꼴을 A 폴더 안에 넣어 두어서(`ai_reader/ai_reader/fonts/`, Noto Sans CJK KR의 한글 부분, OFL),
  서버든 노트북이든 컴퓨터에 한글 글꼴이 없어도 똑같이 나와요. 모양은 HTML 탑승권·요청서와 같아요.
  (예전 방식인 브라우저 변환은 한글 글꼴이 없는 컴퓨터에서 한글이 통째로 빠지는 일이 있어 이제 쓰지 않아요.)
- 그래서 `make_ticket_pdf()` / `make_next_visit_card()`가 서버에서도 `ticket.pdf` / `card.pdf`를 돌려줘요.
  `service.py`는 바꿀 것 없이 주소가 `.pdf`로 나가요 (백엔드 테스트 15개도 그대로 통과).
- 파일은 30KB 안팎, 한 장 만드는 데 0.1초 정도. 크롬·안드로이드(pdfium)와 다른 PDF 보기 프로그램에서 확인했어요.
- 한글 글꼴마저 없는 컴퓨터에서는 예전처럼 RuntimeError + `.html`만 남아요 (지금 service.py의 대비 코드 그대로 동작).
- HTML에도 휴대폰 화면 맞춤 설정을 넣어 뒀어요 (혹시 HTML로 열릴 때).

**선택 사항**
- `chromium` 설치는 **필요 없어요** (예전에 부탁했던 것 취소). 이미지가 커지고 메모리도 많이 써서 안 넣는 게 나아요.
- 환경변수는 따로 넣을 것 없어요. (`AI_PDF_ENGINE=browser`는 HTML 디자인을 고칠 때 비교용으로만)
- 확인: 배포 뒤 탑승권 주소가 `.pdf`로 끝나면 성공이에요.
