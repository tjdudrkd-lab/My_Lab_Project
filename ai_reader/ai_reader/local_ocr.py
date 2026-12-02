"""사진 → 글자 (API 없이): 무료 OCR 프로그램 Tesseract(한국어) 로 읽어요.

  ocr_image(image_bytes) -> str      사진 속 글자 (해석은 read_text / read_receipt 가 그대로 맡음)
  ocr_image_detail(image_bytes)      {"text", "unsure": 자신 없게 읽은 숫자 낱말} → 서버가 '확인 필요'로
  ocr_available() -> bool            이 컴퓨터(서버)에 tesseract + 한국어(kor) 가 있는지

LLM 키가 있으면 ocr.py 가 LLM 으로 읽고, 키가 없으면 이것을 써요 (ocr.image_to_text 참고).
LLM 보다 글씨가 흐리거나 구겨진 사진에 약해서, 읽은 결과는 규칙 판독의 검증을 똑같이 거치고
이상하면 '확인 필요'가 되어 운영자가 고쳐요.

전처리 (opencv 가 있으면): 회색 → 작은 사진 확대 → 기울기 바로잡기.
읽은 뒤: 날짜·시각 자리의 흔한 OCR 실수만 고침 (118 20일 → 11월 20일, 30% → 30분, 런주 → 원주 등).
설치: 윈도우는 UB-Mannheim tesseract 설치 파일 (한국어 선택), 리눅스는 apt install tesseract-ocr tesseract-ocr-kor.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile
from functools import lru_cache
from pathlib import Path

LANGS = os.environ.get("OCR_LANGS", "kor+eng")
TIMEOUT = 60
_WIN_PATHS = [r"C:\Program Files\Tesseract-OCR\tesseract.exe", r"C:\Program Files (x86)\Tesseract-OCR\tesseract.exe"]


@lru_cache(maxsize=1)
def _tesseract() -> str | None:
    exe = os.environ.get("TESSERACT_CMD") or shutil.which("tesseract")
    if not exe:
        exe = next((p for p in _WIN_PATHS if Path(p).exists()), None)
    return exe


@lru_cache(maxsize=1)
def ocr_available() -> bool:
    exe = _tesseract()
    if not exe:
        return False
    try:
        out = subprocess.run([exe, "--list-langs"], capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return False
    return "kor" in (out.stdout + out.stderr).split()


# ---------------------------------------------------------------- 전처리

def _prepare(data: bytes) -> bytes:
    """opencv 가 있으면 사진을 OCR 하기 좋게. 없거나 실패하면 원본 그대로."""
    try:
        import cv2
        import numpy as np
    except ImportError:
        return data
    img = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_GRAYSCALE)
    if img is None:
        return data
    h, w = img.shape
    long_side = max(h, w)
    if long_side < 2200:  # 글자가 작으면 크게 (Tesseract 는 글자 높이 30px 안팎을 좋아함)
        f = 2200 / long_side
        img = cv2.resize(img, None, fx=f, fy=f, interpolation=cv2.INTER_CUBIC)
    elif long_side > 3200:  # 너무 크면 느리기만 함
        f = 3200 / long_side
        img = cv2.resize(img, None, fx=f, fy=f, interpolation=cv2.INTER_AREA)
    # (그림자 지우기·이진화는 시험에서 오히려 정확도를 떨어뜨려 쓰지 않음 → tests/run_photo_eval.py)
    img = _deskew(img, cv2, np)
    ok, buf = cv2.imencode(".png", img)
    return buf.tobytes() if ok else data


def _deskew(img, cv2, np):
    """글자 줄이 기운 각도(±15°)를 찾아 바로 세움."""
    ink = cv2.threshold(img, 0, 255, cv2.THRESH_BINARY_INV + cv2.THRESH_OTSU)[1]
    # 글자를 가로로 이어 줄 모양으로 → 줄의 기울기
    lines = cv2.morphologyEx(ink, cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_RECT, (40, 3)))
    cnts = cv2.findContours(lines, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)[0]
    angles, weights = [], []
    for c in cnts:
        (cx, cy), (rw, rh), a = cv2.minAreaRect(c)
        if rw < rh:
            rw, rh, a = rh, rw, a - 90
        if rw > 120 and rh < rw / 4:  # 길쭉한 것만 (글자 줄)
            if a < -45:
                a += 90
            elif a > 45:
                a -= 90
            if abs(a) <= 15:
                angles.append(a)
                weights.append(rw)
    if not angles:
        return img
    ang = float(np.average(angles, weights=weights))
    if abs(ang) < 0.3:
        return img
    h, w = img.shape
    m = cv2.getRotationMatrix2D((w / 2, h / 2), ang, 1.0)
    return cv2.warpAffine(img, m, (w, h), flags=cv2.INTER_CUBIC, borderValue=255)


# ---------------------------------------------------------------- 읽기 + 흔한 OCR 실수 고치기

_FIXES = [
    (re.compile(r"(?<=\d)[Oo](?=\d)"), "0"),      # 1O:30 → 10:30
    (re.compile(r"(?<=\d)[lI|](?=\d)"), "1"),     # 2l → 21
    (re.compile(r"(?<=\d)\s*[;：]\s*(?=\d{2})"), ":"),  # 10;30 → 10:30
    (re.compile(r"(?<=\d) (?=[년월일시분])"), ""),  # 12 월 → 12월
    # 병원 이름 첫 글자·띄어쓰기 (원 → 런/련/윈/뭔)
    (re.compile(r"[런련윈뭔웬](?=주\s*(세브란스|기독))"), "원"),
    (re.compile(r"(세브란스기|원주기)\s+(?=독)"), r"\1"),
    # 오전·오후·시
    (re.compile(r"오[젼졘천견](?=\s|\d)"), "오전"),
    (re.compile(r"오[흐후호](?=\s|\d)"), "오후"),
    (re.compile(r"(?<=\d)[서사](?=\s|$|[.,)])", re.M), "시"),
    # 2026 + 년이 4로: "20264 11월" → "2026년 11월"
    (re.compile(r"(?<!\d)(20[2-3]\d)[4f](?=\s*\d{1,2}\s*[월8원])"), r"\1년"),
    (re.compile(r"[ \t]+"), " "),
]
# 월: 1~12 뒤 '월'이 8/원으로 읽힘. 바로 뒤에 날(1~31)이 와야 고침: "118 20일" → "11월 20일"
_MONTH = re.compile(r"(?<![\d.:/-])(1[0-2]|[1-9])[8원](?=\s*(\d{1,2})\s*([일%84]|\(|\s|$))", re.M)
# 일: '월' 바로 뒤 숫자 끝의 8/%/4/2 가 '일': "11월 218" → "11월 21일", "12월 32" → "12월 3일"
#     (붙은 채로는 날짜가 안 될 때(32 이상)나 % 일 때만. "12월 24" 처럼 진짜 날일 수 있으면 그대로)
_DAY = re.compile(r"(?<=월)(\s*)(\d{1,2})([8%42])(?=[\s(]|$)", re.M)
# 분: "시 30%" → "시 30분", "30% 전까지" → "30분 전까지"
_MIN = re.compile(r"(?:(?<=시\s)|(?<=시))(\d{1,2})%|(\d{1,2})%(?=\s*(전|후|뒤))")
# 줄바꿈으로 잘린 날짜·시각 잇기: "12월 / 17일", "오전 / 9시"
_JOIN = re.compile(r"(\d{1,2}월|오전|오후)\s*\n\s*(?=\d)")


def _day(m):
    sp, num, ch = m.groups()
    whole_ok = ch != "%" and 1 <= int(num + ch) <= 31
    return f"{sp}{num}일" if (1 <= int(num) <= 31 and not whole_ok) else m.group(0)


def clean_text(text: str) -> str:
    """OCR 결과의 흔한 실수 고치기. 날짜·시각·병원 이름 자리만 좁게 고침."""
    for pat, rep in _FIXES:
        text = pat.sub(rep, text)
    lines = [l.strip(" ㆍ·•-|") for l in text.splitlines()]
    text = "\n".join(l for l in lines if l)
    text = _JOIN.sub(r"\1 ", text)
    text = _MONTH.sub(r"\1월", text)
    text = _DAY.sub(_day, text)
    text = _MIN.sub(lambda m: f"{m.group(1) or m.group(2)}분", text)
    return text


UNSURE_CONF = 70  # 숫자가 든 낱말의 OCR 자신감(0~100)이 이보다 낮으면 '흐림'으로 봄


def ocr_image_detail(data: bytes) -> dict:
    """사진 바이트 → {"text": 글자, "unsure": [자신 없게 읽은 숫자 낱말]}. tesseract 가 없으면 RuntimeError.

    글자는 tesseract 기본 출력(띄어쓰기가 정확)으로, 자신감 점수는 tsv 출력으로 따로 읽어요.
    unsure 가 있으면 날짜·시각이 틀렸을 수 있으니, 받는 쪽(서버)이 '확인 필요'로 돌려요.
    (시험: '오후 1시 20분'의 '분'을 '='로 읽은 낱말 "20=" 이 44점 → 1시로 확정될 뻔한 것을 막음)
    """
    exe = _tesseract()
    if not exe:
        raise RuntimeError("tesseract 가 없어요")
    prepared = _prepare(data)
    with tempfile.TemporaryDirectory() as d:
        src = Path(d) / "in.png"
        src.write_bytes(prepared)
        base = [exe, str(src), "stdout", "-l", LANGS, "--psm", "6"]
        out = subprocess.run(base + ["-c", "preserve_interword_spaces=1"], capture_output=True, timeout=TIMEOUT)
        tsv = subprocess.run(base + ["tsv"], capture_output=True, timeout=TIMEOUT).stdout.decode("utf-8", "replace")
    text = out.stdout.decode("utf-8", errors="replace")
    if out.returncode != 0 and not text.strip():
        raise RuntimeError(out.stderr.decode("utf-8", errors="replace")[-300:])
    unsure = []
    for row in tsv.splitlines()[1:]:
        c = row.split("\t")
        if len(c) >= 12 and c[11].strip() and 0 <= float(c[10]) < UNSURE_CONF and any(ch.isdigit() for ch in c[11]):
            unsure.append(c[11].strip())
    return {"text": clean_text(text), "unsure": unsure}


def ocr_image(data: bytes) -> str:
    """사진 바이트 → 글자."""
    return ocr_image_detail(data)["text"]
