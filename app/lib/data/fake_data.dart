/// 가짜 데이터. 일부러 JSON(Map) 모양 그대로 적어 둠.
/// 다음 주에 Firestore에서 받아오는 데이터도 Map이라 그대로 바꿔 끼우면 됨.

// ── 예약 (shared/schema.json 모양) ──────────────────────────
const Map<String, dynamic> _r1 = {
  'hospital': '강릉아산병원',
  'date': '2026-11-20',
  'time': '10:30',
  'doc_type': '예약증',
  'prep': ['전날 밤 9시 이후 금식'],
  'need_companion': true,
  'stay_hours': 2.5,
  'confidence': 0.92,
};

const Map<String, dynamic> _r2 = {
  'hospital': '원주세브란스기독병원',
  'date': '2026-11-20',
  'time': '14:00',
  'doc_type': '예약증',
  'prep': ['먹고 있는 약 목록 챙기기'],
  'need_companion': false,
  'stay_hours': 1.5,
  'confidence': 0.88,
};

const Map<String, dynamic> _r3 = {
  'hospital': '한림대 춘천성심병원',
  'date': '2026-11-23',
  'time': '09:00',
  'doc_type': '검사 안내문',
  'prep': ['검사 8시간 전부터 금식', '신분증 챙기기'],
  'need_companion': true,
  'stay_hours': 3.0,
  'confidence': 0.95,
};

const Map<String, dynamic> _r4 = {
  'hospital': '강원대학교병원',
  'date': '2026-11-24',
  'time': '11:00',
  'doc_type': '예약증',
  'prep': [],
  'need_companion': false,
  'stay_hours': 1.0,
  'confidence': 0.55, // 낮은 신뢰도 → "확인 필요" 테스트용
};

const List<Map<String, dynamic>> fakeReservationJson = [_r1, _r2, _r3, _r4];

// ── 보호자 화면용: 가족의 예약 + 탑승/귀가 정보 ─────────────────
// 임시 모양. 실제로는 users + reservations + plans를 합쳐서 만들게 됨.
// backend/firestore_structure.md 확정되면 필드 이름 맞출 것.
const List<Map<String, dynamic>> fakeGuardianTripJson = [
  {
    'elder_name': '김순자',
    'relation': '어머니',
    'reservation': _r1,
    'pickup_point': '하장면 마을회관',
    'pickup_time': '07:40',
    'return_time': '13:30',
  },
  {
    'elder_name': '김순자',
    'relation': '어머니',
    'reservation': _r3,
    'pickup_point': '하장면 마을회관',
    'pickup_time': '06:50',
    'return_time': '12:40',
  },
  {
    'elder_name': '박만석',
    'relation': '아버지',
    'reservation': _r4,
    'pickup_point': '도계읍 버스정류장',
    'pickup_time': '08:30',
    'return_time': '12:30',
  },
];

// ── 알림 (보호자용) ────────────────────────────────────────
// type: schedule(일정) / boarding(탑승) / return(귀가) / check(확인 필요)
const List<Map<String, dynamic>> fakeNotificationJson = [
  {
    'type': 'schedule',
    'title': '내일 병원 일정이 있어요',
    'body': '어머니: 11월 20일 오전 10시 30분 강릉아산병원. 전날 밤 9시 이후 금식이에요.',
    'time': '2026-11-19 18:00',
    'read': true,
  },
  {
    'type': 'boarding',
    'title': '어머니가 차에 탔어요',
    'body': '하장면 마을회관에서 오전 7시 42분에 탔어요.',
    'time': '2026-11-20 07:42',
    'read': false,
  },
  {
    'type': 'return',
    'title': '귀가 차가 곧 출발해요',
    'body': '강릉아산병원 앞에서 오후 1시 30분에 출발해요.',
    'time': '2026-11-20 13:10',
    'read': false,
  },
  {
    'type': 'check',
    'title': '예약 확인이 필요해요',
    'body': '아버지의 강원대학교병원 예약증 글자가 잘 안 보여서 직원이 확인하고 있어요.',
    'time': '2026-11-18 15:20',
    'read': true,
  },
];
