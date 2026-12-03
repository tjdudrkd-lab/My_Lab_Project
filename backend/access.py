"""누가 무엇을 볼 수 있는지 (주소 잠그기). FastAPI 없이도 시험할 수 있게 따로 둠.

- 운영자(operator): 전부
- 기사(driver): 운행 계획·예약 목록·탑승 기록 (승객 명단이 필요해서), 기사용 안내문
- 어르신(elder): 자기 예약만
- 보호자(guardian): 자기 + '활성'으로 연결된 어르신 예약만
- 어르신·보호자가 보는 운행 계획: 자기 예약이 있는 운행만, 다른 승객 이름·번호는 가림
- 승인 전(심사 중)인 역할은 없는 것과 같음

어기면 auth.AuthError(메시지, 401/403) 를 냄 → main.py 가 HTTP 오류로 바꿈.
"""
import copy

import auth
from store import get_store


def roles(user):
    return {r for r, s in ((user or {}).get("roles") or {}).items() if s == "approved"}


def need_login(user):
    if user is None:
        raise auth.AuthError("로그인이 필요해요", 401)
    if not roles(user):
        raise auth.AuthError("가입 승인 후 사용할 수 있어요", 403)
    return user


def is_operator(user):
    return "operator" in roles(user)


def is_staff(user):
    """운영자 또는 기사: 그날 전체 운행을 봐야 하는 사람."""
    return bool(roles(user) & {"operator", "driver"})


def need_role(user, *allowed):
    need_login(user)
    if not roles(user) & set(allowed):
        names = "·".join(auth.ROLE_KO[r] for r in allowed)
        raise auth.AuthError(f"{names}만 할 수 있어요", 403)
    return user


def family_ids(user):
    """이 사람이 대신 볼 수 있는 어르신 uid: 본인(어르신이면) + 연결된 어르신(보호자면)."""
    rs = roles(user)
    ids = set()
    if "elder" in rs:
        ids.add(user["uid"])
    if "guardian" in rs:
        ids |= {l["elder_id"] for l in get_store().find("links", guardian_id=user["uid"])
                if l.get("status") == "active"}
    return ids


# ---------- 예약 ----------
def can_see(user, reservation):
    if reservation is None:
        return False
    return is_staff(user) or reservation.get("user_id") in family_ids(user)


def need_reservation(user, reservation_id, staff_ok=False):
    """예약 하나에 접근: 운영자, (staff_ok 면 기사도), 아니면 본인·가족 예약만."""
    need_login(user)
    r = get_store().get("reservations", reservation_id)
    if r is None:
        raise auth.AuthError("없는 예약이에요", 404)
    if is_operator(user) or (staff_ok and is_staff(user)) or r.get("user_id") in family_ids(user):
        return r
    raise auth.AuthError("내 예약(또는 연결된 가족 예약)만 볼 수 있어요", 403)


def filter_reservations(user, rows):
    need_login(user)
    if is_staff(user):
        return rows
    mine = family_ids(user)
    return [r for r in rows if r.get("user_id") in mine]


def user_id_for_write(user, user_id):
    """예약·영수증을 누구 이름으로 넣을지. 빈 값이면 본인. 남의 것은 운영자·연결된 보호자만."""
    need_login(user)
    uid = user_id or user["uid"]
    if is_operator(user) or uid in family_ids(user):
        return uid
    raise auth.AuthError("본인(또는 연결된 가족) 예약만 넣을 수 있어요", 403)


# ---------- 운행 계획 ----------
def plan_view(user, plan):
    """어르신·보호자용: 내 예약이 있는 운행만, 다른 승객은 가림. 운영자·기사는 그대로."""
    need_login(user)
    if plan is None or is_staff(user):
        return plan
    mine_users = family_ids(user)
    mine = {r["reservation_id"] for r in plan.get("reservations", []) if r.get("user_id") in mine_users}
    mine |= {rd["reservation_id"] for t in plan.get("trips", []) for s in t.get("stops", [])
             for rd in s.get("riders", []) if rd.get("user_id") in mine_users}
    out = copy.deepcopy(plan)
    trips = []
    for t in out.get("trips", []):
        if not any(rd.get("reservation_id") in mine for s in t.get("stops", []) for rd in s.get("riders", [])):
            continue
        for s in t.get("stops", []):
            for rd in s.get("riders", []):
                if rd.get("reservation_id") not in mine:
                    rd.update(name="", user_id="", note="")
        trips.append(t)
    out["trips"] = trips
    for key in ("excluded", "fallback", "reservations", "cancelled", "absent"):
        if key in out:
            out[key] = [x for x in out[key] if x.get("reservation_id") in mine]
    for key in ("warnings", "alerts", "history", "manager", "approved_by"):  # alerts: 운영자 알림 (B)
        out.pop(key, None)
    return out


# ---------- 안내문 · 운행 기록 ----------
def filter_notifications(user, rows):
    need_login(user)
    if is_operator(user):
        return rows
    mine = family_ids(user)
    store = get_store()
    owners = {}

    def owner(rid):
        if rid not in owners:
            owners[rid] = (store.get("reservations", rid) or {}).get("user_id")
        return owners[rid]

    out = []
    for n in rows:
        if "driver" in roles(user) and n.get("target") == "driver":
            out.append(n)
        elif n.get("target") in ("senior", "guardian") and owner(n.get("reservation_id")) in mine:
            out.append(n)
    return out


def filter_trip_logs(user, rows):
    need_login(user)
    if is_staff(user):
        return rows
    mine = family_ids(user)
    return [lg for lg in rows if lg.get("user_id") in mine]
