"""탑승권·음성 파일 주소 잠그기 (서명 주소).

앱은 탑승권을 브라우저 새 탭으로 열어서 로그인 토큰을 같이 못 보낸다.
그래서 서버가 권한을 확인한 뒤 '짧은 기간만 열리는 주소'를 만들어 준다.

    /files/2026-11-30/r001/ticket.pdf?exp=1764480000&sig=ab12...

- exp: 이 시각(초)이 지나면 안 열림 (기본 24시간)
- sig: 서버만 아는 비밀값으로 만든 서명. 주소를 한 글자라도 바꾸면 안 열림
- 비밀값: 환경변수 HANGEOREUM_FILE_SECRET, 없으면 backend/.file_secret 파일을 만들어 씀 (GitHub 에 안 올라감)
"""
import hashlib
import hmac
import os
import secrets
import time
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent
SECRET_FILE = BACKEND_DIR / ".file_secret"
TTL = 24 * 60 * 60  # 24시간 (아침에 받은 링크를 그날 내내 쓸 수 있게)
ALLOWED = {"ticket.pdf", "ticket.html", "voice.mp3", "card.pdf", "card.html"}  # card: 다음 예약 요청 카드


def _secret():
    env = os.environ.get("HANGEOREUM_FILE_SECRET")
    if env:
        return env.encode()
    if not SECRET_FILE.exists():
        SECRET_FILE.write_text(secrets.token_hex(32), encoding="utf-8")
    return SECRET_FILE.read_text(encoding="utf-8").strip().encode()


def _sig(path, exp):
    return hmac.new(_secret(), f"{path}|{exp}".encode(), hashlib.sha256).hexdigest()[:32]


def sign(url, ttl=TTL, now=None):
    """'/files/날짜/예약/파일' → 서명 붙인 주소. 빈 값·다른 주소는 그대로."""
    if not url or not url.startswith("/files/"):
        return url
    path = url.split("?", 1)[0]
    exp = int((time.time() if now is None else now) + ttl)
    return f"{path}?exp={exp}&sig={_sig(path, exp)}"


def check(date, reservation_id, name, exp, sig, now=None):
    """서명이 맞고 기간 안이면 실제 파일 경로, 아니면 (오류코드, 메시지)."""
    if name not in ALLOWED or any(x in (date + reservation_id) for x in ("/", "\\", "..")):
        return None, (404, "없는 파일이에요")
    path = f"/files/{date}/{reservation_id}/{name}"
    try:
        exp = int(exp)
    except (TypeError, ValueError):
        return None, (403, "열 수 없는 주소예요. 앱에서 다시 눌러 주세요")
    if not sig or not hmac.compare_digest(_sig(path, exp), str(sig)):
        return None, (403, "열 수 없는 주소예요. 앱에서 다시 눌러 주세요")
    if exp < (time.time() if now is None else now):
        return None, (403, "주소 기간이 지났어요. 앱에서 다시 눌러 주세요")
    return path, None


# ---------- 예약증 사진 (운영자 확인용) ----------
PHOTO_TTL = 60 * 60  # 1시간: 운영자 화면에서 볼 때마다 새 주소


def sign_photo(reservation_id, ttl=PHOTO_TTL, now=None):
    path = f"/photos/{reservation_id}"
    exp = int((time.time() if now is None else now) + ttl)
    return f"{path}?exp={exp}&sig={_sig(path, exp)}"


def check_photo(reservation_id, exp, sig, now=None):
    """서명이 맞고 기간 안이면 None, 아니면 (오류코드, 메시지)."""
    if any(x in reservation_id for x in ("/", "\\", "..")):
        return 404, "없는 사진이에요"
    path = f"/photos/{reservation_id}"
    try:
        exp = int(exp)
    except (TypeError, ValueError):
        return 403, "열 수 없는 주소예요. 앱에서 다시 눌러 주세요"
    if not sig or not hmac.compare_digest(_sig(path, exp), str(sig)):
        return 403, "열 수 없는 주소예요. 앱에서 다시 눌러 주세요"
    if exp < (time.time() if now is None else now):
        return 403, "주소 기간이 지났어요. 앱에서 다시 눌러 주세요"
    return None
