# A파트: ai_reader

| 주차 | 기능 | 함수 |
|---|---|---|
| 1주차 | 예약 문자 판독, 사람별 안내물 | `read_text`, `read_document`(임시), `make_guide`, `make_ticket_pdf`, `make_voice` |
| 2주차 | AI 운영 매니저, 영수증 판독, 진료 후 흐름 (B·D 코드와 연결) | `run_manager`, `read_receipt`, `after_visit` |
| 마무리 | 사진 판독, 남용 방지 ③, 다음 예약 요청 카드, 정확도 재측정 | `read_document`·`image_to_text`, `abuse_status`, `make_next_visit_card` |

결과보고서용 정확도: **[docs/report_accuracy.md](docs/report_accuracy.md)** · 2주차 설명: **[docs/manager.md](docs/manager.md)** · 1주차 함수 형식: [docs/ai_reader.md](docs/ai_reader.md)
기본 기능(판독, 안내 문구, 탑승권)은 외부 패키지 없이 Python 3.10 이상에서 돌아가요.

## 빠른 시작
```
python -m unittest discover tests      # 단위 테스트 56개 (B·D 코드 사용)
python examples/manager_demo.py        # 2주차 데모: 매니저 → 승인 → 영수증 → 다음 예약
python tests/run_eval.py               # 테스트 문장 20개 판독 → tests/results_*.md
python examples/make_examples.py       # 안내 문구·탑승권 PDF·음성 예시 → examples/out/
```

```python
from ai_reader import read_text, make_guide, make_ticket_pdf, make_voice

r = read_text("11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식")
reservation = {"senior_name": "김순자", "village": "A마을", **r}
plan = {"pickup_at": "2026-11-20T08:10", "pickup_place": "A마을 마을회관 앞", "return_at": "2026-11-20T14:30"}

print(make_guide(reservation, plan, "senior"))
make_ticket_pdf(reservation, plan, "ticket.pdf")
make_voice(make_guide(reservation, plan, "senior"), "voice.mp3")
```

함수별 입력·출력 형식은 **[docs/ai_reader.md](docs/ai_reader.md)** 를 보세요 (D파트 연결용).

## LLM 연결
```
export ANTHROPIC_API_KEY=...                 # 윈도우 PowerShell: $env:ANTHROPIC_API_KEY="..."
export AI_READER_MODEL=claude-haiku-5-5      # 선택 (기본값)
python tests/run_eval.py                     # → tests/results_llm.md
python tests/run_eval.py --rule              # 규칙 기반과 비교
```
키가 없으면 자동으로 규칙 기반 판독과 템플릿 문구로 동작해요.
다른 회사 API를 쓰기로 하면 `ai_reader/llm.py`의 `call_llm()`만 바꾸면 돼요.

## 선택 설치
| 기능 | 설치 | 비고 |
|---|---|---|
| 음성 (추천) | `pip install edge-tts` | 자연스러운 한국어, 인터넷 필요 |
| 음성 (대안) | `pip install gTTS` 또는 `pip install pyttsx3` | pyttsx3는 인터넷 없이 됨 (윈도우 한국어 목소리) |
| PDF | 설치할 것 없음 | A 폴더의 한글 글꼴로 직접 그림 (`pdf_draw.py`, `fonts/`). 브라우저 필요 없음 |

## 폴더
```
ai_reader/
  reader.py        read_text, read_document(임시), 규칙 기반 판독, 규칙 검증
  guide.py         make_guide (어르신·보호자·기사 문구, LLM + 안전 검사 + 템플릿)
  ticket.py        make_ticket_pdf (PDF 직접 그림 + 같은 모양 HTML)
  pdf_draw.py      브라우저 없이 PDF 그리기 (한글 글꼴에서 글자 모양을 읽음, 추가 설치 없음)
  fonts/           PDF용 한글 글꼴 (Noto Sans CJK KR 한글 부분, OFL.txt)
  voice.py         make_voice (TTS)
  llm.py           LLM 호출 (표준 라이브러리만)
  config.py        등록 병원, 외래 시간, 신뢰도 기준, 체류 시간표, 운영센터 번호
  manager.py       AI 운영 매니저 (함수 호출 → D·B, 승인 대기, approve/reject)
  receipt.py       read_receipt (영수증·처방전, 수납 시각)
  flow.py          after_visit (진료 확인 → 귀가 확정 → 다음 예약 자동 등록)
  backend_bridge.py D backend·B dispatch 연결
  ocr.py           image_to_text (사진 → 글자, LLM 키 필요)
  abuse.py         남용 방지 ③ (영수증 병원·날짜 반복 불일치 → 이용 제한 검토 표시)
  card.py          다음 예약 요청 카드 (병원 접수창구용 A5 PDF)
  prompts/         판독·안내 문구 프롬프트
  templates/       탑승권 HTML
tests/
  sentences.json   예약 문자 테스트 21개 + 정답
  receipts.json    영수증·처방전 테스트 13개 + 정답
  holdout_*.json   정확도 재측정용 새 문장 12개·영수증 6개 (규칙 고치기 전에 한 번 잰 게 공식 점수)
  run_eval.py      판독 정확도 평가
  results_rule.md  규칙 기반 결과
  test_ai_reader.py 단위 테스트
examples/
  make_examples.py 안내물 예시 생성
  out/             안내 문구(guides.md), 탑승권 PDF·HTML
docs/ai_reader.md  함수·JSON 형식 설명
```

## 알아야 할 것
- 병원을 늘릴 때 `config.py`의 `HOSPITALS`에 추가 (현재 원주세브란스기독병원 1곳)

## 주의
- 테스트 문장은 모두 가상이에요. 실제 어르신 문자·개인정보는 저장소에 넣지 마세요.
- 규칙 기반 판독은 이 20문장을 보면서 만들었기 때문에 점수가 높게 나와요. 팀원이 **새로 쓴 문장 10개**를
  `sentences.json`에 추가해서 다시 평가해야 실제 성능을 알 수 있어요.
