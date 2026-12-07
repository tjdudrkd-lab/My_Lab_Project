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
from pathlib import Path
from string import Template

from . import config
from .guide import korean_time
from .ticket import pdf_with_fallback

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


def card_fields(senior: dict, full_name: bool = False, visit_date: str | None = None) -> dict:
    """요청서에 들어갈 글 (HTML·직접 그리기 공통, 이스케이프 전)"""
    name = senior.get("name") or senior.get("senior_name")
    return {
        "name": name if full_name and name else mask_name(name),
        "stop": _stop_name(senior.get("pickup_stop")),
        "hospital": next(iter(config.HOSPITALS)),
        "visit_date": _visit_date(visit_date or senior.get("date")),
        "service": config.SERVICE_NAME,
        "days": config.CARD_DAYS,
        "time_from": korean_time(config.CARD_TIME_FROM),
        "time_to": korean_time(config.CARD_TIME_TO),
        "closed_note": config.CARD_CLOSED_NOTE,
        "return_note": config.CARD_RETURN_NOTE,
        "center_phone": config.CENTER_PHONE,
        "center_name": config.CENTER_NAME,
    }


def render_card_html(senior: dict, full_name: bool = False, visit_date: str | None = None) -> str:
    """senior: {"name": "김순자", "pickup_stop": "S1"} (users 문서나 예약 문서 그대로 넣어도 돼요)
    visit_date: 이 카드를 쓸 진료일 "YYYY-MM-DD" (예약 문서의 date). 카드를 사진으로 읽을 때 진료일이 돼요."""
    f = card_fields(senior, full_name, visit_date)
    return Template(TEMPLATE.read_text(encoding="utf-8")).substitute({k: html.escape(str(v)) for k, v in f.items()})


def draw_card_pdf(senior: dict, out_path: str | Path, full_name: bool = False,
                  visit_date: str | None = None) -> Path:
    """브라우저 없이 요청서 PDF를 직접 그림 (templates/next_visit_card.html과 같은 모양, A5)"""
    from .pdf_draw import Canvas
    from .ticket import INK, LINE, NAVY, NIGHT, SUB, WHITE, YELLOW, YELLOW_TINT
    AMBER = "#8A5D00"
    f = card_fields(senior, full_name, visit_date)
    c = Canvas(148, 210)
    L, R = 9, 139
    W = R - L

    # 제목 + 태그
    c.text(L, 17.7, "다음 예약 요청서", 25, bold=True, color=NAVY, spacing=-0.5)
    tag = "빈칸을 채워 주세요"
    tw = c.width(tag, 11, True)
    c.rect(R - tw - 7, 10.1, tw + 7, 8.6, fill=YELLOW, r=4.3)
    c.text(R - 3.5, 16, tag, 11, bold=True, color=INK, align="right")
    y = 23.8

    # 안내
    y = c.rich(L, y, W, [("아직 예약된 것이 아니에요.", {"bold": True, "color": INK}),
                         (" 진료가 끝나면 접수창구에 보여 주세요.\n선생님이 다음 예약을 잡고 아래 빈칸을 적어 주시면 돼요.", {})],
               12.5, lh=1.5, color=SUB)
    y += 2.5
    c.line(L, y, R, y, LINE, 0.5)
    y += 3.5
    y = c.rich(L, y, W, [(f"{f['hospital']} 접수창구 선생님께", {"bold": True, "color": NAVY})], 12, lh=1.45)
    y += 3
    y = c.rich(L, y, W, [(f["name"], {"bold": True, "size": 15}),
                         (f" 어르신 · {f['stop']} · 진료일 {f['visit_date']}\n외래 동행 셔틀 ", {}),
                         (f["service"], {"bold": True, "size": 15}),
                         ("을 타고 오시는 분이에요. 셔틀 시간에 맞춰 예약해 주세요.", {})], 12.5, lh=1.5, color=INK)
    y += 3

    # 셔틀 시간 부탁 (노란 칸)
    ask = [(f"{f['days']} {f['time_from']} ~ {f['time_to']}", {"bold": True, "color": NAVY}),
           (f" 사이 예약이 가장 좋아요.\n{f['closed_note']} 진료가 끝나면 {f['return_note']}", {})]
    h = c.rich(L + 4, 0, W - 8, ask, 12.5, lh=1.5, draw=False) + 5
    c.rect(L, y, W, h, fill=YELLOW_TINT, r=3)
    c.rich(L + 4, y + 2.5, W - 8, ask, 12.5, lh=1.5, color=INK)
    y += h + 3

    # 접수창구에서 적는 칸 (칸 이름은 영수증과 같게: 사진으로 다시 읽기 위해)
    top = y
    xi, xr = L + 4, R - 4
    y += 3
    c.text(xi, y + 4.8, "✎ 접수창구에서 적어 주세요" if c.has("✎", True) else "접수창구에서 적어 주세요",
           13, bold=True, color=AMBER)
    y += 6.3 + 2.5

    def blank(x, w, yy):
        c.rect(x, yy, w, 9, fill=YELLOW_TINT, r=1.5)
        c.line(x, yy + 9, x + w, yy + 9, AMBER, 0.5)

    def row(label, parts):
        """parts: 'B'(빈칸) 또는 (글, 크기). 빈칸은 남은 폭을 나눠 가짐"""
        nonlocal y
        base = y + 7.6
        c.text(xi, base, label, 13.5, bold=True, color=INK)
        x = xi + 30 + 2
        fixed = sum(c.width(p[0], p[1], True) + 2 for p in parts if p != "B")
        nb = parts.count("B")
        bw = (xr - x - fixed - 2 * (nb - 1)) / nb
        for p in parts:
            if p == "B":
                blank(x, bw, y); x += bw + 2
            else:
                x += c.text(x, base, p[0], p[1], bold=True, color=SUB) + 2
        y += 9 + 3

    row("다음 진료 예약", ["B", ("월", 13.5), "B", ("일", 13.5)])
    row("예약 시각", ["B", ("시", 13.5), "B", ("분", 13.5), ("(24시간, 예: 14시)", 10.5)])
    row("진료과", ["B"])
    row("준비할 것", ["B"])

    def check(x, base, label):
        c.rect(x, base - 3.9, 4.5, 4.5, fill=WHITE, stroke=INK, lw=0.45, r=0.8)
        return x + 5.7 + c.text(x + 5.7, base, label, 12.5, color=INK)

    lh = 12.5 / 72 * 25.4 * 1.8
    base = y + lh * 0.65
    x = check(xi, base, "금식 필요")
    check(x + 3, base, "보호자 동반 필요")
    check(xi, base + lh, "수면·마취·눈동자 키우는 검사 (혼자 귀가 어려움)")
    y += 2 * lh + 2.5
    c.rect(L, top, W, y - top, stroke=YELLOW, lw=0.7, r=4, dash=[1.6, 1.0])

    # 아래: 사진 보내기 안내 / 운영센터
    c.line(L, 188.6, R, 188.6, LINE, 0.4, dash=[1.2, 0.8])
    c.rich(L, 190.6, 95, [("빈칸이 채워지면 ", {}), ("사진을 찍어 앱에 보내 주세요.", {"bold": True, "color": NAVY}),
                          ("\n그때 다음 셔틀 예약이 돼요.", {})], 11.5, lh=1.45, color=INK)
    c.text(R, 195.5, f["center_name"], 10, color=SUB, align="right")
    c.text(R, 201.6, f["center_phone"], 14, bold=True, color=NIGHT, align="right")
    return c.save(out_path)


def make_next_visit_card(senior: dict, out_path: str | Path = "next_visit_card.pdf",
                         full_name: bool = False, visit_date: str | None = None) -> Path:
    """PDF 경로를 돌려줌. 같은 이름의 .html도 저장.
    PDF는 브라우저로 만들고, 브라우저가 없으면(서버) 직접 그려요 (ticket.pdf_with_fallback)."""
    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    html_path = out.with_suffix(".html")
    html_path.write_text(render_card_html(senior, full_name, visit_date), encoding="utf-8")
    return pdf_with_fallback(html_path, out, lambda o: draw_card_pdf(senior, o, full_name, visit_date))
