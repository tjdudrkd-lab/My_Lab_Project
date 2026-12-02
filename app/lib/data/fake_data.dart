/// 가짜 데이터. 일부러 JSON(Map) 모양 그대로 적어 둠.
/// 다음 주에 Firestore에서 받아오는 데이터도 Map이라 그대로 바꿔 끼우면 됨.
///
/// 운행 범위(11/12 변경): 원주 지역, 원주세브란스기독병원 셔틀만 운행.

const String serviceHospital = '원주세브란스기독병원';

// ── 예약 (shared/schema.json 모양) ──────────────────────────
const Map<String, dynamic> _r1 = {
  'patient_name': '김순자',
  'hospital': serviceHospital,
  'department': '소화기내과 수면내시경',
  'date': '2026-11-20',
  'time': '10:30',
  'doc_type': '예약증',
  'prep': ['전날 밤 9시부터 금식'],
  'need_companion': true,
  'stay_hours': 2.5,
  'confidence': 0.92,
};

const Map<String, dynamic> _r2 = {
  'patient_name': '이말순',
  'hospital': serviceHospital,
  'department': '내과 정기 진료',
  'date': '2026-11-20',
  'time': '14:00',
  'doc_type': '예약증',
  'prep': ['먹고 있는 약 목록 챙기기'],
  'need_companion': false,
  'stay_hours': 1.5,
  'confidence': 0.88,
};

const Map<String, dynamic> _r3 = {
  'patient_name': '김순자',
  'hospital': serviceHospital,
  'department': '심장 초음파 검사',
  'date': '2026-11-23',
  'time': '09:00',
  'doc_type': '검사 안내문',
  'prep': ['검사 8시간 전부터 금식', '신분증 챙기기'],
  'need_companion': true,
  'stay_hours': 3.0,
  'confidence': 0.95,
};

const Map<String, dynamic> _r4 = {
  'patient_name': '박만석',
  'hospital': serviceHospital,
  'department': '',
  'date': '2026-11-24',
  'time': '11:00',
  'doc_type': '예약증',
  'prep': [],
  'need_companion': false,
  'stay_hours': 1.0,
  'confidence': 0.55, // 낮은 신뢰도 → "확인 필요" 테스트용
};

const Map<String, dynamic> _r5 = {
  'patient_name': '오복례',
  'hospital': serviceHospital,
  'department': '',
  'date': '2026-11-25',
  'time': '15:00',
  'doc_type': '안내문',
  'prep': ['혈압약은 평소대로 먹기'],
  'need_companion': false,
  'stay_hours': 2.0,
  'confidence': 0.62, // 낮은 신뢰도 → "확인 필요" 테스트용
};

const List<Map<String, dynamic>> fakeReservationJson = [_r1, _r2, _r3, _r4, _r5];

// ── 다녀오는 하루 (어르신 홈·탑승권·보호자 화면용) ─────────────────
// 임시 모양. 실제로는 users + reservations + plans를 합쳐서 만들게 됨.
// state: done(지남) / now(지금) / next(아직)
const List<Map<String, dynamic>> fakeTripJson = [
  {
    'elder_name': '김순자',
    'relation': '어머니',
    'vehicle_id': 'V1',
    'driver_phone': '010-1234-5678',
    'reservation': _r1,
    'pickup_point': '부론면 행정복지센터 앞',
    'pickup_time': '09:00',
    'pickup_hint': '차가 10분 뒤에 와요',
    'hospital_arrive_time': '10:00',
    'return_time': '13:30',
    'return_point': '병원 정문 앞',
    'home_time': '14:30',
    'now_status': '진료 받는 중',
    'events': [
      {'title': '차에 탔어요', 'place': '부론면 행정복지센터 앞', 'time': '09:02', 'state': 'done'},
      {'title': '병원 도착', 'place': '', 'time': '10:01', 'state': 'done'},
      {'title': '진료 중', 'place': '', 'time': '10:30~', 'state': 'now'},
      {'title': '귀가 차 출발', 'place': '병원 정문 앞', 'time': '13:30', 'state': 'next'},
    ],
  },
  {
    'elder_name': '박만석',
    'relation': '아버지',
    'vehicle_id': 'V2',
    'driver_phone': '010-2345-6789',
    'reservation': _r4,
    'pickup_point': '귀래면 행정복지센터 앞',
    'pickup_time': '09:50',
    'pickup_hint': '아침 9시 40분까지 나와 계세요',
    'hospital_arrive_time': '10:40',
    'return_time': '12:30',
    'return_point': '병원 정문 앞',
    'home_time': '13:20',
    'now_status': '출발 기다리는 중',
    'events': [
      {'title': '차 타기', 'place': '귀래면 행정복지센터 앞', 'time': '09:50', 'state': 'next'},
      {'title': '병원 도착', 'place': '', 'time': '10:40', 'state': 'next'},
      {'title': '진료', 'place': '', 'time': '11:00~', 'state': 'next'},
      {'title': '귀가 차 출발', 'place': '병원 정문 앞', 'time': '12:30', 'state': 'next'},
    ],
  },
];

// ── 알림 (보호자용) ────────────────────────────────────────
// type: schedule(일정) / boarding(탑승) / return(귀가) / check(확인 필요)
const List<Map<String, dynamic>> fakeNotificationJson = [
  {
    'type': 'schedule',
    'title': '내일 병원 일정이 있어요',
    'body': '어머니: 11월 20일 오전 10시 30분 원주세브란스기독병원. 전날 밤 9시부터 금식이에요.',
    'time': '2026-11-19 18:00',
    'read': true,
  },
  {
    'type': 'boarding',
    'title': '어머니가 차에 탔어요',
    'body': '부론면 행정복지센터 앞에서 오전 9시 2분에 1호차를 탔어요.',
    'time': '2026-11-20 09:02',
    'read': false,
  },
  {
    'type': 'return',
    'title': '귀가 차가 곧 출발해요',
    'body': '원주세브란스기독병원 정문 앞에서 오후 1시 30분에 출발해요.',
    'time': '2026-11-20 13:10',
    'read': false,
  },
  {
    'type': 'check',
    'title': '예약 확인이 필요해요',
    'body': '아버지의 예약증 글자가 잘 안 보여서 직원이 확인하고 있어요.',
    'time': '2026-11-18 15:20',
    'read': true,
  },
];

/// 어르신 알림함 (체험용)
const List<Map<String, dynamic>> fakeElderNotificationJson = [
  {
    'type': 'schedule',
    'title': '11월 20일 (금) 병원 가는 날 안내',
    'body': '김순자 어르신, 내일 병원 가는 날이에요.\n내일 오전 9시에 부론면 행정복지센터 앞에서 차를 타세요.\n전날 밤 9시부터 금식이에요.',
    'time': '2026-11-19 17:30',
    'read': false,
  },
];

/// 기사 알림함 (체험용)
const List<Map<String, dynamic>> fakeDriverNotificationJson = [
  {
    'type': 'drive',
    'title': '11월 20일 (금) 1호차 승객 3명',
    'body': '09:00 부론면 행정복지센터 앞 김순자 → 원주세브란스기독병원 10:30\n09:20 문막읍 행정복지센터 앞 박영호 → 원주세브란스기독병원 11:00',
    'time': '2026-11-19 17:30',
    'read': false,
  },
];

// ── 운행 계획 (기사·운영자 화면용) ─────────────────────────────
// B의 make_plan() 결과와 같은 모양 (trips: 가는편/오는편 운행 목록). 서버 데이터도 같은 코드로 읽음.
// 운행 계획에는 이름이 없어서 user_id → 이름을 따로 둠.
const Map<String, String> fakeUserNames = {
  'u101': '김순자',
  'u102': '이말순',
  'u103': '최영수',
  'u104': '정옥희',
  'u105': '박영자',
  'u106': '정만수',
  'u107': '한상철',
  'u108': '오복례',
  'u109': '윤기남',
};

Map<String, dynamic> _rider(String rid, String uid, String appt,
        {bool companion = false, String note = '', bool? confirmed}) =>
    {
      'reservation_id': rid,
      'user_id': uid,
      'appointment': appt,
      'need_companion': companion,
      'note': note,
      if (confirmed != null) 'confirmed': confirmed,
    };

final Map<String, dynamic> fakePlanJson = {
  'date': '2026-11-20',
  'status': '승인 대기',
  'trips': [
    {
      'trip_id': '2026-11-20_R3_out_1',
      'direction': '가는편',
      'route_name': '북부 (소초·호저)',
      'vehicle': 'V3',
      'depart_time': '08:40',
      'arrive_time': '09:30',
      'stops': [
        {'stop': 'S5', 'stop_name': '소초면 행정복지센터 앞', 'time': '08:40', 'riders': [
          _rider('f105', 'u105', '10:00'),
        ]},
        {'stop': 'S6', 'stop_name': '호저면 행정복지센터 앞', 'time': '09:00', 'riders': [
          _rider('f106', 'u106', '10:00', companion: true, note: '동행 필요, 수면·마취 후 귀가(거동 주의)'),
        ]},
      ],
    },
    {
      'trip_id': '2026-11-20_R1_out_1',
      'direction': '가는편',
      'route_name': '서부 (부론·문막·흥업)',
      'vehicle': 'V1',
      'depart_time': '09:00',
      'arrive_time': '10:00',
      'stops': [
        {'stop': 'S2', 'stop_name': '부론면 행정복지센터 앞', 'time': '09:00', 'riders': [
          _rider('f101', 'u101', '10:30', companion: true, note: '동행 필요, 귀가 시 보호자 대기'),
          _rider('f102', 'u102', '11:00'),
        ]},
        {'stop': 'S1', 'stop_name': '문막읍 행정복지센터 앞', 'time': '09:20', 'riders': [
          _rider('f103', 'u103', '10:30', note: '지팡이 사용, 승하차 도움'),
          _rider('f104', 'u104', '11:30'),
        ]},
        {'stop': 'S7', 'stop_name': '흥업면 행정복지센터 앞', 'time': '09:40', 'riders': [
          _rider('f107', 'u107', '11:30'),
        ]},
      ],
    },
    {
      'trip_id': '2026-11-20_R3_ret_1220',
      'direction': '오는편',
      'route_name': '북부 (소초·호저)',
      'vehicle': 'V3',
      'depart_time': '12:20',
      'arrive_time': '13:00',
      'stops': [
        {'stop': 'S6', 'stop_name': '호저면 행정복지센터 앞', 'time': '12:45', 'riders': [
          _rider('f106', 'u106', '10:00', companion: true, note: '동행 필요', confirmed: true),
        ]},
        {'stop': 'S5', 'stop_name': '소초면 행정복지센터 앞', 'time': '13:00', 'riders': [
          _rider('f105', 'u105', '10:00', confirmed: true),
        ]},
      ],
    },
    {
      'trip_id': '2026-11-20_R2_out_1',
      'direction': '가는편',
      'route_name': '남부 (신림·귀래)',
      'vehicle': 'V2',
      'depart_time': '12:40',
      'arrive_time': '13:30',
      'stops': [
        {'stop': 'S4', 'stop_name': '신림면 행정복지센터 앞', 'time': '12:40', 'riders': [
          _rider('f108', 'u108', '14:00'),
        ]},
        {'stop': 'S3', 'stop_name': '귀래면 행정복지센터 앞', 'time': '13:00', 'riders': [
          _rider('f109', 'u109', '14:00', companion: true, note: '동행 필요'),
        ]},
      ],
    },
    {
      'trip_id': '2026-11-20_R1_ret_1330',
      'direction': '오는편',
      'route_name': '서부 (부론·문막·흥업)',
      'vehicle': 'V1',
      'depart_time': '13:30',
      'arrive_time': '14:30',
      'stops': [
        {'stop': 'S1', 'stop_name': '문막읍 행정복지센터 앞', 'time': '14:00', 'riders': [
          _rider('f103', 'u103', '10:30', confirmed: true),
        ]},
        {'stop': 'S2', 'stop_name': '부론면 행정복지센터 앞', 'time': '14:30', 'riders': [
          _rider('f101', 'u101', '10:30', companion: true, note: '귀가 시 보호자 대기', confirmed: true),
          _rider('f102', 'u102', '11:00', confirmed: false),
        ]},
      ],
    },
    {
      'trip_id': '2026-11-20_R1_ret_1430',
      'direction': '오는편',
      'route_name': '서부 (부론·문막·흥업)',
      'vehicle': '예비1',
      'depart_time': '14:30',
      'arrive_time': '15:10',
      'stops': [
        {'stop': 'S7', 'stop_name': '흥업면 행정복지센터 앞', 'time': '14:45', 'riders': [
          _rider('f107', 'u107', '11:30', confirmed: false),
        ]},
        {'stop': 'S1', 'stop_name': '문막읍 행정복지센터 앞', 'time': '15:10', 'riders': [
          _rider('f104', 'u104', '11:30', confirmed: false),
        ]},
      ],
    },
    {
      'trip_id': '2026-11-20_R2_ret_1540',
      'direction': '오는편',
      'route_name': '남부 (신림·귀래)',
      'vehicle': 'V2',
      'depart_time': '15:40',
      'arrive_time': '16:40',
      'stops': [
        {'stop': 'S4', 'stop_name': '신림면 행정복지센터 앞', 'time': '16:10', 'riders': [
          _rider('f108', 'u108', '14:00', confirmed: false),
        ]},
        {'stop': 'S3', 'stop_name': '귀래면 행정복지센터 앞', 'time': '16:40', 'riders': [
          _rider('f109', 'u109', '14:00', companion: true, note: '동행 필요', confirmed: false),
        ]},
      ],
    },
  ],
  'excluded': [
    {'reservation_id': 'r029', 'reason': '확인 필요'},
  ],
  'warnings': <String>[],
};
