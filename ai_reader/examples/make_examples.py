"""안내물 예시 만들기: 안내 문구(어르신·보호자·기사), 탑승권 PDF, 음성 파일.

  python examples/make_examples.py

결과는 examples/out/ 에 저장돼요. 음성은 edge-tts 또는 gTTS가 설치되어 있어야 만들어져요.
"""

from __future__ import annotations

import json
import sys
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from ai_reader import make_guide, make_ticket_pdf, make_voice, read_text  # noqa: E402

OUT = Path(__file__).parent / "out"
TODAY = date(2026, 11, 19)  # 예시 기준일: 첫 번째 예약 하루 전

# (예약 문자, 사람 정보, D파트 배차 결과 예시)
SCENARIOS = [
    (
        "11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식",
        {"senior_name": "김순자", "village": "A마을"},
        {"ticket_no": "T-1120-01", "pickup_at": "2026-11-20T08:10", "pickup_place": "A마을 마을회관 앞",
         "return_at": "2026-11-20T14:30", "driver_name": "박기사", "vehicle_no": "12가 3456",
         "driver_phone": "010-3000-0001", "guardian_waiting": True},
    ),
    (
        "[원주세브란스기독병원] 박*길님 진료예약 안내\n일시: 2026.11.24(화) 09:00\n진료과: 안과\n"
        "※ 산동검사가 있어 운전하지 마시고 보호자와 함께 오세요.",
        {"senior_name": "박영길", "village": "B마을"},
        {"ticket_no": "T-1124-03", "pickup_at": "2026-11-24T07:50", "pickup_place": "B마을 버스정류장",
         "return_at": "2026-11-24T12:40", "driver_name": "조기사", "vehicle_no": "34나 7890",
         "notes": ["지팡이 사용"]},
    ),
    (
        "내일 오전 10시 원주기독병원 내과 정기 진료입니다. 드시는 약 봉투 가지고 오세요.",
        {"senior_name": "최말순", "village": "C마을"},
        {"ticket_no": "T-1120-02", "pickup_at": "2026-11-20T09:05", "pickup_place": "C마을 경로당 앞",
         "return_at": "2026-11-20T12:30", "driver_name": "박기사", "vehicle_no": "12가 3456"},
    ),
]

LABEL = {"senior": "어르신", "guardian": "보호자", "driver": "기사"}


def main():
    OUT.mkdir(exist_ok=True)
    md = ["# 안내물 예시", "", f"기준일 {TODAY.isoformat()} (첫 예약 하루 전). "
          "LLM 키가 없으면 템플릿 문구로 만들어져요.", ""]
    voice_note = None
    for i, (text, person, plan) in enumerate(SCENARIOS, 1):
        # 기준일을 예약 문자를 받은 날(11/12)로 두고 판독
        reservation = {**person, **read_text(text, today=date(2026, 11, 12))}
        md += [f"## 예시 {i}. {person['senior_name']} ({reservation['hospital']} {reservation['purpose']})",
               "", f"> 예약 문자: {text.replace(chr(10), ' / ')}", "",
               "<details><summary>판독 결과 JSON</summary>", "", "```json",
               json.dumps({k: v for k, v in reservation.items() if k != "source_text"},
                          ensure_ascii=False, indent=2), "```", "</details>", "",
               "<details><summary>배차 결과(plan) 예시</summary>", "", "```json",
               json.dumps(plan, ensure_ascii=False, indent=2), "```", "</details>", ""]
        for target in ("senior", "guardian", "driver"):
            g = make_guide(reservation, plan, target, today=TODAY, return_meta=True)
            md += [f"**{LABEL[target]}** ({'LLM' if g['source'] == 'llm' else '템플릿'})", "", "```",
                   g["text"], "```", ""]
            if target == "senior":
                senior_text = g["text"]
        pdf = make_ticket_pdf(reservation, plan, OUT / f"ticket_{i}.pdf", today=TODAY)
        md += [f"탑승권: `out/{pdf.name}`", ""]
        try:
            v = make_voice(senior_text, OUT / f"voice_{i}.mp3")
            md += [f"음성: `out/{v.name}`", ""]
        except RuntimeError as e:
            voice_note = str(e)
        print(f"예시 {i} 완료: {person['senior_name']}")

    if voice_note:
        md += ["---", "", f"음성 파일은 만들지 못했어요: {voice_note}", ""]
        print("음성:", voice_note)
    (OUT / "guides.md").write_text("\n".join(md), encoding="utf-8")
    print("저장:", OUT / "guides.md")


if __name__ == "__main__":
    main()
