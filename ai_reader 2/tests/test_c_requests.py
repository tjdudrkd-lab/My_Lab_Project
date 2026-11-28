"""C파트 요청 대응 테스트 (2026-11-28)
  1. 사진 판독 (read_document / read_receipt_image): 가짜 LLM으로 시험
  2. 한 줄로 붙여 쓴 영수증의 수납 시각·다음 예약
  3. 기사 안내문 형식: C 앱이 "→" 바로 앞 낱말을 이름으로 읽음 → 형식이 바뀌면 이 테스트가 깨져요

  python -m unittest discover tests
"""

import json
import re
import sys
import unittest
from datetime import date
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from ai_reader import PhotoReadingUnavailable, llm, make_guide, read_document, read_receipt  # noqa: E402
from ai_reader.receipt import read_receipt_image  # noqa: E402

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 100
JPG = b"\xff\xd8\xff\xe0" + b"\x00" * 100
HEIC = b"\x00\x00\x00\x18ftypheic" + b"\x00" * 100

RESERVATION_PHOTO_TEXT = ("[원주세브란스기독병원]\n김*자님 진료예약 안내\n일시: 2026.12.03(목) 10:30\n진료과: 소화기내과\n"
                          "수면내시경 예정. 보호자 동반 필수. 전날 밤 9시 이후 금식")
RECEIPT_PHOTO_TEXT = ("원주세브란스기독병원 진료비 계산서·영수증\n환자성명: 김*자\n진료기간: 2026-11-28 ~ 2026-11-28\n"
                      "수납일시: 2026-11-28 13:05\n다음 진료 예약: 2026-12-10(목) 오전 9:00")


class Photo(unittest.TestCase):
    def fake_llm(self, text):
        return mock.patch.multiple(llm, available=mock.Mock(return_value=True),
                                   call_llm_content=mock.Mock(return_value=text))

    def test_reservation_photo(self):
        with self.fake_llm(RESERVATION_PHOTO_TEXT):
            r = read_document(JPG, today=date(2026, 11, 28))
            sent = llm.call_llm_content.call_args
        self.assertEqual(sent.args[1][0]["source"]["media_type"], "image/jpeg")   # 사진이 이미지로 감
        self.assertEqual((r["visit_date"], r["visit_time"], r["need_companion"], r["status"]),
                         ("2026-12-03", "10:30", True, "정상"))
        self.assertTrue(r["source"].startswith("photo+"))
        self.assertEqual(r["source_text"], RESERVATION_PHOTO_TEXT)

    def test_receipt_photo(self):
        with self.fake_llm(RECEIPT_PHOTO_TEXT):
            r = read_receipt_image(PNG, today=date(2026, 11, 28))
        self.assertEqual((r["done_time"], r["next_visit_date"], r["next_visit_time"]), ("13:05", "2026-12-10", "09:00"))

    def test_no_key_says_use_text(self):
        with mock.patch.object(llm, "available", return_value=False):
            with self.assertRaises(PhotoReadingUnavailable) as e:
                read_document(JPG)
        self.assertIn("글자로 입력", str(e.exception))

    def test_llm_down(self):
        with mock.patch.multiple(llm, available=mock.Mock(return_value=True),
                                 call_llm_content=mock.Mock(side_effect=llm.LLMUnavailable("timeout"))):
            with self.assertRaises(PhotoReadingUnavailable):
                read_document(JPG)

    def test_bad_photos(self):
        with self.fake_llm("(글자 없음)"):
            for data, word in ((HEIC, "HEIC"), (b"hello", "형식"), (b"", "비어"), (JPG, "글자를 찾지")):
                with self.assertRaises(PhotoReadingUnavailable) as e:
                    read_document(data)
                self.assertIn(word, str(e.exception))

    def test_stub_still_available(self):
        self.assertEqual(read_document(b"", stub=True)["source"], "stub")


class OneLineReceipt(unittest.TestCase):
    def test_all_receipts_one_line(self):
        """테스트 영수증 전부를 한 줄로 붙여도 결과가 같아야 함"""
        d = json.loads((Path(__file__).parent / "receipts.json").read_text(encoding="utf-8"))
        for c in d["cases"]:
            r = read_receipt(c["text"].replace("\n", " "), today=date.fromisoformat(d["today"]), use_llm=False)
            for k, v in c["expect"].items():
                self.assertEqual(r[k], v, f"{c['id']} {k}")

    def test_app_style(self):
        r = read_receipt("원주세브란스기독병원 진료비 영수증 진료일자 2026-11-28 수납일시 2026-11-28 13:42 "
                         "다음 진료 예약: 2026-12-03 오전 10:30", today=date(2026, 11, 28), use_llm=False)
        self.assertEqual((r["done_time"], r["next_visit_date"], r["next_visit_time"]), ("13:42", "2026-12-03", "10:30"))


def c_app_name(message: str):
    """C 앱(reservation_repository.dart _nameFromDriverGuide)과 같은 규칙"""
    head = message.split("→")[0].strip().split()
    if len(head) < 2:
        return None
    name = re.sub(r"\(.*\)", "", head[-1])
    return name if re.fullmatch(r"[가-힣]{2,4}", name) else None


class DriverGuideFormat(unittest.TestCase):
    """기사 안내문: "07:38 거점 이름 → 병원 진료시각 · 특이사항". C 앱이 이 형식에서 이름을 읽어요."""

    def guide(self, village, place):
        res = {"senior_name": "김순자", "village": village, "hospital": "원주세브란스기독병원",
               "visit_date": "2026-12-03", "visit_time": "10:30", "need_companion": True, "need_fasting": True,
               "prep": [], "stay_hours": 3, "source_text": "수면내시경"}
        plan = {"pickup_at": "2026-12-03T07:38", "pickup_place": place}
        return make_guide(res, plan, "driver", today=date(2026, 12, 2), use_llm=False)

    def test_name_readable_by_app(self):
        for village, place in (("귀래면 행정복지센터 앞", "귀래면 행정복지센터 앞"),   # D: village = 거점 이름
                               ("A마을", "A마을 마을회관 앞"), ("B마을", "B마을 버스정류장")):
            msg = self.guide(village, place)
            self.assertTrue(msg.startswith("07:38 "), msg)
            self.assertEqual(c_app_name(msg), "김순자", msg)
            self.assertIn("→ 원주세브란스기독병원 10:30", msg)

    def test_llm_guide_with_honorific_rejected(self):
        """LLM이 "김순자님"처럼 쓰면 앱이 이름을 잘못 읽으므로 템플릿으로 대체"""
        bad = "07:38 A마을 마을회관 앞 김순자님 → 원주세브란스기독병원 10:30 · 동행 필요"
        with mock.patch.multiple(llm, available=mock.Mock(return_value=True), call_llm=mock.Mock(return_value=bad)):
            msg = self.guide("A마을", "A마을 마을회관 앞")
        self.assertNotEqual(msg, bad)
        self.assertEqual(c_app_name(msg), "김순자")

    def test_llm_guide_for_driver_never_used_without_check(self):
        """LLM이 형식을 바꾼 문구를 내면 검사에서 걸러져 템플릿 형식이 나가야 함"""
        with mock.patch.multiple(llm, available=mock.Mock(return_value=True),
                                 call_llm=mock.Mock(return_value="김순자 어르신 7시 38분 탑승, 동행 필요")):
            msg = self.guide("A마을", "A마을 마을회관 앞")
        self.assertEqual(c_app_name(msg), "김순자", msg)


if __name__ == "__main__":
    unittest.main()
