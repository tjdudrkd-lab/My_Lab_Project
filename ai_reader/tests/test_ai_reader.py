"""단위 테스트 (표준 라이브러리 unittest). LLM 없이 돌아가요.

  python -m unittest discover tests
"""

import sys
import unittest
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from ai_reader import make_guide, read_document, read_text  # noqa: E402
from ai_reader.guide import korean_time  # noqa: E402
from ai_reader.voice import tts_text  # noqa: E402

TODAY = date(2026, 11, 12)
EXAMPLE = "11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식"
PLAN = {"pickup_at": "2026-11-20T08:10", "pickup_place": "A마을 마을회관 앞",
        "return_at": "2026-11-20T14:30", "driver_name": "박기사", "guardian_waiting": True}


class ReadDocumentStub(unittest.TestCase):
    def test_returns_fixed_schema(self):
        r = read_document(b"anything", stub=True)
        self.assertEqual(r["source"], "stub")
        for key in ("status", "hospital", "visit_date", "visit_time", "need_companion", "prep", "stay_hours"):
            self.assertIn(key, r)

    def test_copy_is_independent(self):
        read_document(b"", stub=True)["prep"].append("x")
        self.assertEqual(read_document(b"", stub=True)["prep"], ["전날 밤 9시 이후 금식"])


class ReadText(unittest.TestCase):
    def r(self, text):
        return read_text(text, today=TODAY, use_llm=False)

    def test_example(self):
        r = self.r(EXAMPLE)
        self.assertEqual((r["hospital"], r["visit_date"], r["visit_time"]),
                         ("원주세브란스기독병원", "2026-11-20", "10:30"))
        self.assertTrue(r["need_companion"] and r["need_fasting"])
        self.assertEqual(r["prep"], ["전날 밤 9시 이후 금식"])
        self.assertEqual(r["status"], "정상")

    def test_fasting_time_is_not_visit_time(self):
        self.assertEqual(self.r("원주 세브란스 신경과 12월 3일 오후 3시 30분 MRI. 검사 4시간 전부터 금식")["visit_time"],
                         "15:30")

    def test_aliases(self):
        for t in ("원주기독병원", "원주 세브란스", "원주세브란스기독병원"):
            self.assertEqual(self.r(f"11월 20일 10시 {t} 내과")["hospital"], "원주세브란스기독병원")

    def test_ambiguous_severance(self):
        r = self.r("세브란스병원 11월 19일 오전 10시 소화기내과")
        self.assertFalse(r["hospital_registered"])
        self.assertEqual(r["status"], "확인 필요")

    def test_unregistered_hospital(self):
        r = self.r("서울아산병원 심장내과 11월 25일 10시 진료")
        self.assertFalse(r["hospital_registered"])
        self.assertEqual(r["status"], "확인 필요")

    def test_invalid_date(self):
        r = self.r("원주세브란스 외과 11월 31일 오전 9시")
        self.assertIsNone(r["visit_date"])
        self.assertTrue(any("존재하지 않는 날짜" in i for i in r["issues"]))

    def test_weekday_mismatch(self):
        self.assertTrue(any("요일 불일치" in i for i in self.r("11월 20일(목) 10시 원주기독병원")["issues"]))

    def test_relative_dates(self):
        self.assertEqual(self.r("내일 10시 원주세브란스")["visit_date"], "2026-11-13")
        self.assertEqual(self.r("다음 주 화요일 10시 원주세브란스")["visit_date"], "2026-11-17")

    def test_year_rollover(self):
        r = read_text("1월 5일 10시 원주세브란스", today=date(2026, 12, 20), use_llm=False)
        self.assertEqual(r["visit_date"], "2027-01-05")


class Guide(unittest.TestCase):
    def setUp(self):
        self.res = {"senior_name": "김순자", "village": "A마을",
                    **read_text(EXAMPLE, today=TODAY, use_llm=False)}

    def test_senior_is_simple_and_correct(self):
        g = make_guide(self.res, PLAN, "senior", today=date(2026, 11, 19), use_llm=False)
        self.assertIn("내일 아침 8시 10분에 A마을 마을회관 앞에서 차를 타세요.", g)
        self.assertIn("오늘 밤 9시부터는 아무것도 드시지 마세요.", g)
        self.assertNotRegex(g, r"\d{2}:\d{2}")

    def test_driver_one_line(self):
        g = make_guide(self.res, PLAN, "driver", today=TODAY, use_llm=False)
        self.assertNotIn("\n", g)
        self.assertIn("동행 필요", g)
        self.assertIn("귀가 시 보호자 대기", g)

    def test_guardian_has_schedule(self):
        g = make_guide(self.res, PLAN, "guardian", today=TODAY, use_llm=False)
        for part in ("11월 20일(금)", "아침 8시 10분", "오후 2시 30분", "금식"):
            self.assertIn(part, g)

    def test_bad_target(self):
        with self.assertRaises(ValueError):
            make_guide(self.res, PLAN, "nurse")


class Helpers(unittest.TestCase):
    def test_korean_time(self):
        self.assertEqual(korean_time("08:10"), "아침 8시 10분")
        self.assertEqual(korean_time("14:00"), "오후 2시")
        self.assertEqual(korean_time("12:30"), "낮 12시 30분")

    def test_tts_text(self):
        self.assertEqual(tts_text("· 문의: 033-123-4567\n끝"), "문의: 0 3 3 1 2 3 4 5 6 7. 끝")


if __name__ == "__main__":
    unittest.main()
