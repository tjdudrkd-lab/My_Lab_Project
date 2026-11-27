import 'reservation.dart';

/// 어르신 한 분의 병원 다녀오는 하루 (예약 + 배차 + 진행 상황).
/// 어르신 홈, 탑승권, 보호자 화면이 함께 씀.
/// 임시 모양: firestore_structure.md와 B의 make_plan 결과가 확정되면 필드 이름 맞출 것.
class Trip {
  final String elderName; // "김순자"
  final String relation; // 보호자 기준 관계 "어머니"
  final String vehicleId; // "V1" (화면에는 vehicleLabel로 "1호차")
  final String driverPhone;
  final Reservation reservation;
  final String pickupPoint; // "부론면 행정복지센터 앞"
  final String pickupTime; // "09:00"
  final String pickupHint; // "차가 10분 뒤에 와요"
  final String hospitalArriveTime; // "10:00"
  final String returnTime; // 귀가 차 병원 출발 "13:30"
  final String returnPoint; // "병원 정문 앞"
  final String homeTime; // 집 도착 예상 "14:30"
  final String nowStatus; // "진료 받는 중"
  final List<TripEvent> events;
  final String dayWord; // "오늘은" / "내일은" / "11월 20일 (금)은"
  final String note; // 대체 수단 필요 등 운영 안내 (없으면 빈 칸)

  const Trip({
    required this.elderName,
    required this.relation,
    required this.vehicleId,
    required this.driverPhone,
    required this.reservation,
    required this.pickupPoint,
    required this.pickupTime,
    required this.pickupHint,
    required this.hospitalArriveTime,
    required this.returnTime,
    required this.returnPoint,
    required this.homeTime,
    required this.nowStatus,
    required this.events,
    this.dayWord = '오늘은',
    this.note = '',
  });

  factory Trip.fromJson(Map<String, dynamic> json) {
    return Trip(
      elderName: json['elder_name'] as String? ?? '',
      relation: json['relation'] as String? ?? '',
      vehicleId: json['vehicle_id'] as String? ?? '',
      driverPhone: json['driver_phone'] as String? ?? '',
      reservation: Reservation.fromJson(
          Map<String, dynamic>.from(json['reservation'] as Map)),
      pickupPoint: json['pickup_point'] as String? ?? '',
      pickupTime: json['pickup_time'] as String? ?? '',
      pickupHint: json['pickup_hint'] as String? ?? '',
      hospitalArriveTime: json['hospital_arrive_time'] as String? ?? '',
      returnTime: json['return_time'] as String? ?? '',
      returnPoint: json['return_point'] as String? ?? '',
      homeTime: json['home_time'] as String? ?? '',
      nowStatus: json['now_status'] as String? ?? '',
      dayWord: json['day_word'] as String? ?? '오늘은',
      note: json['note'] as String? ?? '',
      events: (json['events'] as List? ?? const [])
          .map((e) => TripEvent.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }

  /// 운행 계획에 탑승 시각이 잡혔는지 (계획 전이면 false)
  bool get hasPickup => pickupTime.isNotEmpty;

  /// 영수증("진료 끝")을 보내서 귀가 차 시각이 약속됐는지
  bool get hasReturn => returnTime.isNotEmpty;

  /// "김순자" → "순자"
  String get givenName =>
      elderName.length >= 3 ? elderName.substring(1) : elderName;

  /// 판독한 예약으로 바꿔 끼운 사본 (탑승권 만들 때 사용)
  Trip withReservation(Reservation r) {
    return Trip(
      elderName: elderName,
      relation: relation,
      vehicleId: vehicleId,
      driverPhone: driverPhone,
      reservation: r,
      pickupPoint: pickupPoint,
      pickupTime: pickupTime,
      pickupHint: pickupHint,
      hospitalArriveTime: hospitalArriveTime,
      returnTime: returnTime,
      returnPoint: returnPoint,
      homeTime: homeTime,
      nowStatus: nowStatus,
      events: events,
      dayWord: dayWord,
      note: note,
    );
  }
}

/// 다녀오는 길의 한 단계 (보호자 화면 타임라인)
class TripEvent {
  final String title; // "차에 탔어요"
  final String place; // "부론면 행정복지센터 앞"
  final String time; // "09:02", "10:30~"
  final String state; // done(지남) / now(지금) / next(아직)

  const TripEvent({
    required this.title,
    required this.place,
    required this.time,
    required this.state,
  });

  factory TripEvent.fromJson(Map<String, dynamic> json) {
    return TripEvent(
      title: json['title'] as String? ?? '',
      place: json['place'] as String? ?? '',
      time: json['time'] as String? ?? '',
      state: json['state'] as String? ?? 'next',
    );
  }

  bool get isDone => state == 'done';
  bool get isNow => state == 'now';
}
