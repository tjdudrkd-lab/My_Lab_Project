"""사진 판독 (API 없이, 무료 OCR) 서버 시험.

실행 (backend 폴더에서):  py -3.12 test_photo_ocr.py
tesseract(한국어)가 없는 컴퓨터에서는 '건너뜀'만 찍고 끝나요.
사진: ai_reader/tests/photos/ (시험용 가짜 서류. 실제 사람·서류 아님)
"""
import asyncio
import os
from datetime import date
from pathlib import Path

os.environ.pop("ANTHROPIC_API_KEY", None)

import _fake_fastapi  # noqa: F401,E402
import store  # noqa: E402

store._store = store.LocalStore(store.BACKEND_DIR / "test_photo_ocr_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import main  # noqa: E402
from ai_reader.local_ocr import ocr_available  # noqa: E402

PHOTOS = Path(__file__).resolve().parent.parent / "ai_reader" / "tests" / "photos"
TODAY = date(2026, 12, 2)
ok = 0


class Upload:  # FastAPI UploadFile 흉내
    def __init__(self, path):
        self.data = Path(path).read_bytes()

    async def read(self):
        return self.data


def check(c, m):
    global ok
    assert c, m
    print("  ✓", m)
    ok += 1


if not ocr_available():
    print("건너뜀: 이 컴퓨터에 tesseract(한국어)가 없어요 (README '사진 판독 (API 없이)')")
    raise SystemExit(0)

S = store.get_store()
OP = S.get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
e = auth.signup("elder", "김순자", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
auth.review(OP, auth.list_requests(OP, today=TODAY)[0]["request_id"], True, docs_checked=True)
E = S.get("users", e["user"]["uid"])

print("① 가짜 검사 예약 안내문 사진 (12월 10일 오전 9시 30분, 수면내시경)")
r = asyncio.run(main.add_by_photo(file=Upload(PHOTOS / "fake_appointment.png"), user_id=None, pickup_stop=None, user=E))
check(r["read_by"] == "ocr", "API 키 없이 무료 OCR 로 읽음")
check((r["date"], r["time"]) == ("2026-12-10", "09:30"), f"날짜·시각: {r['date']} {r['time']}")
check(r["need_companion"] is True, "보호자 동반 필요")
check(r["user_id"] == E["uid"] and r["pickup_stop"] == "S1", "본인 이름·가입 때 고른 거점으로 저장")

print("\n② 흐린 휴대폰 사진 ('20분'의 '분'이 흐림)")
r = asyncio.run(main.add_by_photo(file=Upload(PHOTOS / "blurry_h09.jpg"), user_id=None, pickup_stop=None, user=E))
check(r["status"] == "확인 필요" and any("흐린 곳" in x for x in r["check_reasons"]),
      f"틀릴 수 있어 '확인 필요' → 운영자가 봄: {r['check_reasons'][-1]}")

print("\n③ 영수증 사진")
rep = asyncio.run(main.receipt_photo(file=Upload(PHOTOS / "receipt_c01.jpg"), user_id=None, reservation_id=None,
                                     done_time=None, user=E))
check(rep["read_by"] == "ocr", "영수증도 무료 OCR 로 읽음")
rc = rep["receipt"]
check((rc["visit_date"], rc["done_time"]) == ("2026-11-19", "13:42"), "진료일 11월 19일 · 수납 13:42 를 읽음")
check((rc["next_visit_date"], rc["next_visit_time"]) == ("2026-12-03", "10:30"), "다음 진료 12월 3일 10:30 을 읽음")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
