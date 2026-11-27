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

// ── 운행 계획 (기사·운영자 화면용) ─────────────────────────────
// 임시 모양: B의 make_plan() 실제 출력(trips)에 맞춰 바꿀 예정. 거점·차량 이름은 B 기준.
// V1: 서부(부론·문막·흥업) 오전, V2: 남부(신림·귀래) 오후, V3: 북부(소초·호저) 오전
const Map<String, dynamic> fakePlanJson = {
  'date': '2026-11-20',
  'status': 'pending', // pending(승인 전) / approved(승인됨)
  'vehicles': [
    {
      'id': 'V1',
      'hospital': serviceHospital,
      'depart_time': '09:00',
      'arrive_time': '10:00',
      'stops': [
        {
          'order': 1,
          'pickup_point': '부론면 행정복지센터 앞',
          'pickup_time': '09:00',
          'passengers': [
            {'name': '김순자', 'appointment_time': '10:30', 'need_companion': true, 'note': '동행 필요 · 귀가 시 보호자 대기'},
            {'name': '이말순', 'appointment_time': '11:00', 'need_companion': false, 'note': ''},
          ],
        },
        {
          'order': 2,
          'pickup_point': '문막읍 행정복지센터 앞',
          'pickup_time': '09:20',
          'passengers': [
            {'name': '최영수', 'appointment_time': '10:30', 'need_companion': false, 'note': '지팡이 사용 · 승하차 도움'},
            {'name': '정옥희', 'appointment_time': '11:30', 'need_companion': false, 'note': ''},
          ],
        },
        {
          'order': 3,
          'pickup_point': '흥업면 행정복지센터 앞',
          'pickup_time': '09:40',
          'passengers': [
            {'name': '한상철', 'appointment_time': '11:30', 'need_companion': false, 'note': ''},
          ],
        },
      ],
      'return_trips': [
        {'round': 1, 'depart_time': '13:30', 'passengers': ['김순자', '최영수', '이말순']},
        {'round': 2, 'depart_time': '14:30', 'passengers': ['정옥희', '한상철']},
      ],
    },
    {
      'id': 'V2',
      'hospital': serviceHospital,
      'depart_time': '12:40',
      'arrive_time': '13:30',
      'stops': [
        {
          'order': 1,
          'pickup_point': '신림면 행정복지센터 앞',
          'pickup_time': '12:40',
          'passengers': [
            {'name': '오복례', 'appointment_time': '14:00', 'need_companion': false, 'note': ''},
          ],
        },
        {
          'order': 2,
          'pickup_point': '귀래면 행정복지센터 앞',
          'pickup_time': '13:00',
          'passengers': [
            {'name': '윤기남', 'appointment_time': '14:00', 'need_companion': true, 'note': '동행 필요'},
          ],
        },
      ],
      'return_trips': [
        {'round': 1, 'depart_time': '15:40', 'passengers': ['오복례', '윤기남']},
      ],
    },
    {
      'id': 'V3',
      'hospital': serviceHospital,
      'depart_time': '08:40',
      'arrive_time': '09:30',
      'stops': [
        {
          'order': 1,
          'pickup_point': '소초면 행정복지센터 앞',
          'pickup_time': '08:40',
          'passengers': [
            {'name': '박영자', 'appointment_time': '10:00', 'need_companion': false, 'note': ''},
          ],
        },
        {
          'order': 2,
          'pickup_point': '호저면 행정복지센터 앞',
          'pickup_time': '09:00',
          'passengers': [
            {'name': '정만수', 'appointment_time': '10:00', 'need_companion': true, 'note': '수면내시경 · 귀가 시 거동 주의'},
          ],
        },
      ],
      'return_trips': [
        {'round': 1, 'depart_time': '12:20', 'passengers': ['박영자', '정만수']},
      ],
    },
  ],
};
