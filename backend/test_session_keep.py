"""로그인 유지 시험: 쓸 때마다 늘어나는 로그인, 어르신은 1년.

실행 (backend 폴더에서):  py -3.12 test_session_keep.py
"""
from datetime import date, datetime, timedelta, timezone

import _fake_fastapi  # noqa: F401
import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_session_keep_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402

TODAY = date(2026, 12, 7)
START = datetime(2026, 12, 7, 10, 0, tzinfo=timezone.utc)
clock = {"now": START}
auth._now = lambda: clock["now"]
ok = 0


def check(c, m):
    global ok
    assert c, m
    print("  ✓", m)
    ok += 1


def later(days):
    clock["now"] = START + timedelta(days=days)


S = store.get_store()
OP = S.get("users", auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")["uid"])
auth.signup("elder", "김순자", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
auth.signup("guardian", "박민지", "01033334444", "guardian1", "19800602", {"relation": "자녀"}, today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)

et = auth.login("01011112222", "123456")["token"]
gt = auth.login("01033334444", "guardian1")["token"]

print("① 어르신: 처음 한 번 로그인하면 1년, 쓸 때마다 다시 1년")
later(200)
check(auth.user_from_token(et) is not None, "200일 동안 안 써도 로그인 유지 (예전: 30일에 끝)")
later(200 + 300)
check(auth.user_from_token(et) is not None, "200일째 한 번 쓴 뒤 다시 300일 지나도 유지 (쓸 때마다 늘어남)")
later(500 + 366)
check(auth.user_from_token(et) is None, "1년 넘게 한 번도 안 쓰면 끝 (잃어버린 휴대폰 대비)")

print("\n② 보호자·기사·운영자: 쓸 때마다 30일")
clock["now"] = START
gt = auth.login("01033334444", "guardian1")["token"]
for d in (25, 50, 75):
    later(d)
    check(auth.user_from_token(gt) is not None, f"{d}일째: 25일마다 쓰면 계속 유지")
later(75 + 31)
check(auth.user_from_token(gt) is None, "31일 넘게 안 쓰면 다시 로그인")

print("\n③ 로그아웃은 그대로 바로 끝")
clock["now"] = START
et = auth.login("01011112222", "123456")["token"]
auth.logout(et)
check(auth.user_from_token(et) is None, "로그아웃하면 바로 끝 (설정 맨 아래 버튼)")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
