"""B 새 기능 서버 연결 시험: 기사 '미탑승' → 배차에서 빼기 · 되돌리기 · 운영자 알림 숨기기.

실행 (backend 폴더에서):  py -3.12 test_b_absent.py
진짜 창고 대신 임시 폴더의 json 파일에 저장한다 (Firebase 필요 없음, 저장소에 파일 안 남음).
"""
import os
import tempfile
from datetime import date
from pathlib import Path

os.environ.pop("ANTHROPIC_API_KEY", None)

import _fake_fastapi  # noqa: F401,E402

import store  # noqa: E402

DATA = Path(tempfile.gettempdir()) / "hangeoleum_test_b_absent.json"
DATA.unlink(missing_ok=True)
store._store = store.LocalStore(DATA)

import access  # noqa: E402
import auth  # noqa: E402
import main  # noqa: E402
import notify  # noqa: E402
import service  # noqa: E402
from fake_data import make_fake_reservations  # noqa: E402

TODAY = date(2026, 11, 29)
DAY = "2026-11-30"
ok = 0


def check(cond, msg):
    global ok
    assert cond, msg
    print(f"  ✓ {msg}")
    ok += 1


def seats(plan, rid):
    return [(t["direction"], t["trip_id"], s["stop"], s["time"]) for t in plan["trips"]
            for s in t["stops"] for r in s["riders"] if r["reservation_id"] == rid]


def outbound(plan, skip):
    return {r["reservation_id"]: (s["time"], t["vehicle"]) for t in plan["trips"] if t["direction"] == "가는편"
            for s in t["stops"] for r in s["riders"] if r["reservation_id"] != skip}


S = store.get_store
print("준비: 운영자 · 어르신 · 보호자 · 기사 · 가짜 예약 30명 · 계획 승인")
OP = S().get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
e = auth.signup("elder", "김말순", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
g = auth.signup("guardian", "박민지", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
d = auth.signup("driver", "이정호", "01055556666", "driver123", "19750404",
                {"invite_code": auth.create_invite(OP, "driver")["code"], "vehicle": "V1", "location_consent": True},
                today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)
E, G, D = (S().get("users", x["user"]["uid"]) for x in (e, g, d))
link = auth.request_link(G, auth.create_link_code(E)["code"])
auth.respond_link(E, link["link_id"], True)
rows = make_fake_reservations(30, date=DAY)
service.add_fake_users([r["user_id"] for r in rows])
service.add_reservations(rows)
r1 = main.add_by_text(main.TextIn(text="원주세브란스기독병원 11월 30일 오전 10시 30분 진료"), user=E)
service.set_reservation_status(r1["reservation_id"], "확정")
main.create_plan(DAY, user=OP)
main.approve_plan(DAY, user=OP)
RID = r1["reservation_id"]
before = service.get_plan(DAY)
T = next(t for t in before["trips"] if t["direction"] == "가는편"
         for s in t["stops"] for r in s["riders"] if r["reservation_id"] == RID)
S().update("users", D["uid"], {"vehicle": T["vehicle"]})
D = S().get("users", D["uid"])
sent = []
notify._fcm_send = lambda tokens, title, body, data: (sent.append((tokens, body)) or [(True, False)] * len(tokens))
notify.register_token(G, "guardian-phone-token-0123456789")

print("\n① 기사가 가는 편 '미탑승'을 누름")
log = service.add_trip_log(DAY, T["trip_id"], RID, "미탑승", D["uid"])
after = service.get_plan(DAY)
check(log.get("replanned") and "안 나오심" in log["replanned"], f"운행 기록에 재계획 남김: {log['replanned']}")
check(seats(after, RID) == [], "그 어르신은 가는 편·귀가 차 어디에도 없음")
check(outbound(before, RID) == outbound(after, RID), "다른 어르신의 탑승 시각·차량은 그대로")
check(any(a["reservation_id"] == RID for a in after.get("absent", [])), "계획의 absent 목록에 남음")
check(after["history"][-1]["message"].endswith("(기사 미탑승)"), "계획 기록(history)에 남음")
note = S().get("notifications", f"{log['log_id']}_미탑승") or {}
check(note.get("type") == "미탑승알림" and "나오지 않으셔서" in note.get("message", ""),
      f"보호자 알림: {note.get('message', '')[:40]}…")
check(sent and "나오지 않으셔서" in sent[-1][1] and note.get("pushed") == 1, "보호자 휴대폰 푸시 1대")

print("\n② 잘못 눌러서 '취소' → 되돌리기")
undo = service.add_trip_log(DAY, T["trip_id"], RID, "취소", D["uid"])
back = service.get_plan(DAY)
check(undo["event"] == "취소" and "되돌림" in undo.get("replanned", ""), f"되돌림 기록: {undo['replanned']}")
check(seats(back, RID) == seats(before, RID), "원래 자리·시각으로 돌아옴")
check(outbound(before, None) == outbound(back, None), "가는 편 전체가 처음과 같음")
check(S().get("notifications", f"{log['log_id']}_미탑승") is None, "보호자 미탑승 알림은 지움")
check(back.get("absent", []) == [], "absent 목록 비움")

print("\n③ 귀가 편 '미탑승'은 기록만 (배차는 운영자가 판단)")
R = next(t for t in back["trips"] if t["direction"] == "오는편"
         for s in t["stops"] for r in s["riders"] if r["reservation_id"] == RID)
log2 = service.add_trip_log(DAY, R["trip_id"], RID, "미탑승", D["uid"])
check(not log2.get("replanned") and seats(service.get_plan(DAY), RID) == seats(back, RID), "귀가 편은 계획 그대로")

print("\n④ 어르신·보호자 화면에는 운영자 알림을 안 보여줌")
plan = service.get_plan(DAY)
plan["alerts"] = [{"level": "참고", "type": "예비 차량", "message": "시험", "reservation_ids": ["r001"]}]
plan["absent"] = [{"reservation_id": "r001", "type": "취소"}, {"reservation_id": RID, "type": "취소"}]
for who, u in (("어르신", E), ("보호자", G)):
    v = access.plan_view(u, plan)
    check("alerts" not in v and [a["reservation_id"] for a in v["absent"]] == [RID],
          f"{who}: alerts 없음, absent는 본인 것만")
check("alerts" in access.plan_view(OP, plan), "운영자는 alerts 그대로 봄")

DATA.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
