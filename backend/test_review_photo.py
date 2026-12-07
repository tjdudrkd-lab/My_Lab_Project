"""어르신이 올린 예약 → 운영자 확인 (사진 같이) 시험.

실행 (backend 폴더에서):  py -3.12 test_review_photo.py
사진 판독은 무료 OCR(tesseract) 로 함. 없는 컴퓨터에서는 사진 부분만 건너뜀.
"""
import asyncio
import os
from datetime import date
from pathlib import Path

os.environ.pop("ANTHROPIC_API_KEY", None)

import _fake_fastapi  # noqa: F401,E402
import store  # noqa: E402

store._store = store.LocalStore(store.BACKEND_DIR / "test_review_photo_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import main  # noqa: E402
import notify  # noqa: E402
import service  # noqa: E402
from ai_reader.local_ocr import ocr_available  # noqa: E402
from fastapi import HTTPException  # noqa: E402

PHOTO = Path(__file__).resolve().parent.parent / "ai_reader" / "tests" / "photos" / "fake_appointment.png"
TODAY = date(2026, 12, 7)
S = store.get_store()
ok = 0


class Upload:
    def __init__(self, path):
        self.data = Path(path).read_bytes()

    async def read(self):
        return self.data


def check(c, m):
    global ok
    assert c, m
    print("  ✓", m)
    ok += 1


def blocked(code, fn, *a, **k):
    global ok
    try:
        fn(*a, **k)
    except HTTPException as e:
        assert e.status_code == code, f"{e.status_code} {e.detail}"
        print(f"  ✓ 막힘 {code}: {e.detail}")
        ok += 1
        return
    raise AssertionError("막혀야 하는데 통과")


def riders(plan):
    return {rd["reservation_id"] for t in plan.get("trips", []) for st in t.get("stops", []) for rd in st.get("riders", [])}


def open_photo(url):
    path, q = url.split("?")
    qs = dict(x.split("=") for x in q.split("&"))
    return main.reservation_photo(path.split("/")[-1], qs["exp"], qs["sig"])


OP = S.get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
e = auth.signup("elder", "김영감", "01011112222", "123456", "19500101", {"pickup_stop": "S1"}, today=TODAY)
g = auth.signup("guardian", "김가족", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)
E, G = S.get("users", e["user"]["uid"]), S.get("users", g["user"]["uid"])
auth.respond_link(E, auth.request_link(G, auth.create_link_code(E)["code"])["link_id"], True)
pushed = []
notify._fcm_send = lambda tokens, title, body, data: (pushed.append(body) or [(True, False)] * len(tokens))
notify.register_token(OP, "operator-phone-token-0123456789")

print("① 어르신이 글자로 넣은 예약 → 잘 읽혀도 운영자 확인 대기")
t = main.add_by_text(main.TextIn(text="12월 8일 오전 10시 원주세브란스기독병원 진료"), user=E)
check(t["status"] == "확인 필요" and service.REVIEW_NOTE in t["check_reasons"], f"확인 필요: {t['check_reasons'][-1]}")
check(pushed and "김영감" in pushed[-1], f"운영자 휴대폰 푸시: {pushed[-1]}")
check(t["reservation_id"] in {r["reservation_id"] for r in main.list_reservations(status="확인 필요", user=OP)},
      "운영자 '확인 필요' 목록에 뜸 (앱 할 일 알림도 이 목록)")
o = main.add_by_text(main.TextIn(text="12월 9일 오전 11시 원주세브란스기독병원 진료", user_id=E["uid"]), user=OP)
check(o["status"] == "확정", "운영자가 직접 넣은 예약은 바로 확정 (그대로)")

if not ocr_available():
    print("\n건너뜀: tesseract(한국어)가 없어 사진 부분은 시험 못 함")
else:
    print("\n② 어르신이 예약증 사진을 올림 → 운영자가 사진과 판독 결과를 같이 봄")
    p = asyncio.run(main.add_by_photo(file=Upload(PHOTO), user_id=None, pickup_stop=None, user=E))
    rid = p["reservation_id"]
    check(p["status"] == "확인 필요" and p["has_photo"], "사진 예약: 확인 필요 + 사진 저장")
    check("(사진 있음)" in pushed[-1], f"운영자 푸시에 사진 있음 표시: {pushed[-1]}")
    row = next(r for r in main.list_reservations(status="확인 필요", user=OP) if r["reservation_id"] == rid)
    check(row["photo_url"].startswith(f"/photos/{rid}?exp="), "운영자 목록에 사진 주소 (1시간 서명)")
    got = open_photo(row["photo_url"])
    check(got["media_type"] == "image/jpeg" and got["content"][:2] == b"\xff\xd8" and len(got["content"]) < 700_000,
          f"사진이 열림 (JPEG {len(got['content']) // 1024}KB 로 줄여 저장)")
    mine = next(r for r in main.list_reservations(user=E) if r["reservation_id"] == rid)
    check("photo_url" not in mine, "어르신 본인 목록에는 사진 주소 안 줌 (운영자 확인용)")
    blocked(403, main.reservation_photo, rid, "9999999999", "x")

    print("\n③ 운영자가 확정하면 배차에 들어가고 사진은 지움")
    plan = main.create_plan(p["date"], user=OP)
    check(rid not in riders(plan), "확정 전에는 차에 배정 안 됨")
    main.set_status(rid, main.StatusIn(status="확정"), user=OP)
    check(S.get("reservation_photos", rid) is None and not S.get("reservations", rid).get("has_photo"),
          "확정하면 예약증 사진 지움 (민감 정보)")
    blocked(404, open_photo, row["photo_url"])
    plan = main.create_plan(p["date"], user=OP)
    check(rid in riders(plan), "확정 뒤에는 차에 배정됨")

    print("\n④ 보호자가 취소해도 사진 지움 · 14일 지나면 지움")
    p2 = asyncio.run(main.add_by_photo(file=Upload(PHOTO), user_id=E["uid"], pickup_stop=None, user=G))
    main.set_status(p2["reservation_id"], main.StatusIn(status="취소"), user=G)
    check(S.get("reservation_photos", p2["reservation_id"]) is None, "보호자가 취소 → 사진 지움")
    p3 = asyncio.run(main.add_by_photo(file=Upload(PHOTO), user_id=None, pickup_stop=None, user=E))
    S.update("reservation_photos", p3["reservation_id"], {"created_at": "2026-11-01T00:00:00+00:00"})
    check(service.get_reservation_photo(p3["reservation_id"]) is None
          and S.get("reservation_photos", p3["reservation_id"]) is None, "14일 넘은 사진은 지움")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
