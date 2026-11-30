"""회원가입·로그인 주소 (FastAPI). 실제 동작은 auth.py.

로그인한 요청은 헤더에  Authorization: Bearer <토큰>  을 붙인다 (앱은 api.dart 가 자동으로 붙임).
/docs 화면에서는 오른쪽 위 [Authorize] 버튼에 토큰을 넣으면 된다.
"""
from fastapi import APIRouter, Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel

import auth

router = APIRouter(prefix="/auth", tags=["로그인·회원가입"])
_bearer = HTTPBearer(auto_error=False)


def _call(fn, *args, **kwargs):
    try:
        return fn(*args, **kwargs)
    except auth.AuthError as e:
        raise HTTPException(e.status, e.message)


def current_user(cred: HTTPAuthorizationCredentials | None = Depends(_bearer)):
    """로그인한 사용자 (없으면 None)."""
    return auth.user_from_token(cred.credentials) if cred else None


# ---------- 입력 모양 ----------
class SignupIn(BaseModel):
    role: str                       # elder / guardian / driver / operator
    name: str
    phone: str
    password: str
    birth_date: str                 # 8자리 숫자 19520314
    pickup_stop: str | None = None  # 어르신: S1~S6
    proxy: bool = False             # 어르신: 가족이 대신 신청
    relation: str | None = None     # 보호자: 자녀/배우자/손자녀/형제자매/요양보호사/기타 가족
    invite_code: str | None = None  # 기사·운영자
    vehicle: str | None = None      # 기사: V1~V3
    location_consent: bool = False  # 기사: 운행 중 차량 위치 수집 동의 (필수)

    model_config = {"json_schema_extra": {"examples": [
        {"role": "elder", "name": "김말순", "phone": "01011112222", "password": "123456",
         "birth_date": "19520314", "pickup_stop": "S1"},
        {"role": "guardian", "name": "박민지", "phone": "01033334444", "password": "guardian1",
         "birth_date": "19850602", "relation": "자녀"},
    ]}}

    def extra(self):
        return {"pickup_stop": self.pickup_stop, "proxy": self.proxy, "relation": self.relation,
                "invite_code": self.invite_code, "vehicle": self.vehicle,
                "location_consent": self.location_consent}


class LoginIn(BaseModel):
    phone: str
    password: str

    model_config = {"json_schema_extra": {"examples": [{"phone": "01011112222", "password": "123456"}]}}


class AddRoleIn(BaseModel):
    role: str
    pickup_stop: str | None = None
    relation: str | None = None
    invite_code: str | None = None
    vehicle: str | None = None
    location_consent: bool = False


class ReviewIn(BaseModel):
    approve: bool
    docs_checked: bool = False
    reason: str = ""


class InviteIn(BaseModel):
    role: str = "driver"
    org: str | None = None


class LinkIn(BaseModel):
    code: str


class RespondIn(BaseModel):
    accept: bool


# ---------- 누구나 ----------
@router.get("/stops", summary="가입 화면: 셔틀 타실 곳 목록")
def stops():
    return auth.stops()


@router.post("/signup", summary="회원가입 (역할 1개 신청 → 운영자 심사)")
def signup(body: SignupIn):
    return _call(auth.signup, body.role, body.name, body.phone, body.password, body.birth_date, body.extra())


@router.post("/login", summary="로그인 → 토큰")
def login(body: LoginIn):
    return _call(auth.login, body.phone, body.password)


# ---------- 로그인한 사람 ----------
@router.get("/me", summary="내 정보와 역할별 상태")
def me(user=Depends(current_user)):
    return auth.public_user(_call(auth.require, user))


@router.post("/logout", summary="로그아웃")
def logout(cred: HTTPAuthorizationCredentials | None = Depends(_bearer)):
    if cred:
        auth.logout(cred.credentials)
    return {"ok": True}


@router.post("/roles", summary="역할 추가 신청 (예: 보호자 → 어르신 이용)")
def add_role(body: AddRoleIn, user=Depends(current_user)):
    extra = {"pickup_stop": body.pickup_stop, "relation": body.relation,
             "invite_code": body.invite_code, "vehicle": body.vehicle,
             "location_consent": body.location_consent}
    return _call(auth.add_role, user, body.role, extra)


# ---------- 보호자 연결 ----------
@router.post("/link-code", summary="어르신: 보호자 연결 번호 6자리 만들기 (10분)")
def link_code(user=Depends(current_user)):
    return _call(auth.create_link_code, user)


@router.post("/links", summary="보호자: 어르신 번호 입력 → 연결 요청")
def request_link(body: LinkIn, user=Depends(current_user)):
    return _call(auth.request_link, user, body.code)


@router.get("/links", summary="내 연결 (어르신: 요청·보호자 / 보호자: 어르신)")
def links(user=Depends(current_user)):
    return _call(auth.my_links, user)


@router.post("/links/{link_id}/respond", summary="어르신: 연결 요청 수락/거절")
def respond(link_id: str, body: RespondIn, user=Depends(current_user)):
    return _call(auth.respond_link, user, link_id, body.accept)


# ---------- 운영자 ----------
@router.get("/requests", summary="운영자: 가입 심사 목록")
def requests(status: str = "pending", user=Depends(current_user)):
    return _call(auth.list_requests, user, status)


@router.post("/requests/{request_id}/review", summary="운영자: 승인/반려")
def review(request_id: str, body: ReviewIn, user=Depends(current_user)):
    return _call(auth.review, user, request_id, body.approve, body.reason, body.docs_checked)


@router.post("/invites", summary="운영자: 기사·운영자 초대 코드 만들기 (7일)")
def invite(body: InviteIn, user=Depends(current_user)):
    return _call(auth.create_invite, user, body.role, body.org)
