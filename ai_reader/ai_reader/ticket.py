"""탑승권 PDF: 큰 글씨 HTML 템플릿 → PDF.

make_ticket_pdf(reservation, plan, out_path="ticket.pdf") -> Path
  같은 이름의 .html도 함께 저장돼요 (PDF 변환이 안 되는 컴퓨터에서는 HTML을 브라우저로 열어 인쇄).

PDF 변환은 컴퓨터에 있는 것을 차례로 써요:
  1) playwright (pip install playwright && playwright install chromium)
  2) Chrome / Edge / Chromium 브라우저 (윈도우 Edge는 기본 설치되어 있어 보통 이걸로 됨)
  3) wkhtmltopdf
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
from .guide import _easy_prep, _facts

TEMPLATE = Path(__file__).parent / "templates" / "ticket.html"


def render_ticket_html(reservation: dict, plan: dict, today: date | None = None) -> str:
    f = _facts(reservation, plan, today or date.today())
    e = lambda s: html.escape(str(s)) if s else ""  # noqa: E731

    must = [_easy_prep(p, prefix=False) for p in f["prep"]]  # 인쇄물은 언제 볼지 몰라 "전날" 그대로
    must_box = ""
    if must:
        items = "".join(f"<li>{e(m)}</li>" for m in must)
        must_box = f'<div class="must"><h2>꼭 지켜 주세요</h2><ul>{items}</ul></div>'

    driver = ""
    if f["driver"]:
        driver = f"기사 {e(f['driver'])}" + (f" · 차량 {e(f['vehicle'])}" if f["vehicle"] else "") + \
                 (f" · {e(f['driver_phone'])}" if f["driver_phone"] else "")
        driver = f"<div>{driver}</div>"

    values = {
        "name": e(f["name"]),
        "ticket_no": e(plan.get("ticket_no") or ""),
        "date": e(f["date"]),
        "pickup": e(f["pickup"]),
        "place": e(f["place"]),
        "hospital": e(f["hospital"]),
        "department": e(f["department"]),
        "visit": e(f["visit"]),
        "purpose": e(f["purpose"]),
        "return_row": f'<div class="row"><b>귀가</b>{e(f["return"])}쯤 집 도착</div>' if f["return"] else "",
        "companion_row": '<div class="row"><span class="badge">보호자와 함께 가세요</span></div>'
        if f["need_companion"] else "",
        "must_box": must_box,
        "driver_line": driver,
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
        cmd = [exe, "--headless=new", "--disable-gpu", "--no-pdf-header-footer",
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
