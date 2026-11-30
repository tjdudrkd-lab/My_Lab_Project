import '../data/stops.dart';

/// 하루 운행 계획. 서버 plans/{날짜} 문서 = B의 make_plan() 결과 모양 그대로 읽음.
/// (dispatch/README.md, backend/firestore_structure.md 참고)
///
/// trips 1건 = 차 한 번 오가는 운행 (가는편 / 오는편). 같은 차가 하루에 여러 번 운행함.
class Plan {
  final String date; // "2026-11-20"
  final String status; // 승인 대기 / 승인됨 / 반려
  final List<Leg> legs; // 모든 운행 (출발 시각 순)
  final List<Excluded> excluded; // 배차에서 빠진 예약 ('확인 필요' 등)
  final List<String> warnings;
  final bool byManager; // AI 운영 매니저가 만든 계획인지 (승인 주소가 다름)
  /// 운영자가 따로 승인한 운행 id (운행별 선택 승인, 서버 GET /plans/{날짜}/approvals)
  final Set<String> approvedTrips;

  const Plan({
    required this.date,
    required this.status,
    required this.legs,
    this.excluded = const [],
    this.warnings = const [],
    this.byManager = false,
    this.approvedTrips = const {},
  });

  /// names: user_id → 이름 (운행 계획에는 이름이 없어서 따로 받아 채움)
  factory Plan.fromJson(Map<String, dynamic> json,
      {Map<String, String> names = const {}}) {
    final legs = [
      for (final t in (json['trips'] as List? ?? const []))
        Leg.fromJson(Map<String, dynamic>.from(t as Map), names),
    ]..sort((a, b) => a.departTime.compareTo(b.departTime));
    return Plan(
      date: json['date'] as String? ?? '',
      status: json['status'] as String? ?? '승인 대기',
      legs: legs,
      excluded: [
        for (final e in (json['excluded'] as List? ?? const []))
          Excluded.fromJson(Map<String, dynamic>.from(e as Map)),
      ],
      warnings: [
        for (final w in (json['warnings'] as List? ?? const [])) w.toString(),
      ],
      byManager: json['manager'] != null,
    );
  }

  /// 상태만 바꾼 사본 (가짜 데이터에서 승인 표시용)
  Plan withStatus(String newStatus) => Plan(
        date: date,
        status: newStatus,
        legs: legs,
        excluded: excluded,
        warnings: warnings,
        byManager: byManager,
        approvedTrips: approvedTrips,
      );

  /// 승인된 운행만 바꾼 사본. 운행이 다 승인되면 계획도 '승인됨'
  Plan withApprovedTrips(Set<String> trips) {
    final all = legs.isNotEmpty && legs.every((l) => trips.contains(l.tripId));
    return Plan(
      date: date,
      status: (all && !isRejected) ? '승인됨' : status,
      legs: legs,
      excluded: excluded,
      warnings: warnings,
      byManager: byManager,
      approvedTrips: trips,
    );
  }

  bool get isApproved => status == '승인됨';

  /// 이 운행이 승인됐는지 (계획 전체 승인이면 모두 승인)
  bool isLegApproved(Leg leg) => isApproved || approvedTrips.contains(leg.tripId);
  int get approvedLegCount => legs.where(isLegApproved).length;

  /// 일부 운행만 승인된 상태
  bool get isPartlyApproved => !isApproved && approvedLegCount > 0;
  bool get isRejected => status == '반려';

  /// 차량별로 묶기: V1, V2, V3, 예비1 순서
  List<Vehicle> get vehicles {
    final ids = <String>[];
    for (final l in legs) {
      if (l.vehicle.isNotEmpty && !ids.contains(l.vehicle)) ids.add(l.vehicle);
    }
    const order = [...regularVehicles, ...spareVehicles];
    int rank(String id) {
      final i = order.indexOf(id);
      return i < 0 ? order.length : i;
    }

    ids.sort((a, b) => rank(a).compareTo(rank(b)));
    return [
      for (final id in ids)
        Vehicle(id: id, legs: legs.where((l) => l.vehicle == id).toList()),
    ];
  }

  /// 가는 편 승객 수 (= 그날 이용하는 사람 수)
  int get passengerCount =>
      legs.where((l) => l.isOutbound).fold(0, (sum, l) => sum + l.passengerCount);

  int get companionCount =>
      legs.where((l) => l.isOutbound).fold(0, (sum, l) => sum + l.companionCount);
}

/// 차 한 대의 하루 운행 묶음
class Vehicle {
  final String id; // "V1", "예비1" (화면에는 vehicleLabel로 "1호차")
  final List<Leg> legs;

  const Vehicle({required this.id, required this.legs});

  bool get isSpare => spareVehicles.contains(id);
  String get firstDepart => legs.isEmpty ? '' : legs.first.departTime;
  int get passengerCount => legs.fold(0, (sum, l) => sum + l.passengerCount);
  int get companionCount =>
      legs.where((l) => l.isOutbound).fold(0, (sum, l) => sum + l.companionCount);
}

/// 운행 1건 (가는편: 마을 → 병원 / 오는편: 병원 → 마을)
class Leg {
  final String tripId;
  final String direction; // "가는편" / "오는편"
  final String routeName; // "서부 (부론·문막)"
  final String vehicle;
  final String departTime;
  final String arriveTime;
  final List<Stop> stops;

  const Leg({
    required this.tripId,
    required this.direction,
    required this.routeName,
    required this.vehicle,
    required this.departTime,
    required this.arriveTime,
    required this.stops,
  });

  factory Leg.fromJson(Map<String, dynamic> json, Map<String, String> names) {
    final stops = [
      for (final s in (json['stops'] as List? ?? const []))
        Stop.fromJson(Map<String, dynamic>.from(s as Map), names),
    ]..sort((a, b) => a.time.compareTo(b.time));
    return Leg(
      tripId: json['trip_id'] as String? ?? '',
      direction: json['direction'] as String? ?? '가는편',
      routeName: json['route_name'] as String? ?? '',
      vehicle: json['vehicle'] as String? ?? '',
      departTime: json['depart_time'] as String? ?? '',
      arriveTime: json['arrive_time'] as String? ?? '',
      stops: stops,
    );
  }

  bool get isOutbound => direction == '가는편';
  int get passengerCount => stops.fold(0, (sum, s) => sum + s.passengers.length);
  int get companionCount => stops.fold(
      0, (sum, s) => sum + s.passengers.where((p) => p.needCompanion).length);
}

/// 거점 한 곳 (가는편: 타는 곳 / 오는편: 내리는 곳)
class Stop {
  final String stopId; // "S2"
  final String name; // "부론면 행정복지센터 앞"
  final String time; // 타는(내리는) 시각
  final List<Passenger> passengers;

  const Stop({
    required this.stopId,
    required this.name,
    required this.time,
    required this.passengers,
  });

  factory Stop.fromJson(Map<String, dynamic> json, Map<String, String> names) {
    final id = json['stop'] as String? ?? '';
    return Stop(
      stopId: id,
      name: json['stop_name'] as String? ?? stopName(id),
      time: json['time'] as String? ?? '',
      passengers: [
        for (final r in (json['riders'] as List? ?? const []))
          Passenger.fromJson(Map<String, dynamic>.from(r as Map), names),
      ],
    );
  }
}

class Passenger {
  final String reservationId;
  final String userId;
  final String name; // 모르면 빈 칸
  final String appointmentTime; // 진료 시각
  final bool needCompanion;
  final String note; // 기사용 특이사항 한 줄
  final bool confirmed; // 귀가: "진료 끝"으로 약속된 탑승인지 (false면 예상)

  const Passenger({
    required this.reservationId,
    required this.userId,
    required this.name,
    required this.appointmentTime,
    required this.needCompanion,
    required this.note,
    this.confirmed = false,
  });

  factory Passenger.fromJson(Map<String, dynamic> json, Map<String, String> names) {
    final uid = json['user_id'] as String? ?? '';
    return Passenger(
      reservationId: json['reservation_id'] as String? ?? '',
      userId: uid,
      name: names[uid] ?? json['name'] as String? ?? '',
      appointmentTime: json['appointment'] as String? ?? '',
      needCompanion: json['need_companion'] as bool? ?? false,
      note: json['note'] as String? ?? '',
      confirmed: json['confirmed'] as bool? ?? false,
    );
  }

  /// 이름을 모르면 예약 번호 끝자리로 구분
  String get displayName {
    if (name.isNotEmpty) return name;
    final id = reservationId.isNotEmpty ? reservationId : userId;
    return '승객 ${id.length > 4 ? id.substring(id.length - 4) : id}';
  }
}

class Excluded {
  final String reservationId;
  final String reason;

  const Excluded({required this.reservationId, required this.reason});

  factory Excluded.fromJson(Map<String, dynamic> json) => Excluded(
        reservationId: json['reservation_id'] as String? ?? '',
        reason: json['reason'] as String? ?? '',
      );
}
