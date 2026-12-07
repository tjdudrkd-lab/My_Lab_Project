"""A 기능 서버 연결 시험 (12/2): 남용 방지 ③ · 다음 예약 요청 카드 · 보호자 위치 안내 문구.

실행 (backend 폴더에서):  py -3.12 test_a_connect.py
"""
import os
from datetime import date

os.environ.pop("ANTHROPIC_API_KEY", None)

import _fake_fastapi  # noqa: F401,E402
import store  # noqa: E402

store._store = store.LocalStore(store.BACKEND_DIR / "test_a_connect_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import main  # noqa: E402
import service  # noqa: E402
from ai_reader import after_visit, make_guide  # noqa: E402
from fastapi import HTTPException  # noqa: E402

TODAY = date(2026, 12, 2)
S = store.get_store()
ok = 0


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
        assert e.status_code == code, f"{fn.__name__}: {e.status_code} {e.detail}"
        print(f"  ✓ 막힘 {code} {fn.__name__}: {e.detail}")
        ok += 1
        return
    raise AssertionError(f"막혀야 하는데 통과: {fn.__name__}")


OP = S.get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
e1 = auth.signup("elder", "김순자", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
e2 = auth.signup("elder", "최영자", "01011113333", "123456", "19500101", {"pickup_stop": "S3"}, today=TODAY)
g = auth.signup("guardian", "박민지", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)
E1, E2, G = (S.get("users", x["user"]["uid"]) for x in (e1, e2, g))
auth.respond_link(E1, auth.request_link(G, auth.create_link_code(E1)["code"])["link_id"], True)

print("① 다음 예약 요청 카드")
r1 = main.add_by_text(main.TextIn(text="12월 10일 오전 9시 30분 원주세브란스기독병원 진료"), user=E1)
r2 = main.add_by_text(main.TextIn(text="12월 11일 오전 10시 원주세브란스기독병원 진료"), user=E2)
c = main.next_visit_card(r1["reservation_id"], user=G)
check(c["card_url"] and "sig=" in c["card_url"], f"보호자가 어머니 카드 만들기 → 서명 주소 {c['card_url'][:45]}…")
path, q = c["card_url"].split("?")
_, _, d_, rid_, name = path.split("/")
qs = dict(x.split("=") for x in q.split("&"))
check(main.open_file(d_, rid_, name, qs["exp"], qs["sig"])["file"].endswith(name), "서명 주소로 카드 파일이 열림")
html = (service.FILES_DIR / d_ / rid_ / "card.html").read_text(encoding="utf-8")
check("김*자" in html and "김순자" not in html, "카드에는 이름이 가려져 들어감 (김*자)")
check("2026년 12월 10일" in html, "카드에 이번 진료일이 들어감")
blocked(403, main.next_visit_card, r2["reservation_id"], user=G)
blocked(403, main.next_visit_card, r1["reservation_id"], user=E2)
check(main.next_visit_card(r2["reservation_id"], user=OP)["card_url"], "운영자는 누구 카드든 만들 수 있음")

print("\n② 남용 방지 ③: 다른 병원 영수증 3번 → 이용 제한 검토")
OTHER = "강릉아산병원 진료비 영수증\n진료일자 2026-12-01\n수납일시 2026-12-01 13:10"
for i in range(3):
    after_visit(OTHER, user_id=E1["uid"], today=TODAY)
st = main.receipt_check(E1["uid"], user=OP)
check(st["flagged"] and st["count"] == 3, f"3번 안 맞음 → 표시: {st['flag']['status']} ({st['count']}회)")
lst = main.receipt_flags(user=OP)
check([x["name"] for x in lst] == ["김순자"], "운영자 목록에 김순자만 나옴")
blocked(403, main.receipt_flags, user=G)
blocked(403, main.receipt_check, E1["uid"], user=E1)
blocked(403, main.receipt_check_clear, E1["uid"], main.FlagClearIn(note="x"), user=G)

r3 = main.add_by_text(main.TextIn(text="12월 17일 오전 9시 30분 원주세브란스기독병원 진료"), user=E1)
check(r3["status"] == "확인 필요" and any("영수증 불일치 반복" in x for x in r3["check_reasons"]),
      f"표시된 어르신이 직접 넣은 예약 → 확인 필요: {r3['check_reasons'][-1]}")
r4 = main.add_by_text(main.TextIn(text="12월 18일 오전 10시 원주세브란스기독병원 진료"), user=E2)
check(r4["status"] == "확인 필요" and not any("영수증 불일치" in x for x in r4["check_reasons"]),
      "표시 없는 어르신 예약: 불일치 표시는 없음 (운영자 확인 대기만)")
check(main.edit_reservation(r3["reservation_id"], main.EditIn(time="10:00"), user=OP)["status"] == "확정",
      "운영자가 보고 고치면 확정 가능 (운영자 수정은 막지 않음)")

done = main.receipt_check_clear(E1["uid"], main.FlagClearIn(note="보호자와 통화: 다른 병원 영수증을 잘못 올림"), user=OP)
check(not done["flagged"] and done["count"] == 0, "운영자가 사정 확인 후 표시 풀기")
hist = S.get("users", E1["uid"])["receipt_flag_history"][-1]
check(hist["cleared_by"] == OP["uid"], "푼 사람은 로그인한 운영자로 기록")
r5 = main.add_by_text(main.TextIn(text="12월 24일 오전 9시 30분 원주세브란스기독병원 진료"), user=E1)
check(not any("영수증 불일치" in x for x in r5["check_reasons"]), "표시를 푼 뒤 예약에는 불일치 표시가 없음")

print("\n③ 보호자 안내문 위치 문구")
res = {"name": "김순자", "hospital": "원주세브란스기독병원", "visit_date": "2026-12-10", "visit_time": "09:30",
       "pickup_stop": "S1", "prep": [], "need_companion": False, "status": "정상", "stay_hours": 2}
plan = {"pickup_at": "2026-12-10T08:10", "pickup_place": "문막읍 행정복지센터 앞", "return_at": "2026-12-10T12:30"}
gtext = make_guide(res, plan, "guardian", today=TODAY, use_llm=False)
check("한걸음 앱에서 셔틀 위치를 볼 수 있어요" in gtext, "보호자 안내문에 셔틀 위치 안내 한 줄")
check("셔틀 위치" not in make_guide(res, plan, "senior", today=TODAY, use_llm=False), "어르신 안내문은 그대로")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
