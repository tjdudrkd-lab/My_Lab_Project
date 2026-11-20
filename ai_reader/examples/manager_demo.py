"""2주차 데모: AI 운영 매니저 → 승인 → 진료 후 영수증 → 다음 예약 자동 등록

B의 가짜 예약 30명으로, 임시 저장소(진짜 Firestore·local_data.json은 건드리지 않음)에서 돌려요.
  cd ai_reader
  python examples/manager_demo.py            # 결과: examples/out/manager_demo.md
"""

import sys
import tempfile
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from ai_reader import backend_bridge as bridge  # noqa: E402
from ai_reader import after_visit, run_manager  # noqa: E402
from ai_reader.manager import approve  # noqa: E402

DAY, BEFORE = "2026-11-20", date(2026, 11, 19)
OUT = Path(__file__).parent / "out" / "manager_demo.md"


def main():
    stm = bridge.store_module()
    stm._store = stm.LocalStore(Path(tempfile.mkdtemp()) / "demo.json")
    svc = bridge.service()
    sys.path.insert(0, str(bridge.DISPATCH))
    from fake_data import make_fake_reservations
    rows = make_fake_reservations(30, date=DAY)
    svc.add_fake_users([r["user_id"] for r in rows])
    svc.add_reservations(rows)

    md = ["# 2주차 데모: AI 운영 매니저 · 영수증 흐름", "",
          f"B의 가짜 예약 30명({DAY}), 기준일 {BEFORE}. LLM 없이 규칙으로 실행한 결과예요.", ""]

    md += ["## 1. 운영자: \"내일 운행 계획 만들어줘\"", "", "```"]
    r = run_manager("내일 운행 계획 만들어줘", today=BEFORE)
    md += [f"[{r['status']}] {r['date']} ({r['agent']})", "", r["summary"], "```", "",
           "도구 호출 순서: " + " → ".join(x["tool"] for x in r["log"]), ""]

    notes = svc.list_notifications(date=DAY)
    rid = next(n["reservation_id"] for n in notes if n["target"] == "senior")
    md += [f"### 승인 대기 안내문 예시 ({rid})", ""]
    for t in ("senior", "guardian", "driver"):
        n = next(x for x in notes if x["reservation_id"] == rid and x["target"] == t)
        md += [f"**{t}** · {n['channel']} · {n['send_status']}", "", "```", n["message"], "```", ""]

    md += ["## 2. 운영자 승인", "", "```"]
    a = approve(DAY, today=BEFORE)
    md += [f"계획 상태: {svc.get_plan(DAY)['status']}", f"안내문: {a['result']}",
           "(D의 발송 함수 backend/notify.py가 생기면 '보냄'으로 바뀌어요)", "```", ""]

    receipt = (f"원주세브란스기독병원 진료비 계산서·영수증\n진료기간: {DAY} ~ {DAY}\n수납일시: {DAY} 13:42\n"
               "다음 진료 예약: 2026-12-03(목) 오전 10:30 (검사 결과 확인)")
    md += ["## 3. 진료 후 영수증 (r001)", "", "```", receipt, "```", "", "```"]
    rep = after_visit(receipt, reservation_id="r001", today=date(2026, 11, 20))
    md += [f"상태: {rep['status']}"] + [f"- {x}" for x in rep["actions"]] + [f"! {x}" for x in rep["issues"]]
    md += ["```", ""]

    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("\n".join(md) + "\n", encoding="utf-8")
    print("\n".join(md))


if __name__ == "__main__":
    main()
