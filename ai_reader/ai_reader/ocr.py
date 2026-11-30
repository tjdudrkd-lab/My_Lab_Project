"""사진 → 글자: image_to_text(image_bytes) -> str

이미지 입력이 되는 LLM이 사진 속 글자를 그대로 옮겨 적어요. 의미 해석은 하지 않아요.
해석은 지금까지처럼 read_text()(예약 문자) / read_receipt()(영수증)가 맡아요.
  사진 → image_to_text → read_text / read_receipt  (규칙 검증까지 똑같이 거침)

LLM 키가 없거나 사진을 못 읽으면 PhotoReadingUnavailable을 내요.
메시지는 그대로 어르신 화면에 보여 줘도 되는 쉬운 말이에요.
"""

from __future__ import annotations

import base64
from pathlib import Path

from . import config, llm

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


def available() -> bool:
    return llm.available()


def image_to_text(image_bytes: bytes) -> str:
    if not image_bytes:
        raise PhotoReadingUnavailable("사진이 비어 있어요. 다시 찍어 주세요.")
    mt = media_type(image_bytes)
    if len(image_bytes) > config.OCR_MAX_BYTES:
        raise PhotoReadingUnavailable("사진이 너무 커요. 조금 작게 해서 다시 보내 주세요.")
    if not llm.available():
        raise PhotoReadingUnavailable('사진 판독이 아직 켜져 있지 않아요. "글자로 입력"을 써 주세요.')
    content = [
        {"type": "image", "source": {"type": "base64", "media_type": mt,
                                     "data": base64.b64encode(image_bytes).decode()}},
        {"type": "text", "text": "이 사진의 글자를 옮겨 적어 줘."},
    ]
    try:
        text = llm.call_llm_content(PROMPT.read_text(encoding="utf-8"), content, model=config.OCR_MODEL).strip()
    except llm.LLMUnavailable as e:
        raise PhotoReadingUnavailable('지금 사진을 읽을 수 없어요. 잠시 뒤에 다시 하거나 "글자로 입력"을 써 주세요.') from e
    if len(text) < 6 or "(글자 없음)" in text:
        raise PhotoReadingUnavailable("사진에서 글자를 찾지 못했어요. 밝은 곳에서 서류가 꽉 차게 다시 찍어 주세요.")
    return text
