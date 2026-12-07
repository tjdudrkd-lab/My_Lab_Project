"""탑승권 PDF: 큰 글씨 HTML 템플릿 → PDF.

make_ticket_pdf(reservation, plan, out_path="ticket.pdf") -> Path
  같은 이름의 .html도 함께 저장돼요 (PDF 변환이 안 되는 컴퓨터에서는 HTML을 브라우저로 열어 인쇄).

PDF 변환은 컴퓨터에 있는 것을 차례로 써요:
  1) playwright (pip install playwright && playwright install chromium)
  2) Chrome / Edge / Chromium 브라우저 (윈도우 Edge는 기본 설치되어 있어 보통 이걸로 됨)
  3) wkhtmltopdf

서버(Docker)에는 브라우저가 없어 PDF를 못 만들고 HTML만 남아요 (D 서버는 그때 .html 주소를 돌려줌).
서버에서도 PDF를 만들려면 backend/Dockerfile의 apt-get install 줄에 chromium 을 넣으면 돼요
(docs/for_D_server.md "PDF" 참고). HTML에는 휴대폰 화면에 맞게 줄여 보이는 설정을 넣어 뒀어요.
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


def render_ticket_html(reservation: dict, plan: dict, today: date | None = None) -> str:
    """앱 탑승권 화면(ticket_screen.dart)과 같은 구성·색(남색·노랑)의 A5 탑승권"""
    f = _facts(reservation, plan, today or date.today())
    e = lambda s: html.escape(str(s)) if s else ""  # noqa: E731

    # 잊지 마세요: 준비사항(쉬운 말) + 동행. 인쇄물은 언제 볼지 몰라 "전날"은 그대로
    items = [e(_easy_prep(p, prefix=False)).replace("아무것도 드시지 마세요", "<strong>아무것도 드시지 마세요</strong>")
             for p in f["prep"]]
    if f["need_companion"]:
        items.append("<strong>보호자</strong>와 함께 오세요")
    if not (plan.get("return_at") or ""):  # 귀가는 호출형: 진료 끝 알림을 받아야 귀가 차가 정해짐 (B)
        items.append("진료가 끝나면 앱에서 <strong>진료 끝났어요</strong>를 눌러 주세요")
    remember = ""
    if items:
        lis = "".join(f"<li>{x}</li>" for x in items)
        remember = f'<div class="remember"><div class="mark">!</div><ul>{lis}</ul></div>'

    part, clock = _clock(f["pickup_hm"])
    ret = (plan.get("return_at") or "")[11:16]
    hosp = e(_short_hospital(f["hospital"])) + (f"<br><small>{e(f['department'])}</small>" if f["department"] else "")
    driver = f"기사 {e(f['driver'])}" + (f" {e(f['driver_phone'])}" if f["driver_phone"] else "") + " · " \
        if f["driver"] else ""
    values = {
        "brand": e(config.SERVICE_NAME),
        "car": e(_car_label(f["vehicle"])),
        "name": e(f["name"]),
        "date": e((f["date"] or "").replace("(", " (")),
        "part": e(part),
        "clock": e(clock),
        "place": e(f["place"]),
        "visit": e(f["visit_hm"] or "-"),
        "hospital_short": hosp,
        "return_text": f"{e(ret)}쯤" if ret else "진료 끝나면<br>불러요",  # 아래 칸은 앱처럼 24시간 (오후 혼동 방지)
        "remember_box": remember,
        "driver_line": driver,
        "ticket_no": f"탑승권 {e(plan.get('ticket_no'))}" if plan.get("ticket_no") else "",
        "center_phone": e(config.CENTER_PHONE),
        "center_name": e(config.CENTER_NAME),
    }
    return Template(TEMPLATE.read_text(encoding="utf-8")).substitute(values)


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


def make_ticket_pdf(reservation: dict, plan: dict, out_path: str | Path = "ticket.pdf",
                    today: date | None = None) -> Path:
    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    html_path = out.with_suffix(".html")
    html_path.write_text(render_ticket_html(reservation, plan, today), encoding="utf-8")
    html_to_pdf(html_path, out)
    return out
