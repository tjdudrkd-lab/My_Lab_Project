"""파일 잠그기 · 차량 위치 · 휴대폰 푸시 시험.

실행 (backend 폴더에서):  py -3.12 test_d_final.py
진짜 창고 대신 backend/test_d_final_data.json 에 저장한다 (Firebase 필요 없음).
진짜 FCM 대신 가짜 발송 함수를 끼워서, 누구에게 무엇이 갔는지만 확인한다.
"""
import os
from datetime import date, datetime, timedelta, timezone

os.environ.pop("ANTHROPIC_API_KEY", None)

import _fake_fastapi  # noqa: F401,E402

import store  # noqa: E402

store._store = store.LocalStore(store.BACKEND_DIR / "test_d_final_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import files_link  # noqa: E402
import location  # noqa: E402
import main  # noqa: E402
import notify  # noqa: E402
import service  # noqa: E402
from fake_data import make_fake_reservations  # noqa: E402
from fastapi import HTTPException  # noqa: E402

KST = timezone(timedelta(hours=9))
TODAY = date(2026, 11, 29)
DAY = "2026-11-30"
NOW = datetime(2026, 11, 30, 9, 0, tzinfo=KST)   # 운행 날 아침 9시
ok = 0


def check(cond, msg):
    global ok
    assert cond, msg
    print(f"  ✓ {msg}")
    ok += 1


def blocked(code, fn, *args, **kwargs):
    global ok
    try:
        fn(*args, **kwargs)
    except (HTTPException, auth.AuthError) as e:
        got = getattr(e, "status_code", None) or getattr(e, "status", None)
        msg = getattr(e, "detail", None) or getattr(e, "message", "")
        assert got == code, f"{fn.__name__}: {got} {msg} (기대 {code})"
        print(f"  ✓ 막힘 {code} {fn.__name__}: {msg}")
        ok += 1
        return
    raise AssertionError(f"막혀야 하는데 통과: {fn.__name__}")


S = store.get_store
print("준비: 운영자 · 어르신 2명 · 김말순 딸 · 1호차·2호차 기사 · 가짜 예약 30명 · 계획 승인")
OP = S().get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
e1 = auth.signup("elder", "김말순", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
e2 = auth.signup("elder", "최영자", "01011113333", "123456", "19500101", {"pickup_stop": "S1"}, today=TODAY)
g = auth.signup("guardian", "박민지", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
d1 = auth.signup("driver", "이정호", "01055556666", "driver123", "19750404",
                 {"invite_code": auth.create_invite(OP, "driver")["code"], "vehicle": "V1", "location_consent": True},
                 today=TODAY)
d2 = auth.signup("driver", "김운전", "01055557777", "driver123", "19750404",
                 {"invite_code": auth.create_invite(OP, "driver")["code"], "vehicle": "V2", "location_consent": True},
                 today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)
E1, E2, G, D1, D2 = (S().get("users", x["user"]["uid"]) for x in (e1, e2, g, d1, d2))
link = auth.request_link(G, auth.create_link_code(E1)["code"])
auth.respond_link(E1, link["link_id"], True)
rows = make_fake_reservations(30, date=DAY)
service.add_fake_users([r["user_id"] for r in rows])
service.add_reservations(rows)
SMS = "원주세브란스기독병원 11월 30일 오전 10시 30분 진료. 보호자 동반 필수"
r1 = main.add_by_text(main.TextIn(text=SMS), user=E1)
r2 = main.add_by_text(main.TextIn(text=SMS), user=E2)
for r in (r1, r2):
    service.set_reservation_status(r["reservation_id"], "확정")
main.create_plan(DAY, user=OP)
main.approve_plan(DAY, user=OP)
main.guides(DAY, user=OP)
plan = service.get_plan(DAY)


def trip_of(rid, direction="가는편"):
    return next(t for t in plan["trips"] if t["direction"] == direction
                and any(rd["reservation_id"] == rid for s in t["stops"] for rd in s["riders"]))


T1 = trip_of(r1["reservation_id"])
CAR = T1["vehicle"]
DRV = D1 if CAR == "V1" else D2
OTHER = D2 if DRV is D1 else D1
if DRV.get("vehicle") != CAR:  # 김말순 차가 V3 이면 1호차 기사를 그 차로 바꿔 시험
    S().update("users", D1["uid"], {"vehicle": CAR})
    DRV = S().get("users", D1["uid"])

print("\n① 탑승권 파일: 서명 주소로만 열림")
t = main.ticket(DAY, r1["reservation_id"], user=G)
url = t["ticket_url"]
check(url and "?exp=" in url and "&sig=" in url, f"탑승권 주소에 서명이 붙어 나옴: {url[:60]}…")
path, q = url.split("?")
_, _, d_, rid_, name = path.split("/")
qs = dict(x.split("=") for x in q.split("&"))
check(main.open_file(d_, rid_, name, qs["exp"], qs["sig"])["file"].endswith(name), "서명 주소로 열면 파일이 나옴")
blocked(403, main.open_file, d_, rid_, name, None, None)
blocked(403, main.open_file, d_, r2["reservation_id"], name, qs["exp"], qs["sig"])
blocked(403, main.open_file, d_, rid_, name, str(int(qs["exp"]) + 999), qs["sig"])
old = files_link.sign(path, now=0)
oq = dict(x.split("=") for x in old.split("?")[1].split("&"))
blocked(403, main.open_file, d_, rid_, name, oq["exp"], oq["sig"])
blocked(404, main.open_file, d_, rid_, "serviceAccountKey.json", qs["exp"], qs["sig"])
blocked(404, main.open_file, "..", rid_, name, qs["exp"], qs["sig"])
notes = main.notifications(date=DAY, user=G)
fu = [n["file_url"] for n in notes if n.get("file_url")]
check(fu and all("sig=" in u for u in fu), f"안내문 목록의 파일 주소도 서명됨 ({len(fu)}건)")
raw = S().get("notifications", f"{DAY}_{r1['reservation_id']}_senior") or {}
check(raw.get("file_url", "").startswith("/files/") and "sig=" not in raw["file_url"], "창고에는 서명 없는 원래 주소만 저장 (서명은 볼 때마다 새로)")

print("\n② 기사 위치 보내기")
blocked(403, location.save, E1, CAR, DAY, T1["trip_id"], 37.34, 127.92, now=NOW)
blocked(403, location.save, G, CAR, DAY, T1["trip_id"], 37.34, 127.92, now=NOW)
blocked(403, location.save, OTHER, CAR, DAY, T1["trip_id"], 37.34, 127.92, now=NOW)
blocked(400, location.save, DRV, CAR, DAY, T1["trip_id"], 127.92, 37.34, now=NOW)
blocked(400, location.save, DRV, CAR, "2026-11-29", T1["trip_id"], 37.34, 127.92, now=NOW)
blocked(404, location.save, DRV, CAR, DAY, "없는운행", 37.34, 127.92, now=NOW)
wrong = next((t for t in plan["trips"] if t["vehicle"] != CAR), None)
if wrong:
    blocked(403, location.save, DRV, CAR, DAY, wrong["trip_id"], 37.34, 127.92, now=NOW)
location.save(DRV, CAR, DAY, T1["trip_id"], 37.3401, 127.9201, now=NOW)
location.save(DRV, CAR, DAY, T1["trip_id"], 37.3422, 127.9202, now=NOW + timedelta(minutes=1))
docs = S().find("vehicle_locations")
check(len(docs) == 1 and docs[0]["lat"] == 37.3422, "두 번 보내도 문서 1개 · 최근 위치만 남음 (기록 안 쌓임)")

print("\n③ 보호자가 보는 위치")
v = location.my_elder(G, now=NOW + timedelta(minutes=2))
check(v[0]["riding"] is False and "탑승 중이 아니" in v[0]["message"], "어머니가 아직 안 타셨으면 위치 안 보임")
blocked(403, location.my_elder, E1, now=NOW)
blocked(403, location.my_elder, DRV, now=NOW)

sent = []
notify._fcm_send = lambda tokens, title, body, data: (sent.append((tokens, body)) or [(True, False)] * len(tokens))
notify.register_token(G, "guardian-phone-token-0123456789")
notify.register_token(E1, "elder-phone-token-0123456789")
service.add_trip_log(DAY, T1["trip_id"], r1["reservation_id"], "승차", DRV["uid"])
v = location.my_elder(G, now=NOW + timedelta(minutes=3))[0]
check(v["riding"] and v["lat"] == 37.3422 and v["vehicle"] == CAR, f"어머니가 타신 뒤: {v['message']} ({v['lat']}, {v['lng']})")
check(not any("name" in x and x["name"] != "김말순" for x in location.my_elder(G, now=NOW)),
      "다른 승객(최영자) 정보는 안 나옴")
check(sent and sent[-1][0] == ["guardian-phone-token-0123456789"] and "타셨어요" in sent[-1][1],
      f"탑승 알림이 딸 휴대폰으로 푸시됨: {sent[-1][1][:30]}…")

print("\n④ 오래된 위치 · 운행 끝")
v = location.my_elder(G, now=NOW + timedelta(minutes=40))[0]
check(v["riding"] and "lat" not in v and not S().find("vehicle_locations"),
      "20분 넘게 새 위치가 없으면 보여 주지 않고 지움")
location.save(DRV, CAR, DAY, T1["trip_id"], 37.35, 127.93, now=NOW + timedelta(minutes=41))
blocked(403, location.end, OTHER, CAR)
check(location.end(DRV, CAR)["deleted"] and not S().find("vehicle_locations"), "기사 [운행 끝] → 위치 삭제")
service.add_trip_log(DAY, T1["trip_id"], r1["reservation_id"], "하차", DRV["uid"])
v = location.my_elder(G, now=NOW + timedelta(minutes=50))[0]
check(v["riding"] is False, "내리신 뒤에는 '탑승 중이 아니에요'")

print("\n⑤ 휴대폰 푸시 (안내문 발송)")
sent.clear()
res = notify.send_notification({"target": "guardian", "target_user_id": E1["uid"], "message": "내일 8시 10분 S1",
                                "reservation_id": r1["reservation_id"]})
check(res["ok"] and res["pushed"] == 1 and "휴대폰 푸시 1대" in res["detail"], f"안내문: {res['detail']}")
notify._fcm_send = lambda tokens, title, body, data: [(False, True)] * len(tokens)
res = notify.send_notification({"target": "senior", "target_user_id": E1["uid"], "message": "내일 8시 10분"})
check(res["ok"] and res["pushed"] == 0 and not S().find("push_tokens", uid=E1["uid"]),
      "앱을 지운 기기 토큰은 지우고, 앱 알림함 발송은 그대로 성공")
notify._fcm_send = notify._REAL_SEND
res = notify.send_notification({"target": "guardian", "target_user_id": E1["uid"], "message": "시험"})
check(res["ok"] and res["pushed"] == 0 and "연습 모드" in res["detail"], "Firebase 없이 켠 연습 모드: 푸시는 건너뜀")
notify.unregister_token(E1, "guardian-phone-token-0123456789")
check(S().find("push_tokens", uid=G["uid"]), "남의 기기 토큰은 못 지움")
blocked(401, main.push_token_add, main.PushTokenIn(token="x" * 30), user=None)

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
