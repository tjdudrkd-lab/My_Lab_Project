"""창고 비우기 시험 (reset_data.py). 실행: py -3.12 test_reset.py"""
import tempfile
from datetime import date
from pathlib import Path

import _fake_fastapi  # noqa: F401
import store

store._store = store.LocalStore(store.BACKEND_DIR / "test_reset_data.json")
store._store.path.unlink(missing_ok=True)

import auth  # noqa: E402
import reset_data  # noqa: E402
import service  # noqa: E402

service.FILES_DIR = Path(tempfile.mkdtemp()) / "files"
service.FILES_DIR.mkdir()
(service.FILES_DIR / "ticket.pdf").write_text("x")
S = store.get_store()
TODAY = date(2026, 12, 1)
ok = 0


def check(c, m):
    global ok
    assert c, m
    print("  ✓", m)
    ok += 1


op = auth.create_first_operator("정다은", "01090000001", "operator!1", "19900131", "복지관")
OP = S.get("users", op["uid"])
e = auth.signup("elder", "김순자", "01011112222", "123456", "19520314", {"pickup_stop": "S1"}, today=TODAY)
auth.signup("driver", "이정호", "01055556666", "driver123", "19750404",
            {"invite_code": auth.create_invite(OP, "driver")["code"], "vehicle": "V1", "location_consent": True},
            today=TODAY)
for q in auth.list_requests(OP, today=TODAY):
    auth.review(OP, q["request_id"], True, docs_checked=True)
service.add_reservation_from_text("12월 10일 오전 9시 30분 원주세브란스기독병원 진료", e["user"]["uid"], "S1")
S.put("vehicle_locations", "V1", {"lat": 37.3})

print("① 취소하면 아무것도 안 지움")
before = sum(len(v) for v in reset_data.plan(S)[0].values())
check(reset_data.main(answer="아니요") == 1 and sum(len(v) for v in reset_data.plan(S)[0].values()) == before,
      f"취소: {before}건 그대로")

print("\n② '전부 삭제' 입력")
check(reset_data.main(answer="전부 삭제") == 0, "삭제 성공")
drop, keep = reset_data.plan(S)
check(sum(len(v) for v in drop.values()) == 0, "운영자 말고 남은 데이터 0건")
check([u["name"] for _, u in keep] == ["정다은"], "운영자 정다은만 남음")
check(S.get("users", op["uid"])["roles"] == {"operator": "approved"}, "운영자 역할만 남음")
check(auth.login("01090000001", "operator!1")["user"]["uid"] == op["uid"], "운영자 비밀번호 그대로 로그인 됨")
check(not (service.FILES_DIR / "ticket.pdf").exists(), "탑승권 파일 폴더도 비움")

print("\n③ 운영자가 없으면 멈춤")
S.delete("users", op["uid"])
S.put("reservations", "r1", {"x": 1})
check(reset_data.main(answer="전부 삭제") == 1 and S.get("reservations", "r1"), "운영자 없으면 안 지움")

store._store.path.unlink(missing_ok=True)
print(f"\n모두 통과 ✅  ({ok}개 확인)")
