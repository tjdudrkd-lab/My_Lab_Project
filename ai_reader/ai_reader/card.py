"""다음 예약 요청서 (병원 접수창구용): make_next_visit_card(senior, out_path) -> Path

어르신이 진료를 마치고 접수창구에서 다음 예약을 잡을 때 보여 주는 큰 글씨 A5 요청서예요.
예약 확인서가 아니라 접수창구 선생님이 빈칸을 채우는 양식이라, 제목·안내에 "아직 예약된 것이 아니에요"를 크게 넣었어요.
(함수 이름은 D 서버가 쓰고 있어서 make_next_visit_card 그대로)
  - 접수창구 선생님께: "셔틀이 다니는 요일·시간에 맞춰 예약해 주세요"
  - 선생님이 다음 진료일·시각·진료과·준비할 것을 적는 칸
  - 칸 이름을 영수증과 같게("다음 진료 예약", "예약 시각") 해서, 적힌 카드를 사진으로 찍으면
    read_receipt_image() / after_visit()이 그대로 읽어 다음 예약을 자동 등록할 수 있어요.

시간 범위·요일은 config.CARD_*에서 바꿔요 (B의 운행 시간과 맞춰 주세요).
"""

from __future__ import annotations

import html
from datetime import date
from pathlib import Path
from string import Template

from . import config
from .guide import korean_time
from .ticket import html_to_pdf

TEMPLATE = Path(__file__).parent / "templates" / "next_visit_card.html"


def mask_name(name: str | None) -> str:
    """카드를 잃어버려도 누군지 덜 드러나게: 김순자 → 김*자, 이훈 → 이*"""
    if not name:
        return "____"
    if len(name) <= 2:
        return name[0] + "*"
    return name[0] + "*" * (len(name) - 2) + name[-1]


def _stop_name(pickup_stop: str | None) -> str:
    if not pickup_stop:
        return "탑승 거점 ______"
    try:
        from . import backend_bridge as bridge
        return bridge.stops().get(pickup_stop, {}).get("name", pickup_stop)
    except Exception:  # B 코드 없이 쓸 때
        return pickup_stop


def _visit_date(d: str | None) -> str:
    if not d:
        return "____년 __월 __일"
    y, m, dd = d.split("-")
    return f"{y}년 {int(m)}월 {int(dd)}일"


def render_card_html(senior: dict, full_name: bool = False, visit_date: str | None = None) -> str:
    """senior: {"name": "김순자", "pickup_stop": "S1"} (users 문서나 예약 문서 그대로 넣어도 돼요)
    visit_date: 이 카드를 쓸 진료일 "YYYY-MM-DD" (예약 문서의 date). 카드를 사진으로 읽을 때 진료일이 돼요."""
    e = lambda s: html.escape(str(s))  # noqa: E731
    name = senior.get("name") or senior.get("senior_name")
    return Template(TEMPLATE.read_text(encoding="utf-8")).substitute(
        name=e(name if full_name and name else mask_name(name)),
        stop=e(_stop_name(senior.get("pickup_stop"))),
        hospital=e(next(iter(config.HOSPITALS))),
        visit_date=e(_visit_date(visit_date or senior.get("date"))),
        service=e(config.SERVICE_NAME),
        days=e(config.CARD_DAYS),
        time_from=e(korean_time(config.CARD_TIME_FROM)),
        time_to=e(korean_time(config.CARD_TIME_TO)),
        closed_note=e(config.CARD_CLOSED_NOTE),
        return_note=e(config.CARD_RETURN_NOTE),
        center_phone=e(config.CENTER_PHONE),
        center_name=e(config.CENTER_NAME),
    )


def make_next_visit_card(senior: dict, out_path: str | Path = "next_visit_card.pdf",
                         full_name: bool = False, visit_date: str | None = None) -> Path:
    """PDF 경로를 돌려줌. 같은 이름의 .html도 저장 (PDF 변환 도구가 없으면 HTML을 열어 인쇄)."""
    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    html_path = out.with_suffix(".html")
    html_path.write_text(render_card_html(senior, full_name, visit_date), encoding="utf-8")
    html_to_pdf(html_path, out)
    return out
