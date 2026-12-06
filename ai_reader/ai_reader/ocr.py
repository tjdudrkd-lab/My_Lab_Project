"""사진 → 글자: image_to_text(image_bytes) -> str

이미지 입력이 되는 LLM이 사진 속 글자를 그대로 옮겨 적어요. 의미 해석은 하지 않아요.
해석은 지금까지처럼 read_text()(예약 문자) / read_receipt()(영수증)가 맡아요.
  사진 → image_to_text → read_text / read_receipt  (규칙 검증까지 똑같이 거침)

LLM 키가 없으면 무료 OCR(Tesseract, local_ocr.py)로 읽어요 (설치돼 있을 때). 둘 다 없거나 사진을 못 읽으면
PhotoReadingUnavailable을 내요.
  read_photo(image_bytes) -> {"text", "engine": "llm"|"ocr", "unsure": [OCR이 자신 없게 읽은 숫자]}
  (서버는 unsure 가 있으면 '확인 필요'로 받아요)
메시지는 그대로 어르신 화면에 보여 줘도 되는 쉬운 말이에요.
"""

from __future__ import annotations

import base64
from pathlib import Path

from . import config, llm, local_ocr

PROMPT = Path(__file__).parent / "prompts" / "transcribe.md"


class PhotoReadingUnavailable(Exception):
    """사진 판독을 할 수 없음. str(e)는 화면에 보여 줄 쉬운 안내."""


def media_type(data: bytes) -> str:
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "image/png"
    if data[:4] == b"GIF8":
        return "image/gif"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "image/webp"
    if data[4:12] in (b"ftypheic", b"ftypheix", b"ftypmif1", b"ftypmsf1"):
        raise PhotoReadingUnavailable("아이폰 HEIC 사진은 아직 못 읽어요. 앱에서 JPG로 바꿔 보내 주세요.")
    raise PhotoReadingUnavailable("사진 형식을 알 수 없어요. JPG나 PNG 사진으로 보내 주세요.")


def _prepare(image_bytes: bytes) -> bytes | None:
    """보내기 전에 사진을 JPG로, 작은 사진은 키워서. 못 바꾸면 None (원본 그대로 보냄).
    MonoRouter를 거치면 작은 사진(예: 876×133 문자 캡처)은 클로드에게 전달되지 않아
    '사진이 첨부되지 않았어요'라는 답이 와요. 2026-12-06 시험에서 같은 사진을 2배 키우거나 배경을 붙이면 모두 읽혔어요.
    그래서 긴 변이 1600px보다 작으면 1600px까지(최대 3배) 키워요. 앱도 긴 변 1600px로 줄여 보내요."""
    try:
        import cv2
        import numpy as np
    except ImportError:
        return None
    img = cv2.imdecode(np.frombuffer(image_bytes, np.uint8), cv2.IMREAD_COLOR)
    if img is None:
        return None
    h, w = img.shape[:2]
    scale = min(3.0, 1600 / max(h, w))
    if scale > 1.05:
        img = cv2.resize(img, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC)
    ok, buf = cv2.imencode(".jpg", img, [cv2.IMWRITE_JPEG_QUALITY, 92])
    return buf.tobytes() if ok else None


def _image_missing(text: str) -> bool:
    """클로드가 '사진이 안 보인다'고 답했는지."""
    head = text[:80]
    return ("사진" in head or "이미지" in head or "첨부" in head) and any(w in head for w in ("첨부되지", "보이지", "않았", "없어", "없습", "없고"))


def available() -> bool:
    return llm.available() or local_ocr.ocr_available()


def image_to_text(image_bytes: bytes) -> str:
    return read_photo(image_bytes)["text"]


def read_photo(image_bytes: bytes) -> dict:
    if not image_bytes:
        raise PhotoReadingUnavailable("사진이 비어 있어요. 다시 찍어 주세요.")
    mt = media_type(image_bytes)
    if len(image_bytes) > config.OCR_MAX_BYTES:
        raise PhotoReadingUnavailable("사진이 너무 커요. 조금 작게 해서 다시 보내 주세요.")
    if not llm.available():
        return _read_with_ocr(image_bytes)
    ready = _prepare(image_bytes)
    if ready:
        image_bytes, mt = ready, "image/jpeg"
    content = [
        {"type": "image", "source": {"type": "base64", "media_type": mt,
                                     "data": base64.b64encode(image_bytes).decode()}},
        {"type": "text", "text": "이 사진의 글자를 옮겨 적어 줘."},
    ]
    # 그래도 사진이 빠진 채 전달되면 클로드가 "사진이 첨부되지 않았어요"라고 답해요. 그럴 땐 같은 사진을 다시 보내요.
    for attempt in range(3):
        try:
            text = llm.call_llm_content(PROMPT.read_text(encoding="utf-8"), content, model=config.OCR_MODEL).strip()
        except llm.LLMUnavailable as e:
            raise PhotoReadingUnavailable('지금 사진을 읽을 수 없어요. 잠시 뒤에 다시 하거나 "글자로 입력"을 써 주세요.') from e
        if not _image_missing(text):
            break
    if len(text) < 6 or "(글자 없음)" in text or _image_missing(text):
        raise PhotoReadingUnavailable("사진에서 글자를 찾지 못했어요. 밝은 곳에서 서류가 꽉 차게 다시 찍어 주세요.")
    return {"text": text, "engine": "llm", "unsure": []}


def _read_with_ocr(image_bytes: bytes) -> dict:
    """LLM 키가 없을 때: 무료 OCR (tests/run_photo_eval.py 시험: 깨끗한 사진 98%, 휴대폰 사진 93%)."""
    if not local_ocr.ocr_available():
        raise PhotoReadingUnavailable('사진 판독이 아직 켜져 있지 않아요. "글자로 입력"을 써 주세요.')
    try:
        got = local_ocr.ocr_image_detail(image_bytes)
    except Exception as e:  # tesseract 오류·시간 초과
        raise PhotoReadingUnavailable('지금 사진을 읽을 수 없어요. 잠시 뒤에 다시 하거나 "글자로 입력"을 써 주세요.') from e
    if len(got["text"]) < 6:
        raise PhotoReadingUnavailable("사진에서 글자를 찾지 못했어요. 밝은 곳에서 서류가 꽉 차게 다시 찍어 주세요.")
    return {**got, "engine": "ocr"}
