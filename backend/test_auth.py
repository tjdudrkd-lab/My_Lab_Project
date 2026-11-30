"""회원가입·로그인 규칙을 서버 없이 한 번에 시험.

실행 (backend 폴더에서):  py -3.12 test_auth.py
진짜 창고 대신 backend/test_auth_data.json 에 저장한다 (Firebase 필요 없음).
"""
from datetime import date

import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_auth_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402

TODAY = date(2026, 11, 19)
ok = 0


def expect_error(fn, *args, contains="", **kwargs):
    global ok
    try:
        fn(*args, **kwargs)
    except auth.AuthError as e:
        assert contains in e.message, f"오류 문구가 다름: {e.message}"
        print(f"  ✓ 막힘: {e.message}")
        ok += 1
        return
    raise AssertionError(f"막혀야 하는데 통과함: {fn.__name__} {args}")


def check(cond, msg):
    global ok
    assert cond, msg
    print(f"  ✓ {msg}")
    ok += 1


print("① 첫 운영자 (create_operator.py 와 같은 함수)")
op = auth.create_first_operator("정다은", "010-9000-0001", "operator!1", "1990-01-31", "원주시 노인복지관")
op_tok = auth.login("01090000001", "operator!1")["token"]
OP = auth.user_from_token(op_tok)
check(OP["roles"] == {"operator": "approved"}, "운영자 로그인 성공, 바로 승인 상태")

print("\n② 어르신 가입")
expect_error(auth.signup, "elder", "젊은이", "010-1000-0001", "123456", "1970-05-05",
             {"pickup_stop": "S1"}, today=TODAY, contains="만 65세 이상")
expect_error(auth.signup, "elder", "김말순", "010-1000-0002", "abc123", "1952-03-14",
             {"pickup_stop": "S1"}, today=TODAY, contains="숫자 6자리")
expect_error(auth.signup, "elder", "김말순", "010-1000-0002", "123456", "1952-03-14",
             {"pickup_stop": "S9"}, today=TODAY, contains="셔틀 타실 곳")
expect_error(auth.signup, "elder", "김말순", "02-123-4567", "123456", "1952-03-14",
             {"pickup_stop": "S1"}, today=TODAY, contains="휴대폰 번호")
expect_error(auth.signup, "elder", "김말순", "01010000002", "123456", "1952314",
             {"pickup_stop": "S1"}, today=TODAY, contains="8자리 숫자")
expect_error(auth.signup, "elder", "김말순", "01010000002", "123456", "19520230",
             {"pickup_stop": "S1"}, today=TODAY, contains="8자리 숫자")  # 없는 날짜 2월 30일
r = auth.signup("elder", "김말순", "01010000002", "123456", "19520314",
                {"pickup_stop": "S1", "proxy": True}, today=TODAY)
check(r["user"]["birth_date"] == "1952-03-14", "생년월일 8자리 숫자 → 1952-03-14 로 저장")
elder_req = r["request"]["request_id"]
check(r["user"]["roles"] == {"elder": "pending"} and "pw_hash" not in r["user"], "가입 → 심사 대기, 비밀번호 해시는 안 돌려줌")
expect_error(auth.signup, "guardian", "또가입", "010-1000-0002", "guardian1", "1980-01-01",
             {"relation": "자녀"}, today=TODAY, contains="이미 가입된 번호")

print("\n③ 로그인")
expect_error(auth.login, "010-1000-0002", "000000", contains="맞지 않아요")
ELDER = auth.user_from_token(auth.login("01010000002", "123456")["token"])
check(ELDER["roles"]["elder"] == "pending", "심사 중이어도 로그인은 됨 (앱에서 '심사 중' 화면)")
expect_error(auth.create_link_code, ELDER, contains="승인 후")

print("\n④ 운영자 심사")
reqs = auth.list_requests(OP, today=TODAY)
check(len(reqs) == 1 and reqs[0]["user"]["age"] == 74 and reqs[0]["user"]["proxy_signup"], "심사 목록에 나이·대리신청 표시")
expect_error(auth.list_requests, ELDER, contains="운영자 승인 후")
expect_error(auth.review, OP, elder_req, True, contains="서류")
auth.review(OP, elder_req, True, docs_checked=True)
ELDER = store.get_store().get("users", ELDER["uid"])
check(ELDER["roles"]["elder"] == "approved", "서류 확인 체크 후 승인")
expect_error(auth.review, OP, elder_req, False, reason="x", contains="이미 처리")

print("\n⑤ 보호자 가입 (만 68세 → 어르신 이용 안내)")
g = auth.signup("guardian", "최영자", "010-2000-0001", "guardian1", "1958-06-02",
                {"relation": "자녀"}, today=TODAY)
check(g["notices"] and "어르신 이용" in g["notices"][0], "만 65세 이상 보호자에게 어르신 이용 안내")
auth.review(OP, g["request"]["request_id"], True, docs_checked=True)
GUARD = store.get_store().get("users", g["user"]["uid"])

print("\n⑥ 보호자 → 어르신 이용 추가 (역할 2개)")
add = auth.add_role(GUARD, "elder", {"pickup_stop": "S3"}, today=TODAY)
auth.review(OP, add["request"]["request_id"], True, docs_checked=True)
GUARD = store.get_store().get("users", GUARD["uid"])
check(auth.public_user(GUARD)["approved_roles"] == ["guardian", "elder"], "보호자 + 어르신 둘 다 승인")
expect_error(auth.add_role, GUARD, "elder", today=TODAY, contains="이미 어르신 이용 중")

print("\n⑦ 보호자 연결 (6자리 번호 → 어르신 수락)")
code = auth.create_link_code(ELDER)["code"]
check(len(code) == 6, f"연결 번호 {code}")
expect_error(auth.request_link, GUARD, "000000" if code != "000000" else "111111", contains="번호가 맞지 않거나")
link = auth.request_link(GUARD, code)
check(link["status"] == "requested" and link["elder_name"] == "김말순", "연결 요청 → 어르신 수락 대기")
expect_error(auth.request_link, GUARD, code, contains="번호가 맞지 않거나")  # 한 번 쓴 번호
check(len(auth.my_links(ELDER)["requests"]) == 1, "어르신 화면에 요청 1건")
expect_error(auth.respond_link, GUARD, link["link_id"], True, contains="어르신 본인만")
auth.respond_link(ELDER, link["link_id"], True)
check(auth.my_links(GUARD)["elders"][0]["elder_name"] == "김말순", "보호자 화면에 연결된 어르신 표시")

print("\n⑧ 기사 가입 (초대 코드)")
expect_error(auth.signup, "driver", "이정호", "010-3000-0001", "driver123", "1975-04-04",
             {"invite_code": "HG-0000-00", "location_consent": True}, today=TODAY, contains="초대 코드")
inv = auth.create_invite(OP, "driver")
expect_error(auth.signup, "driver", "이정호", "010-3000-0001", "driver123", "1975-04-04",
             {"invite_code": inv["code"], "vehicle": "V1"}, today=TODAY, contains="위치 수집에 동의")
d = auth.signup("driver", "이정호", "010-3000-0001", "driver123", "1975-04-04",
                {"invite_code": inv["code"].lower(), "vehicle": "V1", "location_consent": True}, today=TODAY)
check(d["user"]["org"] == "원주시 노인복지관" and d["user"]["vehicle"] == "V1", "초대 코드로 소속 기관 자동 입력")
expect_error(auth.signup, "driver", "또기사", "010-3000-0002", "driver123", "1975-04-04",
             {"invite_code": inv["code"], "location_consent": True}, today=TODAY, contains="이미 사용된")
expect_error(auth.signup, "operator", "가짜운영자", "010-3000-0003", "operator1", "1990-01-01",
             {"invite_code": auth.create_invite(OP, "driver")["code"]}, today=TODAY, contains="기사용 초대 코드")

print("\n⑨ 반려")
auth.review(OP, d["request"]["request_id"], False, reason="면허증 확인 필요")
DRV = auth.user_from_token(auth.login("010-3000-0001", "driver123")["token"])
check(DRV["roles"]["driver"] == "rejected", "반려 → 기사 화면 못 씀, 사유 저장")

print("\n⑩ 로그아웃")
tok = auth.login("010-1000-0002", "123456")["token"]
auth.logout(tok)
check(auth.user_from_token(tok) is None, "로그아웃한 토큰은 못 씀")
raw = store._store.path.read_text(encoding="utf-8")
check("123456" not in raw and tok not in raw, "비밀번호·토큰 원문은 저장 안 됨")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
