"""음성 안내: make_voice(text, out_path) -> Path

어르신 안내 문구를 음성 파일로 만들어요. 설치된 엔진을 차례로 시도해요.
  1) edge-tts  (pip install edge-tts)  자연스러운 한국어 목소리, 인터넷 필요, 무료  → .mp3
  2) gTTS      (pip install gTTS)      구글 번역 목소리, 인터넷 필요, 무료       → .mp3
  3) pyttsx3   (pip install pyttsx3)   인터넷 없이 컴퓨터 목소리 사용             → .wav
               윈도우 한국어판에는 한국어 목소리(Heami)가 기본으로 있어요.
"""

from __future__ import annotations

import re
from pathlib import Path

# 어르신이 알아듣기 쉽게 조금 천천히
EDGE_VOICE = "ko-KR-SunHiNeural"
EDGE_RATE = "-15%"
PYTTSX3_RATE = 150


def tts_text(text: str) -> str:
    """화면용 문구를 읽기 좋은 문장으로 (기호 제거, 전화번호는 숫자 하나씩)"""
    t = re.sub(r"[·•※\[\]()]", " ", text)
    t = re.sub(r"(\d{2,4})-(\d{3,4})-(\d{4})",
               lambda m: " ".join(" ".join(g) for g in m.groups()), t)
    t = re.sub(r"\n+", ". ", t)
    t = re.sub(r"\.\s*\.", ".", t)
    return re.sub(r"\s+", " ", t).strip()


def _edge(text, out):
    import asyncio
    import edge_tts
    out = out.with_suffix(".mp3")

    async def run():
        await edge_tts.Communicate(text, EDGE_VOICE, rate=EDGE_RATE).save(str(out))
    asyncio.run(run())
    return out


def _gtts(text, out):
    from gtts import gTTS
    out = out.with_suffix(".mp3")
    gTTS(text, lang="ko").save(str(out))
    return out


def _pyttsx3(text, out):
    import pyttsx3
    out = out.with_suffix(".wav")
    engine = pyttsx3.init()
    for v in engine.getProperty("voices"):
        info = f"{v.id} {v.name} {getattr(v, 'languages', '')}".lower()
        if "ko" in info or "korean" in info or "heami" in info:
            engine.setProperty("voice", v.id)
            break
    else:
        raise RuntimeError("한국어 목소리가 설치되어 있지 않음")
    engine.setProperty("rate", PYTTSX3_RATE)
    engine.save_to_file(text, str(out))
    engine.runAndWait()
    return out


ENGINES = {"edge": _edge, "gtts": _gtts, "pyttsx3": _pyttsx3}


def make_voice(text: str, out_path: str | Path = "voice.mp3", engine: str = "auto") -> Path:
    """음성 파일 경로를 돌려줌 (엔진에 따라 확장자가 .mp3 또는 .wav)."""
    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    spoken = tts_text(text)
    order = list(ENGINES) if engine == "auto" else [engine]
    errors = []
    for name in order:
        try:
            path = ENGINES[name](spoken, out)
            if path.exists() and path.stat().st_size > 0:
                return path
            errors.append(f"{name}: 파일이 비어 있음")
        except ImportError:
            errors.append(f"{name}: 설치 안 됨")
        except Exception as ex:  # 네트워크 오류 등
            errors.append(f"{name}: {type(ex).__name__}: {ex}")
    raise RuntimeError("음성을 만들지 못했어요. `pip install edge-tts` 후 다시 실행하세요. "
                       + " / ".join(errors))
