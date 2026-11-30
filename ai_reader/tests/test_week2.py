"""2주차 테스트: 영수증 판독, 진료 후 흐름, AI 운영 매니저.
B(dispatch)·D(backend) 실제 코드를 쓰고, 저장은 임시 파일(LocalStore)에 해요. LLM은 가짜 응답.

  cd ai_reader
  python -m unittest discover tests
"""

import sys
import tempfile
import unittest
from collections import Counter
from datetime import date
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from ai_reader import backend_bridge as bridge  # noqa: E402
from ai_reader import llm, manager  # noqa: E402
from ai_reader.flow import after_visit  # noqa: E402
from ai_reader.receipt import read_receipt  # noqa: E402

DAY = "2026-11-20"
RECEIPT = ("원주세브란스기독병원 진료비 계산서·영수증\n진료과: 소화기내과\n진료기간: 2026-11-20 ~ 2026-11-20\n"
           "수납일시: 2026-11-20 13:42\n영수증번호: 20261120-004521\n"
           "다음 진료 예약: 2026-12-03(목) 오전 10:30 소화기내과")


def fresh_store():
    """D의 저장소를 임시 파일로 바꿔요 (진짜 Firestore·local_data.json은 건드리지 않음)"""
    stm = bridge.store_module()
    stm._store = stm.LocalStore(Path(tempfile.mkdtemp()) / "test.json")
    return stm._store


def add_fake_day(day=DAY):
    sys.path.insert(0, str(bridge.DISPATCH))
    from fake_data import make_fake_reservations
    rows = make_fake_reservations(30, date=day)
    svc = bridge.service()
    svc.add_fake_users([r["user_id"] for r in rows])
    svc.add_reservations(rows)
    return rows


class Receipt(unittest.TestCase):
    def r(self, text):
        return read_receipt(text, today=date(2026, 11, 20), use_llm=False)

    def test_visit_done_next(self):
        r = self.r(RECEIPT)
        self.assertEqual((r["visit_date"], r["done_time"], r["next_visit_date"], r["next_visit_time"]),
                         ("2026-11-20", "13:42", "2026-12-03", "10:30"))
        self.assertEqual(r["status"], "정상")

    def test_next_time_is_not_done_time(self):
        r = self.r("원주세브란스기독병원 영수증\n진료일 2026-11-20\n다음 예약 2026-12-01 오전 9시")
        self.assertIsNone(r["done_time"])
        self.assertEqual(r["next_visit_time"], "09:00")

    def test_no_next_visit(self):
        r = self.r("처방전\n원주세브란스기독병원 정형외과\n교부일자: 2026년 11월 20일")
        self.assertIsNone(r["next_visit_date"])
        self.assertEqual(r["status"], "정상")

    def test_next_before_visit(self):
        self.assertEqual(self.r("원주세브란스기독병원 영수증\n진료일 2026-11-20\n다음 예약 2026-11-05 오전 10시")["status"],
                         "확인 필요")

    def test_korean_word_time(self):
        r = self.r("엄마 오늘 원주기독병원 내과 다녀옴. 다음 예약은 12월 15일 열시")
        self.assertEqual((r["visit_date"], r["next_visit_date"], r["next_visit_time"]),
                         ("2026-11-20", "2026-12-15", "10:00"))


class AfterVisit(unittest.TestCase):
    def setUp(self):
        self.st = fresh_store()
        self.svc = bridge.service()
        self.res = self.svc.add_reservation_from_text(
            "11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식",
            "u901", "S1", today=date(2026, 11, 13), use_llm=False)
        self.rid = self.res["reservation_id"]
        self.svc.add_fake_users(["u901"])
        self.svc.create_plan(DAY)
        self.svc.approve_plan(DAY)

    def run_flow(self, text=RECEIPT, **kw):
        return after_visit(text, today=date(2026, 11, 20), use_llm=False, **kw)

    def test_confirm_return_and_register(self):
        rep = self.run_flow(user_id="u901")
        self.assertEqual(rep["status"], "정상", rep["issues"])
        self.assertTrue(rep["visit_confirmed"])
        self.assertTrue(self.st.get("reservations", self.rid)["visited"])
        self.assertIn(rep["return"]["status"], ("확정", "변경"))                       # B confirm_return
        self.assertEqual(self.svc.get_plan(DAY)["history"][-1]["message"], rep["return"]["message"])
        new = rep["next_reservation"]
        self.assertEqual((new["user_id"], new["pickup_stop"], new["date"], new["time"], new["status"]),
                         ("u901", "S1", "2026-12-03", "10:30", "확정"))
        self.assertNotIn("source_text", new)                                         # D 민감정보 규칙 유지

    def test_no_duplicate(self):
        self.run_flow(user_id="u901")
        n = len(self.svc.list_reservations())
        rep = self.run_flow(user_id="u901")
        self.assertEqual(len(self.svc.list_reservations()), n)
        self.assertTrue(any("이미" in a for a in rep["actions"]))

    def test_wrong_person(self):
        n = len(self.svc.list_reservations())
        rep = self.run_flow(reservation_id=self.rid, user_id="u999")
        self.assertEqual(rep["status"], "확인 필요")
        self.assertEqual(len(self.svc.list_reservations()), n)

    def test_doubtful_receipt_not_confirmed(self):
        rep = self.run_flow(RECEIPT.replace("2026-11-20", "2026-11-25"), reservation_id=self.rid)
        self.assertFalse(rep["visit_confirmed"])
        self.assertIsNone(rep["return"])

    def test_no_done_time(self):
        rep = self.run_flow(RECEIPT.replace("수납일시: 2026-11-20 13:42\n", ""), user_id="u901")
        self.assertTrue(rep["visit_confirmed"])
        self.assertTrue(any("수납 시각" in i for i in rep["issues"]))
        rep = self.run_flow(RECEIPT.replace("수납일시: 2026-11-20 13:42\n", ""), user_id="u901", done_time="12:50")
        self.assertIsNotNone(rep["return"])


class Manager(unittest.TestCase):
    def setUp(self):
        self.st = fresh_store()
        self.svc = bridge.service()
        add_fake_day()

    def notes(self):
        return self.svc.list_notifications(date=DAY)

    def test_rule_agent_queues_but_does_not_send(self):
        r = manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19), use_llm=False)
        self.assertEqual((r["status"], r["date"]), ("승인 대기", DAY))
        plan = self.svc.get_plan(DAY)
        self.assertEqual(plan["status"], "승인 대기")
        self.assertEqual(plan["manager"]["summary"], r["summary"])
        riders = manager._riders(plan)
        self.assertEqual(Counter(n.get("send_status") for n in self.notes()), {"승인 대기": len(riders) * 3})
        self.assertFalse(any(n["sent"] for n in self.notes()))
        self.assertTrue(any("배차 제외" in w for w in r["warnings"]))                  # B의 excluded

    def test_approve(self):
        manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19), use_llm=False)
        # D가 backend/notify.py 를 만들었으므로, 발송 함수가 없는 경우는 일부러 없앤 상태로 시험 (D, 11/28)
        with mock.patch.object(bridge, "sender", return_value=None):
            out = manager.approve(DAY, today=date(2026, 11, 19))
        self.assertEqual(self.svc.get_plan(DAY)["status"], "승인됨")
        self.assertEqual(set(out["result"]), {"발송 기능 없음"})                        # 발송 함수 없을 때
        with self.assertRaises(ValueError):
            manager.approve(DAY, today=date(2026, 11, 19))

    def test_approve_uses_d_sender_when_ready(self):
        manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19), use_llm=False)
        fake_send = mock.Mock(return_value={"ok": True})
        with mock.patch.object(bridge, "sender", return_value=fake_send):
            out = manager.approve(DAY, today=date(2026, 11, 19))
        self.assertEqual(out["result"], {"보냄": fake_send.call_count})
        self.assertTrue(all(n["sent"] for n in self.notes() if n.get("send_status") == "보냄"))

    def test_approved_plan_is_not_overwritten(self):
        manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19), use_llm=False)
        manager.approve(DAY, today=date(2026, 11, 19))
        r = manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19), use_llm=False)
        self.assertEqual(r["status"], "실패")
        self.assertIn("이미 승인된", r["agent_message"])
        self.assertEqual(self.svc.get_plan(DAY)["status"], "승인됨")

    def test_approve_next_day_rewrites_relative_words(self):
        manager.run_manager("모레 운행 계획 만들어줘", today=date(2026, 11, 18), use_llm=False)
        senior = [n for n in self.notes() if n["target"] == "senior"][0]
        self.assertIn("모레", senior["message"])
        manager.approve(DAY, today=date(2026, 11, 19))
        senior = self.st.get("notifications", f"{DAY}_{senior['reservation_id']}_senior")
        self.assertIn("내일", senior["message"])

    def test_removed_rider_not_sent(self):
        manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19), use_llm=False)
        self.svc.set_reservation_status("r001", "취소")
        manager.run_manager("내일 운행 계획 다시 만들어줘", today=date(2026, 11, 19), use_llm=False)
        self.assertEqual(self.st.get("notifications", f"{DAY}_r001_senior")["send_status"], "취소(계획에서 빠짐)")

    def test_reject(self):
        manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19), use_llm=False)
        manager.reject(DAY, "차량 부족")
        self.assertEqual(self.svc.get_plan(DAY)["status"], "반려")
        self.assertEqual(set(n["send_status"] for n in self.notes()), {"반려"})

    def test_llm_function_calling_loop(self):
        """가짜 LLM: 일부만 부르고 끝냄 → 매니저가 빠진 발송 요청을 자동 보완"""
        script = [
            [{"type": "text", "text": "예약을 모을게요."},
             {"type": "tool_use", "id": "t1", "name": "get_reservations", "input": {"date": DAY}}],
            [{"type": "tool_use", "id": "t2", "name": "make_plan", "input": {"date": DAY}}],
            [{"type": "tool_use", "id": "t3", "name": "make_guide", "input": {"reservation_id": "all"}}],
            [{"type": "tool_use", "id": "t4", "name": "send_notification",
              "input": {"reservation_id": "r001", "target": "senior"}},
             {"type": "tool_use", "id": "t5", "name": "send_notification",
              "input": {"reservation_id": "r999", "target": "senior"}}],
            [{"type": "tool_use", "id": "t6", "name": "submit_for_approval", "input": {"summary": "내일 요약"}}],
            [{"type": "text", "text": "승인 대기로 저장했어요."}],
        ]
        seen = []

        def fake_call(system, messages, tools, max_tokens=2000):
            seen.append(messages[-1])
            return {"content": script[len(seen) - 1], "stop_reason": "tool_use"}

        with mock.patch.object(llm, "available", return_value=True), \
                mock.patch.object(llm, "call_messages", side_effect=fake_call):
            r = manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19))

        self.assertEqual((r["agent"], r["summary"], r["agent_message"]), ("llm", "내일 요약", "승인 대기로 저장했어요."))
        self.assertTrue(any(w.startswith("자동 보완") for w in r["warnings"]))
        self.assertEqual({n.get("send_status") for n in self.notes()}, {"승인 대기"})
        self.assertEqual([x["tool_use_id"] for x in seen[4]["content"]], ["t4", "t5"])
        self.assertIn("계획에 없는 예약", seen[4]["content"][1]["content"])

    def test_llm_failure_falls_back_to_rules(self):
        with mock.patch.object(llm, "available", return_value=True), \
                mock.patch.object(llm, "call_messages", side_effect=llm.LLMUnavailable("네트워크")):
            r = manager.run_manager("내일 운행 계획 만들어줘", today=date(2026, 11, 19))
        self.assertEqual((r["agent"], r["status"]), ("llm+규칙", "승인 대기"))


if __name__ == "__main__":
    unittest.main()
