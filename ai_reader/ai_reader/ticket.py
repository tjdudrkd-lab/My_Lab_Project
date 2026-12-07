"""탑승권 PDF: 큰 글씨 HTML 템플릿 → PDF.

make_ticket_pdf(reservation, plan, out_path="ticket.pdf") -> Path
  같은 이름의 .html도 함께 저장돼요 (PDF 변환이 안 되는 컴퓨터에서는 HTML을 브라우저로 열어 인쇄).

PDF 변환은 컴퓨터에 있는 것을 차례로 써요:
  1) playwright (pip install playwright && playwright install chromium)
  2) Chrome / Edge / Chromium 브라우저 (윈도우 Edge는 기본 설치되어 있어 보통 이걸로 됨)
  3) wkhtmltopdf

  4) 위 도구가 하나도 없으면(서버 Docker) 브라우저 없이 직접 그려요: draw_ticket_pdf (pdf_draw.py)
     서버에 이미 깔린 한글 글꼴(fonts-noto-cjk)만 있으면 돼요. 추가 설치 없음.
     AI_PDF_ENGINE=draw 로 두면 브라우저를 찾지 않고 바로 직접 그림.
한글 글꼴마저 없으면 예전처럼 HTML만 남고 RuntimeError (D 서버는 그때 .html 주소를 돌려줌).
HTML에는 휴대폰 화면에 맞게 줄여 보이는 설정을 넣어 뒀어요.
"""

from __future__ import annotations

import html
import os
import shutil
import subprocess
from datetime import date
from pathlib import Path
from string import Template

from . import config
from .guide import _easy_prep, _facts, korean_time

TEMPLATE = Path(__file__).parent / "templates" / "ticket.html"


def _car_label(vehicle: str | None) -> str:
    """V1 → 1호차 (앱·D와 같은 표기)"""
    if not vehicle:
        return "셔틀"
    v = str(vehicle)
    return f"{v[1:]}호차" if v[:1] in ("V", "v") and v[1:].isdigit() else v


def _clock(hhmm: str | None) -> tuple[str, str]:
    """'08:40' → ('아침', '8:40')  (앱처럼 큰 숫자 + 어르신용 때 표시)"""
    if not hhmm:
        return "", "--:--"
    h, m = map(int, hhmm.split(":"))
    part = (korean_time(hhmm) or "").split(" ")[0]
    return part, f"{h if h <= 12 else h - 12}:{m:02d}"


def _short_hospital(name: str | None) -> str:
    return (name or "").replace("기독병원", "") or "병원"


_RED = "아무것도 드시지 마세요"


def _remember_items(f: dict, plan: dict) -> list[list[tuple[str, bool]]]:
    """잊지 마세요 칸: 줄마다 [(글, 강조?)]. 준비사항(쉬운 말) + 동행 + 호출형 귀가 안내.
    인쇄물은 언제 볼지 몰라 "전날"은 그대로"""
    items = []
    for p in f["prep"]:
        t = _easy_prep(p, prefix=False)
        if _RED in t:
            a, b = t.split(_RED, 1)
            items.append([(a, False), (_RED, True), (b, False)])
        else:
            items.append([(t, False)])
    if f["need_companion"]:
        items.append([("보호자", True), ("와 함께 오세요", False)])
    if not (plan.get("return_at") or ""):  # 귀가는 호출형: 진료 끝 알림을 받아야 귀가 차가 정해짐 (B)
        items.append([("진료가 끝나면 앱에서 ", False), ("진료 끝났어요", True), ("를 눌러 주세요", False)])
    return [[(t, s) for t, s in it if t] for it in items]


def ticket_fields(reservation: dict, plan: dict, today: date | None = None) -> dict:
    """탑승권에 들어갈 글 (HTML·직접 그리기 공통, 이스케이프 전)"""
    f = _facts(reservation, plan, today or date.today())
    part, clock = _clock(f["pickup_hm"])
    driver = (f"기사 {f['driver']}" + (f" {f['driver_phone']}" if f["driver_phone"] else "") + " · ") \
        if f["driver"] else ""
    return {
        "brand": config.SERVICE_NAME,
        "car": _car_label(f["vehicle"]),
        "name": f["name"] or "",
        "date": (f["date"] or "").replace("(", " ("),
        "part": part,
        "clock": clock,
        "place": f["place"] or "",
        "visit": f["visit_hm"] or "-",
        "hospital": _short_hospital(f["hospital"]),
        "department": f["department"] or "",
        "return_hm": (plan.get("return_at") or "")[11:16],  # 아래 칸은 앱처럼 24시간 (오후 혼동 방지)
        "remember": _remember_items(f, plan),
        "driver_line": driver,
        "ticket_no": f"탑승권 {plan.get('ticket_no')}" if plan.get("ticket_no") else "",
        "center_phone": config.CENTER_PHONE,
        "center_name": config.CENTER_NAME,
    }


def render_ticket_html(reservation: dict, plan: dict, today: date | None = None) -> str:
    """앱 탑승권 화면(ticket_screen.dart)과 같은 구성·색(남색·노랑)의 A5 탑승권"""
    t = ticket_fields(reservation, plan, today)
    e = lambda s: html.escape(str(s)) if s else ""  # noqa: E731

    remember = ""
    if t["remember"]:
        lis = "".join("<li>" + "".join(f"<strong>{e(x)}</strong>" if strong else e(x) for x, strong in it)
                      + "</li>" for it in t["remember"])
        remember = f'<div class="remember"><div class="mark">!</div><ul>{lis}</ul></div>'
    hosp = e(t["hospital"]) + (f"<br><small>{e(t['department'])}</small>" if t["department"] else "")
    values = {
        "brand": e(t["brand"]), "car": e(t["car"]), "name": e(t["name"]), "date": e(t["date"]),
        "part": e(t["part"]), "clock": e(t["clock"]), "place": e(t["place"]), "visit": e(t["visit"]),
        "hospital_short": hosp,
        "return_text": f"{e(t['return_hm'])}쯤" if t["return_hm"] else "진료 끝나면<br>불러요",
        "remember_box": remember,
        "driver_line": e(t["driver_line"]),
        "ticket_no": e(t["ticket_no"]),
        "center_phone": e(t["center_phone"]),
        "center_name": e(t["center_name"]),
    }
    return Template(TEMPLATE.read_text(encoding="utf-8")).substitute(values)


# 앱 색 (app/lib/app_colors.dart)
NAVY, NAVY_SOFT, NIGHT, YELLOW, YELLOW_TINT = "#0B3D91", "#1E4FA8", "#0B1F3A", "#FFC800", "#FFF4CC"
RED, INK, SUB, LINE, WHITE = "#B3261E", "#0B1F3A", "#4A5568", "#D5DDE8", "#FFFFFF"


def draw_ticket_pdf(reservation: dict, plan: dict, out_path: str | Path, today: date | None = None) -> Path:
    """브라우저 없이 탑승권 PDF를 직접 그림 (templates/ticket.html과 같은 모양, A5)"""
    from .pdf_draw import Canvas
    t = ticket_fields(reservation, plan, today)
    c = Canvas(148, 210)
    W = 148

    # 위쪽 남색 띠 + 오른쪽 위 둥근 장식
    c.rect(0, 0, W, 62, fill=NAVY)
    c.clip_rect(0, 0, W, 62)
    c.circle(135, 9, 35, fill=NAVY_SOFT)
    c.end_clip()
    c.text(10, 13.6, "내 탑승권", 17, bold=True, color=WHITE)
    c.text(138, 13.6, t["brand"], 11, bold=True, color=YELLOW, align="right")

    # 탑승권 카드
    x0, y0, cw = 9, 20.5, 130
    xi, xr = x0 + 6, x0 + cw - 6
    remember_h, rsize = 0, 15.0
    if t["remember"]:
        room = 188 - (y0 + 104.5 + 5)  # 아래 문의 칸 위까지
        while True:  # 준비사항이 아주 많으면 글자를 조금씩 줄여 한 장에
            runs_h = sum(c.rich(0, 0, 103, [(x, {"bold": s}) for x, s in it], rsize, draw=False)
                         for it in t["remember"])
            remember_h = max(runs_h, 9) + 7
            if remember_h <= room or rsize <= 10:
                break
            rsize -= 0.5
    c.rect(x0 + 0.4, y0 + 0.8, cw, 104.5, fill="#E4E9F1", r=7)  # 그림자 대신 살짝 어두운 바탕
    c.rect(x0, y0, cw, 104.5, fill=WHITE, stroke=LINE, lw=0.5, r=7)
    c.clip_rect(x0, y0, cw, 22)
    c.rect(x0, y0, cw, 30, fill=YELLOW, r=7)
    c.end_clip()
    c.text(xi, y0 + 8.3, f"{t['brand']} 셔틀", 10.5, bold=True, color=INK)
    c.text(xi, y0 + 17.5, t["car"], c.fit(t["car"], 45, 23, True), bold=True, color=INK)
    c.text(xr, y0 + 8.3, "타는 분", 10.5, bold=True, color=INK, align="right")
    who = f"{t['name']} 님"
    c.text(xr, y0 + 17.5, who, c.fit(who, 65, 20, True), bold=True, color=INK, align="right")

    # 타는 시간·장소
    c.text(xi, y0 + 32, f"{t['date']} 타는 시간", 13.5, bold=True, color=SUB)
    pw = c.text(xi, y0 + 55.5, t["part"], 22, bold=True, color=NAVY) if t["part"] else -2.5
    c.text(xi + pw + 2.5, y0 + 55.5, t["clock"], 68, bold=True, color=NAVY, spacing=-2)
    c.text(xi, y0 + 68.5, t["place"], c.fit(t["place"], cw - 12, 20, True), bold=True, color=INK)

    # 절취선
    yp = y0 + 77.5
    c.line(xi, yp, xr, yp, LINE, 0.6, dash=[0, 1.5], round_cap=True)
    c.clip_rect(x0, yp - 4, cw, 8)  # 카드 안쪽 반원만 (표 끊는 자리)
    for cx in (x0, x0 + cw):
        c.circle(cx, yp, 3.5, fill=NAVY)
    c.end_clip()

    # 진료 · 병원 · 돌아오는 차
    cols = [xi, xi + 33.7, xi + 75.3]
    yl, yv = y0 + 85, y0 + 91.5
    c.text(cols[0], yl, "진료", 11.5, color=SUB)
    c.text(cols[0], yv, t["visit"], 16, bold=True, color=INK)
    c.text(cols[1], yl, "병원", 11.5, color=SUB)
    c.text(cols[1], yv, t["hospital"], c.fit(t["hospital"], 39, 16, True), bold=True, color=INK)
    if t["department"]:
        c.text(cols[1], yv + 6, t["department"], c.fit(t["department"], 39, 11.5), color=INK)
    c.text(cols[2], yl, "돌아오는 차", 11.5, color=SUB)
    if t["return_hm"]:
        c.text(cols[2], yv, f"{t['return_hm']}쯤", 16, bold=True, color=INK)
    else:
        c.text(cols[2], yv, "진료 끝나면", 16, bold=True, color=INK)
        c.text(cols[2], yv + 7, "불러요", 16, bold=True, color=INK)

    # 잊지 마세요
    if t["remember"]:
        ry = y0 + 104.5 + 5
        c.rect(x0, ry, cw, remember_h, fill=WHITE, stroke=LINE, lw=0.5, r=5.5)
        c.circle(x0 + 9.5, ry + 8, 4.5, fill=YELLOW)
        c.text(x0 + 9.5, ry + 10.2, "!", 15, bold=True, color=INK, align="center")
        y = ry + 3.5
        for it in t["remember"]:
            y = c.rich(x0 + 22.5, y, 103, [(x, {"bold": s, "color": RED if s else INK}) for x, s in it], rsize)

    # 아래: 기사·탑승권 번호·센터 / 문의 전화
    c.line(9, 190.5, W - 9, 190.5, LINE, 0.4, dash=[1.2, 0.8])
    c.text(9, 196.3, (t["driver_line"] + t["ticket_no"]).strip(" ·"), 10, color=SUB)
    c.text(9, 201.4, t["center_name"], 10, color=SUB)
    c.text(W - 9, 201.6, f"문의 {t['center_phone']}", 15, bold=True, color=NIGHT, align="right")
    return c.save(out_path)


def _browser_candidates() -> list[str]:
    names = ["google-chrome", "google-chrome-stable", "chromium", "chromium-browser", "chrome", "msedge"]
    found = [p for n in names if (p := shutil.which(n))]
    for p in [
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
    ]:
        if os.path.exists(p):
            found.append(p)
    return found


def html_to_pdf(html_path: Path, pdf_path: Path) -> str:
    """사용한 변환 도구 이름을 돌려줌. 모두 실패하면 RuntimeError."""
    errors = []
    pdf_path.unlink(missing_ok=True)

    try:
        from playwright.sync_api import sync_playwright
        with sync_playwright() as p:
            browser = p.chromium.launch()
            page = browser.new_page()
            page.goto(html_path.resolve().as_uri())
            page.pdf(path=str(pdf_path), prefer_css_page_size=True, print_background=True)
            browser.close()
        return "playwright"
    except Exception as ex:  # 설치 안 됨, 브라우저 없음 등
        errors.append(f"playwright: {type(ex).__name__}")

    for exe in _browser_candidates():
        cmd = [exe, "--headless=new", "--disable-gpu", "--disable-dev-shm-usage",  # Docker의 작은 /dev/shm 대비
               "--no-pdf-header-footer",
               "--print-to-pdf-no-header", f"--print-to-pdf={pdf_path.resolve()}",
               html_path.resolve().as_uri()]
        if hasattr(os, "geteuid") and os.geteuid() == 0:
            cmd.insert(1, "--no-sandbox")
        try:
            subprocess.run(cmd, capture_output=True, timeout=90)
        except (OSError, subprocess.TimeoutExpired) as ex:
            errors.append(f"{exe}: {ex}")
            continue
        if pdf_path.exists() and pdf_path.stat().st_size > 0:
            return Path(exe).name
        errors.append(f"{exe}: PDF 생성 안 됨")

    if exe := shutil.which("wkhtmltopdf"):
        subprocess.run([exe, "--quiet", "--page-size", "A5", "-T", "0", "-B", "0", "-L", "0", "-R", "0",
                        "--enable-local-file-access", str(html_path), str(pdf_path)],
                       capture_output=True, timeout=90)
        if pdf_path.exists() and pdf_path.stat().st_size > 0:
            return "wkhtmltopdf"
        errors.append("wkhtmltopdf: PDF 생성 안 됨")

    raise RuntimeError("PDF 변환 도구를 찾지 못했어요. 저장된 HTML을 브라우저로 열어 'PDF로 저장'하세요. "
                       + " / ".join(errors))


def pdf_with_fallback(html_path: Path, out: Path, draw) -> Path:
    """HTML → PDF(브라우저)를 먼저 해 보고, 브라우저가 없으면(서버 Docker) draw(out)로 직접 그림.
    AI_PDF_ENGINE=draw 이면 브라우저를 건너뛰고 바로 직접 그림 (서버에서 빠르게)."""
    engine = os.environ.get("AI_PDF_ENGINE", "").lower()
    if engine != "draw":
        try:
            html_to_pdf(html_path, out)
            return out
        except RuntimeError as browser_error:
            if engine == "browser":
                raise
            err = browser_error
    else:
        err = None
    try:
        return draw(out)
    except Exception as draw_error:  # 한글 글꼴도 없을 때 → 예전처럼 HTML만 남김 (D 서버는 .html 주소를 줌)
        out.unlink(missing_ok=True)
        raise RuntimeError(f"PDF를 만들지 못했어요. 브라우저: {err} / 직접 그리기: {draw_error}") from draw_error


def make_ticket_pdf(reservation: dict, plan: dict, out_path: str | Path = "ticket.pdf",
                    today: date | None = None) -> Path:
    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    html_path = out.with_suffix(".html")
    html_path.write_text(render_ticket_html(reservation, plan, today), encoding="utf-8")
    return pdf_with_fallback(html_path, out, lambda o: draw_ticket_pdf(reservation, plan, o, today))
