"""LLM 호출 한 곳에 모으기. 다른 회사 API로 바꾸려면 call_llm()만 고치면 돼요.
외부 패키지 없이 표준 라이브러리만 사용해요."""

from __future__ import annotations

import json
import re
import urllib.error
import urllib.request

from . import config


class LLMUnavailable(Exception):
    """키가 없거나, 네트워크 오류, 응답 형식 오류 → 호출한 쪽에서 규칙 기반으로 대체"""


def available() -> bool:
    return bool(config.LLM_API_KEY)


def _post(body: dict) -> dict:
    if not config.LLM_API_KEY:
        raise LLMUnavailable("ANTHROPIC_API_KEY 환경변수가 없음")
    req = urllib.request.Request(
        f"{config.LLM_BASE_URL}/v1/messages",
        data=json.dumps(body).encode("utf-8"),
        headers={
            "x-api-key": config.LLM_API_KEY,
            "anthropic-version": "2023-06-01",
            "content-type": "application/json",
            # 기본 'Python-urllib' 이름은 일부 API 게이트웨이(MonoRouter 등)가 막아서(403 · error code 1010) 우리 이름을 밝힘
            "user-agent": "hangeoleum-ai-reader/1.0",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=config.LLM_TIMEOUT) as resp:
            return json.load(resp)
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        raise LLMUnavailable(f"LLM 호출 실패: {e}") from e


def call_llm(system: str, user: str, max_tokens: int = 1200) -> str:
    data = _post({
        "model": config.LLM_MODEL,
        "max_tokens": max_tokens,
        "system": system,
        "messages": [{"role": "user", "content": user}],
    })
    return "".join(b.get("text", "") for b in data.get("content", []))


def call_llm_content(system: str, content: list, max_tokens: int = 2000, model: str | None = None) -> str:
    """사진처럼 글자가 아닌 입력용. content = [{"type": "image", ...}, {"type": "text", ...}]"""
    data = _post({
        "model": model or config.LLM_MODEL,
        "max_tokens": max_tokens,
        "system": system,
        "messages": [{"role": "user", "content": content}],
    })
    return "".join(b.get("text", "") for b in data.get("content", []))


def call_messages(system: str, messages: list, tools: list, max_tokens: int = 2000) -> dict:
    """함수 호출(tool use)용. 응답 전체를 돌려줌: {"content": [...], "stop_reason": ...}"""
    return _post({
        "model": config.MANAGER_MODEL,
        "max_tokens": max_tokens,
        "system": system,
        "messages": messages,
        "tools": tools,
    })


def call_llm_json(system: str, user: str) -> dict:
    text = call_llm(system, user)
    m = re.search(r"\{.*\}", text, re.S)
    if not m:
        raise LLMUnavailable("응답에 JSON이 없음")
    try:
        return json.loads(m.group(0))
    except json.JSONDecodeError as e:
        raise LLMUnavailable(f"JSON 해석 실패: {e}") from e
