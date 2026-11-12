"""한걸음 백엔드 서버 (FastAPI).

실행 (backend 폴더에서):  uvicorn main:app --reload
테스트 화면:               http://127.0.0.1:8000/docs
"""
import sys
from pathlib import Path

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel

import service
from store import get_store

app = FastAPI(title="한걸음 백엔드", description="글자 입력 → AI 판독 → 저장 → 운행 계획")

# C의 Flutter 웹 앱이 이 서버를 부를 수 있게 허용 (개발용)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])


class TextIn(BaseModel):
    text: str
    user_id: str = "u_test"
    pickup_stop: str = "S1"

    model_config = {
        "json_schema_extra": {
            "examples": [{
                "text": "11월 20일 10시 30분 강릉아산병원 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식",
                "user_id": "u_test",
                "pickup_stop": "S1",
            }]
        }
    }


@app.get("/", summary="서버 상태 확인")
def home():
    return {"ok": True, "store": get_store().kind}


# ---------- 예약 ----------
@app.post("/reservations/text", summary="① 글자로 예약 등록 (판독 → 저장)")
def add_by_text(body: TextIn):
    return service.add_reservation_from_text(body.text, body.user_id, body.pickup_stop)


@app.get("/reservations", summary="예약 목록 보기 (날짜·상태로 거르기)")
def list_reservations(date: str | None = None, status: str | None = None):
    return service.list_reservations(date=date, status=status)


@app.post("/reservations/fake", summary="테스트용: B의 가짜 예약 30명 넣기")
def add_fake(n: int = 30):
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "dispatch"))
    from fake_data import make_fake_reservations

    return {"added": service.add_reservations(make_fake_reservations(n))}


# ---------- 운행 계획 ----------
@app.post("/plans/{date}", summary="② 그날 운행 계획 만들기 (B의 make_plan)")
def create_plan(date: str):
    return service.create_plan(date)


@app.get("/plans/{date}", summary="운행 계획 보기")
def get_plan(date: str):
    plan = service.get_plan(date)
    if plan is None:
        raise HTTPException(404, "그 날짜의 운행 계획이 없어요. 먼저 POST /plans/{date} 를 실행하세요.")
    return plan


@app.post("/plans/{date}/approve", summary="운영자 승인")
def approve_plan(date: str, operator_id: str = "operator"):
    plan = service.approve_plan(date, operator_id)
    if plan is None:
        raise HTTPException(404, "그 날짜의 운행 계획이 없어요.")
    return plan
