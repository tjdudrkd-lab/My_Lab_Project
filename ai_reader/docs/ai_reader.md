# ai_reader 사용 설명서 (D파트 연결용)

```python
from ai_reader import read_text, read_document, make_guide, make_ticket_pdf, make_voice
```

| 함수 | 입력 | 출력 | 상태 |
|---|---|---|---|
| `read_document(image_bytes)` | 사진 바이트 | 판독 JSON | 사진 → 글자(`image_to_text`, 이미지 LLM) → `read_text`. LLM 키 없으면 `PhotoReadingUnavailable`. `stub=True`면 예전 가짜 결과 |
| `image_to_text(image_bytes)` | 사진 바이트 (JPG·PNG·WEBP, 5MB 이하) | 옮겨 적은 글자 | 해석은 안 함. 개인정보는 *로 가림 |
| `read_receipt_image(image_bytes)` | 영수증 사진 | `read_receipt` 결과 | |
| `read_text(text, today=None, use_llm=True)` | 예약 문자·메모 | 판독 JSON | LLM 판독 + 규칙 검증. 키가 없으면 규칙 기반으로 대신 판독 |
| `make_guide(reservation, plan, target, today=None)` | 아래 참고 | 안내 문구 `str` | target: `"senior"` · `"guardian"` · `"driver"` |
| `make_ticket_pdf(reservation, plan, out_path)` | 아래 참고 | PDF 경로 | 같은 이름의 .html도 저장. PDF는 A 폴더의 한글 글꼴로 직접 그림 (브라우저 필요 없음) |
| `make_voice(text, out_path)` | 어르신 안내 문구 | 음성 파일 경로 (.mp3 또는 .wav) | edge-tts / gTTS / pyttsx3 중 설치된 것 |

## 1. 판독 JSON (`read_text`, `read_document` 출력)

```json
{
  "status": "정상",
  "confidence": 0.85,
  "issues": [],
  "notes": ["규칙 기반 판독 (LLM 미사용)"],
  "hospital": "원주세브란스기독병원",
  "hospital_registered": true,
  "department": "소화기내과",
  "purpose": "수면내시경",
  "visit_date": "2026-11-20",
  "visit_time": "10:30",
  "need_companion": true,
  "need_fasting": true,
  "prep": ["전날 밤 9시 이후 금식"],
  "stay_hours": 3.0,
  "source": "rule",
  "source_text": "11월 20일 10시 30분 원주세브란스기독병원 ..."
}
```

| 필드 | 타입 | 설명 |
|---|---|---|
| status | `"정상"` \| `"확인 필요"` | issues가 하나라도 있으면 "확인 필요" → **운영자가 사람 눈으로 확인 후 배차** |
| confidence | 0~1 | 0.7 미만이면 확인 필요 |
| issues | string[] | 확인 필요 사유 (등록 병원 아님, 없는 날짜, 지난 날짜, 요일 불일치, 시각 없음, 외래 시간 밖, 신뢰도 낮음) |
| notes | string[] | 참고 (오후로 가정함, 규칙 기반 사용 등). 상태에는 영향 없음 |
| hospital | string \| null | 등록 병원이면 정식 이름으로 통일 (원주기독병원, 원주 세브란스 → 원주세브란스기독병원) |
| hospital_registered | bool | 등록 병원(`ai_reader/config.py`, 현재 원주세브란스기독병원 1곳)인지 |
| department, purpose | string \| null | 진료과, 진료·검사 이름 |
| visit_date | `"YYYY-MM-DD"` \| null | 예약 날짜 |
| visit_time | `"HH:MM"` \| null | 예약 시각 (24시간) |
| need_companion | bool | 보호자·동행 필요 (명시, 또는 수면·산동·수술·항암) |
| need_fasting | bool | 금식 필요 |
| prep | string[] | 준비사항 (원문 의미 그대로) |
| stay_hours | number | 병원 체류 예상 시간 → **배차의 귀가 시각 계산에 사용** |
| source | `"llm"` \| `"rule"` \| `"stub"` | 누가 판독했는지 |
| source_text | string | 입력 원문 |

## 2. 안내물 입력

**reservation** = 판독 JSON + 사람 정보
```python
reservation = {"senior_name": "김순자", "village": "A마을", **read_text(문자)}
```

**plan** = D파트 배차 결과 (이 형식을 제안해요. 바꾸면 알려 주세요)
```json
{
  "ticket_no": "T-1120-01",
  "pickup_at": "2026-11-20T08:10",
  "pickup_place": "A마을 마을회관 앞",
  "return_at": "2026-11-20T14:30",
  "driver_name": "박기사",
  "vehicle_no": "12가 3456",
  "driver_phone": "010-3000-0001",
  "guardian_waiting": true,
  "notes": ["지팡이 사용"]
}
```
`pickup_at`, `pickup_place`만 꼭 있으면 되고, 나머지는 없으면 그 줄을 빼고 만들어요.

## 3. 안전장치
- **판독**: LLM이 낸 결과도 규칙 검증을 똑같이 거쳐요 (등록 병원, 실제 있는 날짜, 요일, 외래 시간, 신뢰도).
- **안내 문구**: LLM 문구가 탑승 시각·장소·금식 안내를 빠뜨리거나, 어르신 문장이 너무 길거나, "08:10" 같은 숫자 표기를 쓰면 버리고 템플릿 문구를 써요. `make_guide(..., return_meta=True)`로 어느 쪽을 썼는지 볼 수 있어요.
- LLM 호출이 실패해도 예외로 멈추지 않고 규칙 기반·템플릿으로 계속 동작해요.

## 4. 사진 판독 (2026-11-28)
사진은 이미지 입력 LLM이 **글자만 옮겨 적고**, 해석과 규칙 검증은 글자 판독과 똑같이 `read_text` / `read_receipt`가 해요.
```python
from ai_reader import read_document, read_receipt_image, image_to_text, PhotoReadingUnavailable
try:
    r = read_document(photo_bytes)          # = read_text(image_to_text(photo_bytes))
except PhotoReadingUnavailable as e:
    print(e)                                # 화면에 그대로 보여 줘도 되는 쉬운 안내
```
- LLM 키가 없으면 `"사진 판독이 아직 켜져 있지 않아요. \"글자로 입력\"을 써 주세요."`
- 서버 주소 코드(D용): [for_D_server.md](for_D_server.md)
- 모델: `AI_OCR_MODEL` (기본 claude-sonnet-5-5)
