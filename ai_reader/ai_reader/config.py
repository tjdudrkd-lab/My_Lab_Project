"""ai_reader 설정. 팀에서 정한 값으로 바꿔 쓰세요."""

import os

# 등록 병원: 정식 이름 → 문자·메모에 나올 수 있는 별칭 (2026-11-13 팀 결정: 원주세브란스기독병원 1곳)
# 별칭은 긴 것부터 비교해요.
# "세브란스병원"처럼 다른 병원(서울 신촌 등)일 수도 있는 말은 별칭에 넣지 마세요 (→ 확인 필요로 처리됨).
# 병원을 늘리면 여기에 한 줄씩 추가하면 돼요.
HOSPITALS = {
    "원주세브란스기독병원": [
        "원주세브란스기독병원", "원주 세브란스 기독병원", "원주 세브란스기독병원",
        "원주세브란스", "원주 세브란스", "원주기독병원", "원주 기독병원", "원주기독", "원주 기독",
    ],
}

# 외래 운영 시간 (이 범위를 벗어난 예약 시각은 확인 필요)
CLINIC_OPEN = "07:00"
CLINIC_CLOSE = "18:00"

# 병원 쉬는 날 (이날 예약이면 확인 필요). 양력 공휴일만 넣었어요.
# 설·추석 같은 음력 공휴일과 대체공휴일은 해마다 날짜가 바뀌니 HOLIDAYS에 직접 추가하세요.
CLOSED_WEEKDAYS = {6: "일요일"}  # 월=0 ... 일=6
FIXED_HOLIDAYS = {"01-01": "신정", "03-01": "삼일절", "05-05": "어린이날", "06-06": "현충일",
                  "08-15": "광복절", "10-03": "개천절", "10-09": "한글날", "12-25": "성탄절"}
HOLIDAYS = {"2027-02-06": "설날 연휴", "2027-02-07": "설날", "2027-02-08": "설날 연휴",
            "2027-02-09": "대체공휴일"}  # 확인 후 고치기


def closed_day(d) -> str | None:
    """병원 쉬는 날이면 이유, 아니면 None"""
    return (HOLIDAYS.get(d.isoformat()) or FIXED_HOLIDAYS.get(d.strftime("%m-%d"))
            or CLOSED_WEEKDAYS.get(d.weekday()))


# 남용 방지 ③: 최근 ABUSE_WINDOW_DAYS일 안에 영수증 병원·날짜가 ABUSE_LIMIT번 안 맞으면 "이용 제한 검토" 표시
ABUSE_LIMIT = 3
ABUSE_WINDOW_DAYS = 60

# 이 값보다 신뢰도가 낮으면 status = "확인 필요"
MIN_CONFIDENCE = 0.7

# 몇 달 뒤까지를 정상 예약 날짜로 볼지
MAX_MONTHS_AHEAD = 6

# 서비스 이름 (카드·안내문에 표시)
SERVICE_NAME = "한걸음"

# 다음 예약 요청 카드 (병원 접수창구용). B의 운행 시간과 맞춰 주세요.
CARD_DAYS = "평일(월~금)"
CARD_TIME_FROM = "09:00"   # 셔틀이 병원에 도착할 수 있는 이른 시각 + 여유
CARD_TIME_TO = "15:00"     # 진료가 끝난 뒤 귀가 셔틀을 탈 수 있는 늦은 시각을 생각해서
CARD_CLOSED_NOTE = "주말·공휴일은 셔틀이 쉬어요."
CARD_RETURN_NOTE = "30분 안에 귀가 셔틀을 불러 드려요."

# 운영센터 연락처 (탑승권·안내문에 표시)
CENTER_NAME = "외래 동행 셔틀 운영센터"
CENTER_PHONE = "033-000-0000"

# LLM 설정 (키는 환경변수로만! 코드·GitHub에 넣지 않기)
LLM_API_KEY = os.environ.get("ANTHROPIC_API_KEY")
# API 주소. 기본은 Anthropic. 프로그램에서 받은 MonoRouter 키를 쓰면
#   ANTHROPIC_BASE_URL=https://monogpt.kr/api/monorouter/v1/anthropic  (모델 ID도 MonoRouter 화면에 나온 이름으로)
LLM_BASE_URL = os.environ.get("ANTHROPIC_BASE_URL", "https://api.anthropic.com").rstrip("/")
LLM_MODEL = os.environ.get("AI_READER_MODEL", "claude-haiku-5-5")
LLM_TIMEOUT = 60
# 사진 → 글자 옮겨 적기 모델 (작은 글씨·손글씨가 많아 큰 모델을 기본값으로)
OCR_MODEL = os.environ.get("AI_OCR_MODEL", "claude-sonnet-5-5")
OCR_MAX_BYTES = 5 * 1024 * 1024  # API 한 장 한도. 앱에서 긴 변 1600px 정도로 줄여 보내면 충분

# 운영 매니저는 여러 도구를 순서대로 부르는 판단이 필요해서 더 큰 모델을 기본값으로
MANAGER_MODEL = os.environ.get("AI_MANAGER_MODEL", "claude-sonnet-5-5")
MANAGER_MAX_STEPS = 30  # 도구 호출 반복 상한 (무한 반복 방지)
# 운영 매니저가 안내 문구를 LLM으로 쓸지. 한 사람당 3번씩 호출돼서 30명이면 90번 → 기본은 템플릿.
# 켜려면: AI_GUIDE_LLM=1
GUIDE_USE_LLM = os.environ.get("AI_GUIDE_LLM", "0") == "1"

# 검사·진료 종류별 예상 병원 체류 시간 (시간). 규칙 기반 판독과 LLM 결과 보정에 씀.
# 접수·대기·회복 포함 대략값. 팀에서 병원에 물어보고 고치세요.
STAY_HOURS = [
    ("대장내시경", 4.0),
    ("수면내시경", 3.0),
    ("위내시경", 2.0),
    ("내시경", 2.5),
    ("백내장", 6.0),
    ("수술", 6.0),
    ("항암", 5.0),
    ("투석", 5.0),
    ("MRI", 2.0),
    ("CT", 2.0),
    ("초음파", 1.5),
    ("산동검사", 2.0),
    ("혈액검사", 1.5),
    ("피검사", 1.5),
    ("채혈", 1.0),
    ("물리치료", 1.5),
    ("재활", 1.5),
    ("주사", 1.0),
]
DEFAULT_STAY_HOURS = 2.0  # 일반 외래 진료 (대기 포함)
