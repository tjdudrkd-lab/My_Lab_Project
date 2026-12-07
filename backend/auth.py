"""회원가입·로그인 (서버 없이도 돌아가는 부분). 화면 주소는 auth_routes.py.

규칙 (설계: backend/auth_structure.md, 화면 시안: '한걸음 로그인·회원가입 시안')
- 아이디 = 휴대폰 번호. 어르신 비밀번호는 숫자 6자리, 나머지는 8자 이상
- 어르신: 만 65세 이상만. 가족이 대신 신청 가능
- 보호자: 관계 필수. 만 65세 이상이면 '어르신 이용도 함께 신청' 안내
- 기사·운영자: 운영자가 만든 초대 코드가 있어야 가입
- 모든 가입·역할 추가는 운영자 심사 후 사용 (pending → approved / rejected)
- 한 사람이 역할 여러 개 가능 (보호자로 쓰다가 어르신 이용 추가 등)
- 보호자 연결: 어르신이 6자리 번호(10분) 생성 → 보호자 입력 → 어르신이 수락
- 서류 사진은 저장하지 않음: 운영자가 읍면사무소·복지관에서 대면 확인 후 체크 (Storage 유료 문제)
- 비밀번호는 원문 저장 안 함 (PBKDF2), 로그인 토큰도 해시로만 저장
"""
import hashlib
import hmac
import re
import secrets
import sys
import uuid
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "dispatch"))
from travel import STOPS  # noqa: E402  (B의 마을 거점)

from store import get_store, now_iso  # noqa: E402

ROLES = ("elder", "guardian", "driver", "operator")
ROLE_KO = {"elder": "어르신", "guardian": "보호자", "driver": "기사", "operator": "운영자"}
RELATIONS = ("자녀", "배우자", "손자녀", "형제자매", "요양보호사", "기타 가족")
ELDER_AGE = 65
SESSION_DAYS = 30          # 로그인 유지: 마지막으로 쓴 날부터 30일 (쓸 때마다 다시 늘어남)
ELDER_SESSION_DAYS = 365   # 어르신(어르신 역할만): 1년. 병원을 몇 달에 한 번 가셔도 다시 로그인 안 하게
LINK_CODE_MINUTES = 10
INVITE_DAYS = 7
PBKDF2_ROUNDS = 200_000


class AuthError(Exception):
    def __init__(self, message, status=400):
        super().__init__(message)
        self.message = message
        self.status = status


def _now():
    return datetime.now(timezone.utc)


def _iso(dt):
    return dt.isoformat(timespec="seconds")


# ---------- 작은 도구 ----------
def normalize_phone(phone):
    digits = re.sub(r"\D", "", phone or "")
    if not re.fullmatch(r"01\d{8,9}", digits):
        raise AuthError("휴대폰 번호를 숫자만 입력해 주세요 (예: 01012345678)")
    return digits


def normalize_birth(birth_date):
    """생년월일 8자리 숫자(19520314) → 저장 형식 1952-03-14. 1952-03-14 로 와도 받아 줌."""
    digits = re.sub(r"\D", "", birth_date or "")
    try:
        if len(digits) != 8:
            raise ValueError
        return date(int(digits[:4]), int(digits[4:6]), int(digits[6:])).isoformat()
    except ValueError:
        raise AuthError("생년월일을 8자리 숫자로 입력해 주세요 (예: 19520314)")


def age_on(birth_date, today=None):
    today = today or date.today()
    b = date.fromisoformat(normalize_birth(birth_date))
    if b > today:
        raise AuthError("생년월일을 확인해 주세요")
    return today.year - b.year - ((today.month, today.day) < (b.month, b.day))


def _check_password(role, password):
    if role == "elder":
        if not re.fullmatch(r"\d{6,}", password or ""):
            raise AuthError("어르신 비밀번호는 숫자 6자리로 정해 주세요")
    elif len(password or "") < 8:
        raise AuthError("비밀번호는 8자 이상으로 정해 주세요")


def hash_password(password):
    salt = secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, PBKDF2_ROUNDS)
    return f"pbkdf2${PBKDF2_ROUNDS}${salt.hex()}${digest.hex()}"


def verify_password(password, stored):
    try:
        _, rounds, salt, digest = stored.split("$")
        test = hashlib.pbkdf2_hmac("sha256", (password or "").encode(), bytes.fromhex(salt), int(rounds))
        return hmac.compare_digest(test.hex(), digest)
    except (ValueError, AttributeError):
        return False


def _token_id(token):
    return hashlib.sha256(token.encode()).hexdigest()


def public_user(u):
    """앱에 돌려줄 사용자 정보 (비밀번호 해시 제외)."""
    if u is None:
        return None
    out = {k: v for k, v in u.items() if k != "pw_hash"}
    out["approved_roles"] = [r for r, s in u.get("roles", {}).items() if s == "approved"]
    return out


def _user_by_phone(phone):
    rows = get_store().find("users", phone=phone)
    return rows[0] if rows else None


def stops():
    """가입 화면의 '셔틀 타실 곳' 목록."""
    return [{"id": s["id"], "name": s["name"], "route": s["route"]} for s in STOPS.values()]


# ---------- 역할별 추가 정보 확인 ----------
def _role_fields(role, user_age, extra, consume_invite_for=None):
    """역할마다 필요한 정보를 확인하고 사용자 문서에 넣을 값을 돌려준다."""
    extra = extra or {}
    fields, notices = {}, []
    if role == "elder":
        if user_age < ELDER_AGE:
            raise AuthError(f"어르신 이용은 만 {ELDER_AGE}세 이상부터 가능해요 (현재 만 {user_age}세)")
        stop = extra.get("pickup_stop")
        if stop not in STOPS:
            raise AuthError("셔틀 타실 곳을 골라 주세요")
        fields["pickup_stop"] = stop
        fields["proxy_signup"] = bool(extra.get("proxy"))
    elif role == "guardian":
        relation = extra.get("relation")
        if relation not in RELATIONS:
            raise AuthError("어르신과의 관계를 골라 주세요")
        fields["relation"] = relation
        if user_age >= ELDER_AGE:
            notices.append(f"만 {user_age}세이시네요. 셔틀을 직접 타시려면 어르신 이용도 함께 신청할 수 있어요.")
    elif role in ("driver", "operator"):
        if role == "driver" and extra.get("location_consent") is not True:  # 초대 코드 쓰기 전에 확인
            raise AuthError("운행 중 차량 위치 수집에 동의해 주세요")
        invite = _use_invite(extra.get("invite_code"), role, consume_invite_for)
        fields["org"] = invite["org"]
        if role == "driver":
            fields["vehicle"] = extra.get("vehicle") or None
            fields["location_consent"] = True
            fields["location_consent_at"] = now_iso()
    else:
        raise AuthError("없는 역할이에요")
    return fields, notices


def _use_invite(code, role, uid):
    store = get_store()
    code = (code or "").strip().upper()
    inv = store.get("invite_codes", code) if code else None
    if inv is None:
        raise AuthError(f"{ROLE_KO[role]} 초대 코드를 확인해 주세요")
    if inv["role"] != role:
        raise AuthError(f"이 코드는 {ROLE_KO[inv['role']]}용 초대 코드예요")
    if inv.get("used_by"):
        raise AuthError("이미 사용된 초대 코드예요")
    if inv["expires_at"] < _iso(_now()):
        raise AuthError("기간이 지난 초대 코드예요. 운영자에게 새 코드를 받아 주세요")
    if uid:
        store.update("invite_codes", code, {"used_by": uid, "used_at": now_iso()})
    return inv


def _new_request(uid, role, kind, summary):
    rid = "q" + uuid.uuid4().hex[:8]
    doc = {"request_id": rid, "uid": uid, "role": role, "type": kind, "summary": summary,
           "status": "pending", "docs_checked": False, "reject_reason": "", "created_at": now_iso()}
    get_store().put("signup_requests", rid, doc)
    return doc


# ---------- 가입 · 로그인 ----------
def signup(role, name, phone, password, birth_date, extra=None, today=None):
    """새 계정 + 첫 역할 신청. 운영자 승인 전까지 그 역할은 'pending'."""
    if role not in ROLES:
        raise AuthError("없는 역할이에요")
    name = (name or "").strip()
    if not name:
        raise AuthError("이름을 입력해 주세요")
    phone = normalize_phone(phone)
    _check_password(role, password)
    birth_date = normalize_birth(birth_date)
    user_age = age_on(birth_date, today)
    if _user_by_phone(phone):
        raise AuthError("이미 가입된 번호예요. 로그인한 뒤 [역할 추가 신청]을 해 주세요", 409)

    uid = "u" + uuid.uuid4().hex[:8]
    fields, notices = _role_fields(role, user_age, extra, consume_invite_for=uid)
    user = {"uid": uid, "name": name, "phone": phone, "birth_date": birth_date,
            "pw_hash": hash_password(password), "roles": {role: "pending"},
            "created_at": now_iso(), **fields}
    get_store().put("users", uid, user)
    req = _new_request(uid, role, "new", f"{name} · 만 {user_age}세 · {ROLE_KO[role]} 가입")
    return {"user": public_user(user), "request": req, "notices": notices}


def login(phone, password):
    try:
        phone = normalize_phone(phone)
    except AuthError:
        raise AuthError("휴대폰 번호 또는 비밀번호가 맞지 않아요", 401)
    user = _user_by_phone(phone)
    if user is None or not verify_password(password, user.get("pw_hash")):
        raise AuthError("휴대폰 번호 또는 비밀번호가 맞지 않아요", 401)
    token = secrets.token_urlsafe(32)
    get_store().put("sessions", _token_id(token), {
        "uid": user["uid"], "created_at": now_iso(),
        "expires_at": _iso(_now() + timedelta(days=_session_days(user)))})
    return {"token": token, "user": public_user(user)}


def _session_days(user):
    """어르신 역할만 있는 계정은 1년, 그 밖(보호자·기사·운영자가 섞이면)은 30일."""
    roles = {r for r, st in (user.get("roles") or {}).items() if st in ("approved", "pending")}
    return ELDER_SESSION_DAYS if roles == {"elder"} else SESSION_DAYS


def logout(token):
    store = get_store()
    tid = _token_id(token)
    if store.get("sessions", tid):
        store.update("sessions", tid, {"expires_at": _iso(_now())})


def user_from_token(token):
    """로그인 토큰 → 사용자. 없거나 만료면 None."""
    if not token:
        return None
    store = get_store()
    tid = _token_id(token)
    s = store.get("sessions", tid)
    if s is None or s["expires_at"] <= _iso(_now()):
        return None
    user = store.get("users", s["uid"])
    if user is not None:  # 쓸 때마다 유지 기간을 다시 늘림 (하루에 한 번만 저장)
        days = _session_days(user)
        if s["expires_at"] < _iso(_now() + timedelta(days=days - 1)):
            store.update("sessions", tid, {"expires_at": _iso(_now() + timedelta(days=days))})
    return user


def require(user, role=None):
    """로그인 + (선택) 승인된 역할 확인."""
    if user is None:
        raise AuthError("로그인이 필요해요", 401)
    if role and user.get("roles", {}).get(role) != "approved":
        raise AuthError(f"{ROLE_KO[role]} 승인 후 사용할 수 있어요", 403)
    return user


def add_role(user, role, extra=None, today=None):
    """이미 가입한 사람이 역할 추가 신청 (예: 보호자 → 어르신 이용도)."""
    require(user)
    if role not in ROLES:
        raise AuthError("없는 역할이에요")
    status = user.get("roles", {}).get(role)
    if status in ("pending", "approved"):
        raise AuthError(f"이미 {ROLE_KO[role]} {'심사 중' if status == 'pending' else '이용 중'}이에요", 409)
    if role == "elder" and not (extra or {}).get("pickup_stop") and user.get("pickup_stop"):
        extra = {**(extra or {}), "pickup_stop": user["pickup_stop"]}
    fields, notices = _role_fields(role, age_on(user["birth_date"], today), extra, consume_invite_for=user["uid"])
    roles = {**user.get("roles", {}), role: "pending"}
    get_store().update("users", user["uid"], {"roles": roles, **fields})
    req = _new_request(user["uid"], role, "add_role",
                       f"{user['name']} · 지금 {', '.join(ROLE_KO[r] for r in user['roles'])} → {ROLE_KO[role]} 추가")
    return {"user": public_user(get_store().get("users", user["uid"])), "request": req, "notices": notices}


# ---------- 운영자: 심사 · 초대 코드 ----------
def list_requests(operator, status="pending", today=None):
    require(operator, "operator")
    store = get_store()
    out = []
    for r in sorted(store.find("signup_requests", status=status), key=lambda r: r["created_at"]):
        u = store.get("users", r["uid"]) or {}
        out.append({**r, "user": {
            "name": u.get("name"), "phone": u.get("phone"), "birth_date": u.get("birth_date"),
            "age": age_on(u["birth_date"], today) if u.get("birth_date") else None,
            "roles": u.get("roles", {}), "pickup_stop": u.get("pickup_stop"),
            "pickup_stop_name": STOPS.get(u.get("pickup_stop"), {}).get("name"),
            "relation": u.get("relation"), "org": u.get("org"), "vehicle": u.get("vehicle"),
            "proxy_signup": u.get("proxy_signup", False)}})
    return out


def review(operator, request_id, approve, reason="", docs_checked=False):
    """운영자가 승인/반려. 승인하려면 서류 대면 확인 체크가 필요."""
    require(operator, "operator")
    store = get_store()
    req = store.get("signup_requests", request_id)
    if req is None:
        raise AuthError("없는 신청이에요", 404)
    if req["status"] != "pending":
        raise AuthError("이미 처리된 신청이에요", 409)
    if approve and not docs_checked:
        raise AuthError("서류(신분증·가족관계 등)를 확인했다고 체크해 주세요")
    if not approve and not (reason or "").strip():
        raise AuthError("반려 사유를 적어 주세요")
    new = "approved" if approve else "rejected"
    store.update("signup_requests", request_id, {
        "status": new, "docs_checked": bool(docs_checked), "reject_reason": "" if approve else reason.strip(),
        "reviewed_by": operator["uid"], "reviewed_at": now_iso()})
    user = store.get("users", req["uid"])
    store.update("users", req["uid"], {"roles": {**user["roles"], req["role"]: new}})
    return store.get("signup_requests", request_id)


def create_invite(operator, role, org=None):
    require(operator, "operator")
    if role not in ("driver", "operator"):
        raise AuthError("초대 코드는 기사·운영자용만 만들 수 있어요")
    code = "HG-" + secrets.token_hex(2).upper() + "-" + secrets.token_hex(1).upper()
    doc = {"code": code, "role": role, "org": org or operator.get("org") or "한걸음 운영",
           "created_by": operator["uid"], "created_at": now_iso(),
           "expires_at": _iso(_now() + timedelta(days=INVITE_DAYS)), "used_by": None}
    get_store().put("invite_codes", code, doc)
    return doc


def create_first_operator(name, phone, password, birth_date, org):
    """처음 한 번: 승인된 운영자 계정을 바로 만든다 (create_operator.py 에서만 사용)."""
    phone = normalize_phone(phone)
    _check_password("operator", password)
    birth_date = normalize_birth(birth_date)
    age_on(birth_date)
    if _user_by_phone(phone):
        raise AuthError("이미 가입된 번호예요", 409)
    uid = "u" + uuid.uuid4().hex[:8]
    user = {"uid": uid, "name": name, "phone": phone, "birth_date": birth_date,
            "pw_hash": hash_password(password), "roles": {"operator": "approved"},
            "org": org, "created_at": now_iso()}
    get_store().put("users", uid, user)
    return public_user(user)


# ---------- 보호자 ↔ 어르신 연결 ----------
def create_link_code(elder):
    """어르신 화면의 6자리 연결 번호 (10분)."""
    require(elder, "elder")
    store = get_store()
    for _ in range(20):
        code = f"{secrets.randbelow(1_000_000):06d}"
        old = store.get("link_codes", code)
        if old is None or old["expires_at"] < _iso(_now()):
            break
    expires = _now() + timedelta(minutes=LINK_CODE_MINUTES)
    store.put("link_codes", code, {"elder_id": elder["uid"], "expires_at": _iso(expires), "used": False})
    return {"code": code, "expires_at": _iso(expires), "minutes": LINK_CODE_MINUTES}


def request_link(guardian, code):
    """보호자가 번호 입력 → 연결 요청 (어르신이 수락해야 완료)."""
    require(guardian, "guardian")
    store = get_store()
    code = re.sub(r"\D", "", code or "")
    c = store.get("link_codes", code) if len(code) == 6 else None
    if c is None or c.get("used") or c["expires_at"] < _iso(_now()):
        raise AuthError("번호가 맞지 않거나 시간이 지났어요. 어르신 화면에서 새 번호를 받아 주세요")
    elder_id = c["elder_id"]
    if elder_id == guardian["uid"]:
        raise AuthError("본인과는 연결할 수 없어요")
    link_id = f"{elder_id}_{guardian['uid']}"
    old = store.get("links", link_id)
    if old and old["status"] in ("requested", "active"):
        raise AuthError("이미 연결됐거나 수락을 기다리는 중이에요", 409)
    store.update("link_codes", code, {"used": True})
    elder = store.get("users", elder_id)
    doc = {"link_id": link_id, "elder_id": elder_id, "guardian_id": guardian["uid"],
           "elder_name": elder["name"], "guardian_name": guardian["name"],
           "guardian_phone_tail": guardian["phone"][-4:], "relation": guardian.get("relation"),
           "status": "requested", "created_at": now_iso()}
    store.put("links", link_id, doc)
    return doc


def respond_link(user, link_id, accept):
    """어르신(또는 운영자)이 연결 요청을 수락/거절."""
    require(user)
    store = get_store()
    link = store.get("links", link_id)
    if link is None:
        raise AuthError("없는 연결 요청이에요", 404)
    is_operator = user.get("roles", {}).get("operator") == "approved"
    if link["elder_id"] != user["uid"] and not is_operator:
        raise AuthError("어르신 본인만 수락할 수 있어요", 403)
    if link["status"] != "requested":
        raise AuthError("이미 처리된 요청이에요", 409)
    store.update("links", link_id, {"status": "active" if accept else "ended",
                                    "responded_by": user["uid"], "responded_at": now_iso()})
    return store.get("links", link_id)


def my_links(user):
    """어르신: 나를 돌보는 보호자들 / 보호자: 내가 돌보는 어르신들."""
    require(user)
    store = get_store()
    as_elder = store.find("links", elder_id=user["uid"])
    as_guardian = store.find("links", guardian_id=user["uid"])
    return {
        "requests": [l for l in as_elder if l["status"] == "requested"],
        "guardians": [l for l in as_elder if l["status"] == "active"],
        "elders": [l for l in as_guardian if l["status"] == "active"],
        "waiting": [l for l in as_guardian if l["status"] == "requested"],
    }
