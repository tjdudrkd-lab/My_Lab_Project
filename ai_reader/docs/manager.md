# A 2주차: AI 운영 매니저 · 영수증 판독 · 진료 후 흐름

B(`dispatch/planner.py`)와 D(`backend/service.py`)의 실제 코드에 연결된 버전이에요.
A는 따로 저장소를 두지 않고 D의 저장소(Firestore 또는 `backend/local_data.json`)를 그대로 써요.

## 1. AI 운영 매니저 v1 (`ai_reader/manager.py`)

```
운영자: "내일 운행 계획 만들어줘"
   │  LLM이 도구를 순서대로 호출 (함수 호출 / tool use)
   ▼
get_reservations(date)          D list_reservations         그날 예약 + 확인 필요 사유
make_plan(date)                 D create_plan → B make_plan  plans/{날짜} "승인 대기"
make_guide(id)                  D make_guides → A make_guide notifications (어르신·보호자·기사)
send_notification(id, target)   승인 대기열에 넣기           notifications.send_status = "승인 대기"
submit_for_approval(summary)    운영자용 요약               plans/{날짜}.manager
   │  자동 보완 (빠진 안내·발송 요청 채우기, 계획에서 빠진 사람 안내 취소)
   ▼
운영자 확인 → approve(날짜) → D approve_plan + 발송
```

| 사용 | 방법 |
|---|---|
| 파이썬 | `from ai_reader import run_manager` → `run_manager("내일 운행 계획 만들어줘")` |
| 승인·반려 | `from ai_reader.manager import approve, reject` → `approve("2026-11-20")` |
| 서버 | D가 `backend/main.py`에 주소를 붙이면 `POST /manager` 등으로 부를 수 있어요. 붙일 코드: [for_D_server.md](for_D_server.md) |
| 명령줄 (ai_reader 폴더) | `python -m ai_reader "내일 운행 계획 만들어줘"` → `--show 2026-11-20` → `--approve 2026-11-20` |
| 데모 | `python examples/manager_demo.py` → `examples/out/manager_demo.md` (임시 저장소 사용) |

### 저장되는 것 (D의 Firestore 구조에 필드만 추가)
- **plans/{날짜}**: D 형식 그대로 + `manager: {request, agent, summary, warnings, agent_message, made_on, notifications, tools, at, approved_at, send_result}`. 반려하면 `status: "반려"`, `reject_reason`.
- **notifications/{날짜}_{예약}_{대상}**: D 형식 그대로 + `send_status` ("승인 대기" → "보냄" / "실패" / "승인됨-발송 기능 없음" / "반려" / "취소(계획에서 빠짐)"), `channel` (어르신 voice, 보호자·기사 push), `requested_at`, `approved_at`, `send_result`.

### 안전장치
| 장치 | 내용 |
|---|---|
| 승인 전 발송 금지 | LLM의 send_notification은 `send_status`만 "승인 대기"로 바꿔요. 발송은 `approve()`에서만. |
| 승인된 계획 보호 | 그날 "승인됨" 계획이 있으면 make_plan이 덮어쓰지 않아요. 운영자가 "다시/새로" 만들라고 할 때만 `replace=true`. |
| 확인 필요 예약 제외 | B 규칙대로 "확정"만 배차. 제외·대체 수단·차량 부족은 요약의 "확인할 점"에 모두 나와요. |
| 자동 보완 | LLM이 일부 사람을 빠뜨려도 마지막에 채우고 `warnings`에 "자동 보완"으로 남겨요. |
| 계획에서 빠진 사람 | 다시 계획했을 때 빠진 사람의 예전 안내는 "취소(계획에서 빠짐)"로 바꿔서 보내지 않아요. |
| 날짜 표현 갱신 | 만든 날과 승인한 날이 다르면 안내문을 승인하는 날 기준으로 다시 만들어요 ("내일" 오류 방지). 지난 운행은 승인 불가. |
| LLM 장애 | 키가 없거나 실패하면 같은 순서를 규칙대로 실행 (`agent: "규칙"` / `"llm+규칙"`). 도구 호출 30번 상한. |
| 비용 | 안내 문구는 기본 템플릿 (30명이면 LLM 90번 호출이라). 켜려면 `AI_GUIDE_LLM=1`. |

### D에 부탁할 것: 발송 함수
D가 `backend/notify.py`에 아래 함수를 만들면 `approve()`가 자동으로 써요. 없으면 승인만 기록해요.
```python
def send_notification(note: dict) -> dict:
    """note = notifications 문서 (target, target_user_id, channel, message, file_url ...)
    돌려주는 값: {"ok": bool, "detail": str}"""
```

## 2. 영수증·처방전 판독 `read_receipt(text)` (`ai_reader/receipt.py`)
1주차 `read_text()`의 날짜·시각·병원 찾기, LLM 호출, 규칙 검증을 그대로 응용했어요.
핵심은 이번 진료일과 다음 예약일 구분이고, B의 `confirm_return`에 넣을 **수납 시각(done_time)** 도 읽어요.

```json
{"status": "정상", "doc_type": "영수증", "hospital": "원주세브란스기독병원", "visit_date": "2026-11-20",
 "done_time": "13:42", "next_visit_date": "2026-12-03", "next_visit_time": "10:30",
 "next_department": "소화기내과", "next_purpose": "외래 진료", "issues": [], "source": "rule"}
```
테스트 10개: `python tests/run_receipt_eval.py` → `tests/results_receipt_rule.md`

## 3. 진료 후 흐름 `after_visit(text, reservation_id=..., user_id=...)` (`ai_reader/flow.py`)
```
영수증 판독 → 예약 찾기 (예약 번호, 또는 어르신 id + 진료일 + 병원)
   → 진료 확인: reservations에 visited, visited_at
   → 귀가 확정: 수납 시각으로 D receipt() → B confirm_return() (회차 확정/변경, 바뀐 사람 안내문 다시)
   → 다음 외래 자동 등록: D to_reservation + D 검사(거점·중복) → reservations ("확정" 또는 "확인 필요")
```
서버 주소(`POST /receipts/text`)는 D가 붙일 코드에 들어 있어요: [for_D_server.md](for_D_server.md)

| 상황 | 동작 |
|---|---|
| 영수증 진료일·병원이 의심스러움 (미래 날짜, 등록 안 된 병원 등) | 진료 확인·귀가 확정 안 함 → 운영자 확인 |
| 예약 번호와 어르신 id가 안 맞음 | 아무것도 안 바꿈 |
| 수납 시각 없음 | 진료 확인만. 귀가 확정은 `done_time`을 넣어 다시 부르면 됨 |
| 다음 예약이 확인 필요 (시각 없음, 진료일보다 빠름 등) | 자동 등록 안 함 |
| 같은 날 같은 병원 예약이 이미 있음 | 새로 만들지 않음 |

자동 등록된 예약은 D 규칙대로 진료과·원문을 저장하지 않아요. "확정"이면 그날 운행 계획 때 B가 그대로 배차해요.

## 4. 테스트
```
cd ai_reader
python -m unittest discover tests     # 36개: B·D 실제 코드 + 임시 저장소, LLM은 가짜 응답
cd ../backend && python test_flow.py  # D 테스트도 그대로 통과
```
