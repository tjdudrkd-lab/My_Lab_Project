"""브라우저 없는 서버에서도 탑승권·다음 예약 요청서 PDF가 나오는지 (2026-12-07)

서버(Docker)에는 브라우저가 없어 HTML → PDF 변환이 안 돼요. 그때 pdf_draw로 직접 그리는지,
한글 글꼴마저 없으면 예전처럼 RuntimeError + HTML만 남는지(D 서버가 .html 주소로 넘어감) 확인해요.

  python -m unittest tests.test_pdf_draw
"""

import re
import sys
import tempfile
import unittest
import zlib
from datetime import date
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from ai_reader import card, make_next_visit_card, make_ticket_pdf, pdf_draw, ticket  # noqa: E402

try:
    pdf_draw.font_paths()
    HAS_FONT = True
except pdf_draw.FontNotFound:
    HAS_FONT = False

RES = {"senior_name": "김순자", "visit_date": "2026-12-10", "visit_time": "10:30",
       "hospital": "원주세브란스기독병원", "department": "소화기내과",
       "prep": ["전날 밤 9시부터 금식"], "need_companion": True}
PLAN = {"pickup_at": "2026-12-10T08:40", "pickup_place": "부론면 마을회관 앞",
        "return_at": "2026-12-10T14:30", "vehicle_no": "V1", "ticket_no": "T-1210-0001"}
NO_BROWSER = mock.patch.object(ticket, "html_to_pdf", side_effect=RuntimeError("브라우저 없음"))


def pdf_text_codes(path: Path) -> str:
    """PDF 안의 ToUnicode에 적힌 글자들 (글자 복사·검색이 되는지)"""
    raw = path.read_bytes()
    out = []
    for m in re.finditer(rb"stream\n(.*?)\nendstream", raw, re.S):
        try:
            s = zlib.decompress(m.group(1)).decode("latin-1")
        except zlib.error:
            continue
        for h in re.findall(r"<[0-9A-F]{2}> <([0-9A-F]{4,})>", s):
            out.append(bytes.fromhex(h).decode("utf-16-be"))
    return "".join(out)


@unittest.skipUnless(HAS_FONT, "한글 글꼴(fonts-noto-cjk 등)이 없는 컴퓨터")
class DrawWithoutBrowser(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp())

    def check_pdf(self, path: Path, words):
        self.assertEqual(path.suffix, ".pdf")
        data = path.read_bytes()
        self.assertTrue(data.startswith(b"%PDF-"))
        self.assertTrue(data.rstrip().endswith(b"%%EOF"))
        self.assertLess(len(data), 400_000)  # 쓴 글자만 넣어 작게
        chars = pdf_text_codes(path)
        for w in words:
            for ch in w.replace(" ", ""):
                self.assertIn(ch, chars, f"'{ch}' ({w})가 PDF에 없음")

    def test_ticket_pdf_on_server(self):
        with NO_BROWSER:
            out = make_ticket_pdf(RES, PLAN, self.dir / "ticket.pdf", today=date(2026, 12, 7))
        self.check_pdf(out, ["김순자 님", "1호차", "8:40", "부론면 마을회관 앞", "14:30쯤", "아무것도 드시지 마세요"])
        self.assertTrue((self.dir / "ticket.html").exists())  # HTML도 그대로 남김

    def test_ticket_call_return(self):
        plan = dict(PLAN, return_at=None)
        with NO_BROWSER:
            out = make_ticket_pdf(RES, plan, self.dir / "ticket.pdf", today=date(2026, 12, 7))
        self.check_pdf(out, ["진료 끝나면", "불러요", "진료 끝났어요"])

    def test_draws_without_asking_browser(self):
        """브라우저가 있어도 직접 그림 (한글 글꼴 없는 컴퓨터의 브라우저가 한글을 빼먹던 문제, 12/7)"""
        with mock.patch.object(ticket, "html_to_pdf") as browser:
            make_ticket_pdf(RES, PLAN, self.dir / "ticket.pdf", today=date(2026, 12, 7))
            make_next_visit_card({"name": "김순자"}, self.dir / "card.pdf")
        browser.assert_not_called()

    def test_browser_only_when_asked(self):
        with mock.patch.dict("os.environ", {"AI_PDF_ENGINE": "browser"}), \
                mock.patch.object(ticket, "html_to_pdf") as browser:
            make_ticket_pdf(RES, PLAN, self.dir / "ticket.pdf", today=date(2026, 12, 7))
        browser.assert_called_once()

    def test_bundled_font_first(self):
        """A 폴더에 넣은 글꼴을 먼저 씀 → 컴퓨터에 한글 글꼴이 없어도 됨. 한글 11,172자 모두 있음"""
        reg, bold = pdf_draw.font_paths()
        self.assertTrue(reg.endswith("HangeoreumSans-Regular.otf"))
        self.assertTrue(bold.endswith("HangeoreumSans-Bold.otf"))
        for path in (reg, bold):
            f = pdf_draw.load_font(path)
            self.assertEqual([c for c in range(0xAC00, 0xD7A4) if f.gid(chr(c)) == 0], [])

    def test_card_pdf_on_server(self):
        with NO_BROWSER:
            out = make_next_visit_card({"name": "김순자"}, self.dir / "card.pdf", visit_date="2026-12-10")
        # 칸 이름은 영수증과 같아야 사진으로 다시 읽힘
        self.check_pdf(out, ["다음 예약 요청서", "빈칸을 채워 주세요", "다음 진료 예약", "예약 시각", "김*자"])

    def test_long_text_and_many_glyphs(self):
        """긴 이름·장소, 준비사항 여러 개, 한 쪽에 255자 넘는 서로 다른 글자"""
        res = dict(RES, senior_name="남궁옥분자", prep=[chr(0xAC00 + i * 37) * 3 + "을 가져오세요" for i in range(90)][:6])
        plan = dict(PLAN, pickup_place="귀래면 운계리 마을회관 앞 버스정류장 건너편", vehicle_no="V12")
        out = draw = ticket.draw_ticket_pdf(res, plan, self.dir / "long.pdf", today=date(2026, 12, 7))
        self.check_pdf(out, ["남궁옥분자", "12호차"])
        c = pdf_draw.Canvas(148, 210)
        text = "".join(chr(0xAC00 + i * 7) for i in range(400))
        for i in range(0, 400, 40):
            c.text(5, 10 + i / 4, text[i:i + 40], 9)
        out = c.save(self.dir / "many.pdf")
        self.assertEqual(set(pdf_text_codes(out)) & set(text), set(text))
        self.assertTrue(draw.exists())


class NoFontFallsBackToHtml(unittest.TestCase):
    def test_raises_and_keeps_html(self):
        """글꼴도 브라우저도 없으면 예전처럼 RuntimeError (D 서버는 .html 주소를 돌려줌)"""
        d = Path(tempfile.mkdtemp())
        with NO_BROWSER, mock.patch.object(pdf_draw, "font_paths", side_effect=pdf_draw.FontNotFound("없음")):
            with self.assertRaises(RuntimeError):
                make_ticket_pdf(RES, PLAN, d / "ticket.pdf", today=date(2026, 12, 7))
            with self.assertRaises(RuntimeError):
                make_next_visit_card({"name": "김순자"}, d / "card.pdf")
        self.assertTrue((d / "ticket.html").exists())
        self.assertTrue((d / "card.html").exists())
        self.assertFalse((d / "ticket.pdf").exists())


class HtmlUnchanged(unittest.TestCase):
    def test_ticket_html_same_parts(self):
        page = ticket.render_ticket_html(RES, PLAN, today=date(2026, 12, 7))
        for w in ["1호차", "김순자 님", "8:40", "14:30쯤", "<strong>아무것도 드시지 마세요</strong>",
                  "<strong>보호자</strong>와 함께 오세요", "소화기내과"]:
            self.assertIn(w, page)

    def test_card_html_escapes(self):
        page = card.render_card_html({"name": "<김>"}, full_name=True)
        self.assertIn("&lt;김&gt;", page)


if __name__ == "__main__":
    unittest.main()
