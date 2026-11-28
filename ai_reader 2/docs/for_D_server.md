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
