"""어르신이 올린 예약 → 운영자 알림·사진 / 접수 목록 / 탑승 이틀 전·하루 전 미리 알림 시험.

실행 (backend 폴더에서):  py -3.12 test_review_photo.py
사진 판독은 무료 OCR(tesseract) 로 함. 없는 컴퓨터에서는 사진 부분만 건너뜀.
"""
import asyncio
import os
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

os.environ.pop("ANTHROPIC_API_KEY", None)

import _fake_fastapi  # noqa: F401,E402
import store  # noqa: E402

store._store = store.LocalStore(store.BACKEND_DIR / "test_review_photo_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import main  # noqa: E402
import notify  # noqa: E402
import operator_tools  # noqa: E402
import reminders  # noqa: E402
import service  # noqa: E402
from ai_reader.local_ocr import ocr_available  # noqa: E402
from fastapi import HTTPException  # noqa: E402

PHOTO = Path(__file__).resolve().parent.parent / "ai_reader" / "tests" / "photos" / "fake_appointment.png"
KST = timezone(timedelta(hours=9))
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


def open_photo(url):
    path, q = url.split("?")
    qs = dict(x.split("=") for x in q.split("&"))
    return main.reservation_photo(path.split("/")[-1], qs["exp"], qs["sig"])


def new_ids():
    return {r["reservation_id"] for r in main.new_reservations(user=OP)}


OP = S.get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
e = auth.signup("elder", "김영감", "01011112222", "123456", "19500101", {"pickup_stop": "S1"}, today=TODAY)
g = auth.signup("guardian", "김가족", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)
E, G = S.get("users", e["user"]["uid"]), S.get("users", g["user"]["uid"])
auth.respond_link(E, auth.request_link(G, auth.create_link_code(E)["code"])["link_id"], True)
pushed = []
notify._fcm_send = lambda tokens, title, body, data: (pushed.append((tokens, body)) or [(True, False)] * len(tokens))
notify.register_token(OP, "operator-phone-token-0123456789")
notify.register_token(G, "guardian-phone-token-0123456789")

print("① 어르신이 글자로 넣은 예약: 잘 읽히면 바로 확정 + 운영자에게 알림")
t = main.add_by_text(main.TextIn(text="12월 8일 오전 10시 원주세브란스기독병원 진료"), user=E)
check(t["status"] == "확정", "잘 읽힌 예약은 운영자 확인 없이 바로 확정")
check(pushed[-1][0] == ["operator-phone-token-0123456789"] and "새 예약 접수: 김영감 님 2026-12-08 10:00" in pushed[-1][1],
      f"운영자 휴대폰 푸시: {pushed[-1][1]}")
check(t["reservation_id"] in new_ids(), "운영자 '새 접수' 목록에 뜸 (앱 할 일 알림)")
o = main.add_by_text(main.TextIn(text="12월 9일 오전 11시 원주세브란스기독병원 진료", user_id=E["uid"]), user=OP)
check(o["status"] == "확정" and o["reservation_id"] not in new_ids(), "운영자가 직접 넣은 예약은 새 접수 목록에 안 뜸")
main.mark_seen(t["reservation_id"], user=OP)
check(t["reservation_id"] not in new_ids(), "운영자가 [확인했어요] → 새 접수 목록에서 빠짐 (예약은 그대로 확정)")
blocked(403, main.new_reservations, user=E)
blocked(403, main.mark_seen, t["reservation_id"], user=G)

if not ocr_available():
    print("\n건너뜀: tesseract(한국어)가 없어 사진 부분은 시험 못 함")
else:
    print("\n② 예약증 사진: 운영자가 판독 결과와 사진을 같이 봄")
    p = asyncio.run(main.add_by_photo(file=Upload(PHOTO), user_id=None, pickup_stop=None, user=E))
    rid = p["reservation_id"]
    check(p["status"] in ("확정", "확인 필요") and p["has_photo"],
      f"사진 예약 저장 + 사진 보관 (상태: {p['status']} — 무료 OCR 이 흐린 곳을 찾으면 확인 필요, AI 판독은 보통 확정)")
    check("(사진 있음)" in pushed[-1][1], f"운영자 푸시: {pushed[-1][1]}")
    row = next(r for r in main.new_reservations(user=OP) if r["reservation_id"] == rid)
    check(row["name"] == "김영감" and row["photo_url"].startswith(f"/photos/{rid}?exp="), "새 접수 목록: 이름 + 사진 주소")
    got = open_photo(row["photo_url"])
    check(got["media_type"] == "image/jpeg" and got["content"][:2] == b"\xff\xd8",
          f"사진이 열림 (JPEG {len(got['content']) // 1024}KB)")
    check("photo_url" not in next(r for r in main.list_reservations(user=E) if r["reservation_id"] == rid),
          "어르신 본인 목록에는 사진 주소 안 줌")
    blocked(403, main.reservation_photo, rid, "9999999999", "x")

    print("\n③ 접수 목록 (달력): 배차가 아직 확정되지 않은 예약만")
    T0 = "2026-12-01"
    pend = {r["reservation_id"]: r for r in main.pending_reservations(today=T0)}
    check(pend[rid]["stage"] == "계획 전" and pend[rid]["photo_url"] and pend[rid]["name"] == "김영감",
          "계획 전: 접수 목록에 보임 (이름·사진)")
    main.create_plan(p["date"], user=OP)
    pend = {r["reservation_id"]: r for r in main.pending_reservations(today=T0)}
    check(rid not in pend or pend[rid]["stage"] in ("승인 전", "배차 빠짐"), "계획만 짜고 승인 전: 아직 보임")
    main.approve_plan(p["date"], user=OP)
    plan = service.get_plan(p["date"])
    riders = {rd["reservation_id"] for t in plan["trips"] if t["direction"] == "가는편" for s_ in t["stops"] for rd in s_["riders"]}
    pend = {r["reservation_id"]: r for r in main.pending_reservations(today=T0)}
    check((rid in riders) == (rid not in pend), "승인된 운행에 타면 접수 목록에서 빠짐")
    p2 = asyncio.run(main.add_by_photo(file=Upload(PHOTO), user_id=E["uid"], pickup_stop=None, user=G))
    pend = {r["reservation_id"]: r for r in main.pending_reservations(today=T0)}
    check(pend[p2["reservation_id"]]["stage"] == "배차 빠짐", "승인 뒤에 들어온 예약: '배차 빠짐'으로 보임")
    check(all(r["date"] >= T0 for r in pend.values()), "지난 진료는 안 보임")
    blocked(403, main.get_pending, user=G)

    print("\n④ 사진 지우기: 취소 · 진료일 지남 · 14일")
    main.set_status(p2["reservation_id"], main.StatusIn(status="취소"), user=G)
    check(S.get("reservation_photos", p2["reservation_id"]) is None, "보호자가 취소 → 사진 바로 지움")
    S.update("reservations", rid, {"date": "2026-12-01"})
    check(service.get_reservation_photo(rid) is None and S.get("reservation_photos", rid) is None, "진료일이 지나면 지움")
    p3 = asyncio.run(main.add_by_photo(file=Upload(PHOTO), user_id=None, pickup_stop=None, user=E))
    S.update("reservation_photos", p3["reservation_id"], {"created_at": "2026-11-01T00:00:00+00:00"})
    check(service.get_reservation_photo(p3["reservation_id"]) is None, "14일 넘은 사진은 지움")

print("\n⑤ 탑승 이틀 전·하루 전 미리 알림 (어르신·보호자)")
r = main.add_by_text(main.TextIn(text="12월 21일 오전 9시 30분 원주세브란스기독병원 진료. 전날 밤 9시 이후 금식. 보호자 동반 필수"),
                     user=E)
day2 = datetime(2026, 12, 19, 10, 0, tzinfo=KST)  # 모레가 12/21 (월)
out = reminders.run_due(day2)
mine = [d for d in out["details"] if r["reservation_id"] in d["id"]]
check(len(mine) == 2 and all(d["ok"] for d in mine), "이틀 전: 어르신·보호자 두 사람에게 보냄")
msg = S.get("notifications", f"2026-12-21_{r['reservation_id']}_D2_guardian")["message"]
check("모레 12월 21일(월)" in msg and "차 시간은 정해지면 알려 드려요" in msg, f"계획 전 문구: {msg}")
check(any(b and "모레" in b for _, b in pushed[-3:]), "보호자 휴대폰 푸시도 감")
again = reminders.run_due(day2)
check(not any(r["reservation_id"] in d["id"] for d in again["details"]), "같은 날 다시 돌려도 두 번 안 보냄")
service.create_plan("2026-12-21")
service.approve_plan("2026-12-21")
reminders.run_due(datetime(2026, 12, 20, 9, 5, tzinfo=KST))
msg1 = S.get("notifications", f"2026-12-21_{r['reservation_id']}_D1_senior")["message"]
check("내일 12월 21일(월)" in msg1 and "셔틀을 타세요" in msg1 and "금식" in msg1 and "보호자와 함께" in msg1,
      f"하루 전(계획 승인 뒤): {msg1}")
note = S.get("notifications", f"2026-12-21_{r['reservation_id']}_D1_senior")
check(note["send_status"] == "보냄" and note["type"] == "미리알림", "어르신 알림함에 보임 (보냄 · 미리알림)")
check(not reminders.claim(datetime(2026, 12, 20, 22, 0, tzinfo=KST)), "밤 10시에는 자동으로 안 보냄 (09~20시만)")
blocked(403, main.reminders_run_key, key="x")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
