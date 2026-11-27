/// 운행 계획 (B의 make_plan() 결과를 Firestore plans에 저장한 것).
/// 임시 모양: B의 실제 출력 형식과 firestore_structure.md에 맞춰 필드 이름 정리할 것.
class Plan {
  final String date; // "2026-11-20"
  final String status; // pending(승인 전) / approved(승인됨)
  final List<Vehicle> vehicles;

  const Plan({required this.date, required this.status, required this.vehicles});

  factory Plan.fromJson(Map<String, dynamic> json) {
    return Plan(
      date: json['date'] as String? ?? '',
      status: json['status'] as String? ?? 'pending',
      vehicles: (json['vehicles'] as List? ?? const [])
          .map((v) => Vehicle.fromJson(Map<String, dynamic>.from(v as Map)))
          .toList(),
    );
  }

  bool get isApproved => status == 'approved';
}

/// 차량 한 대의 하루 운행
class Vehicle {
  final String id; // "V1", "예비1" (화면에는 vehicleLabel)
  final String hospital;
  final String departTime; // 첫 거점 출발
  final String arriveTime; // 병원 도착 예정
  final List<Stop> stops; // 가는 편 승차 순서
  final List<ReturnTrip> returnTrips; // 오는 편 회차

  const Vehicle({
    required this.id,
    required this.hospital,
    required this.departTime,
    required this.arriveTime,
    required this.stops,
    required this.returnTrips,
  });

  factory Vehicle.fromJson(Map<String, dynamic> json) {
    return Vehicle(
      id: json['id'] as String? ?? '',
      hospital: json['hospital'] as String? ?? '',
      departTime: json['depart_time'] as String? ?? '',
      arriveTime: json['arrive_time'] as String? ?? '',
      stops: (json['stops'] as List? ?? const [])
          .map((s) => Stop.fromJson(Map<String, dynamic>.from(s as Map)))
          .toList(),
      returnTrips: (json['return_trips'] as List? ?? const [])
          .map((r) => ReturnTrip.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList(),
    );
  }

  int get passengerCount =>
      stops.fold<int>(0, (sum, s) => sum + s.passengers.length);

  int get companionCount => stops.fold<int>(
      0, (sum, s) => sum + s.passengers.where((p) => p.needCompanion).length);
}

/// 가는 편 승차 거점 한 곳
class Stop {
  final int order; // 승차 순서
  final String pickupPoint;
  final String pickupTime;
  final List<Passenger> passengers;

  const Stop({
    required this.order,
    required this.pickupPoint,
    required this.pickupTime,
    required this.passengers,
  });

  factory Stop.fromJson(Map<String, dynamic> json) {
    return Stop(
      order: json['order'] as int? ?? 0,
      pickupPoint: json['pickup_point'] as String? ?? '',
      pickupTime: json['pickup_time'] as String? ?? '',
      passengers: (json['passengers'] as List? ?? const [])
          .map((p) => Passenger.fromJson(Map<String, dynamic>.from(p as Map)))
          .toList(),
    );
  }
}

class Passenger {
  final String name;
  final String appointmentTime; // 진료 시각
  final bool needCompanion;
  final String note; // 기사용 특이사항 한 줄 (A의 make_guide 결과가 들어갈 자리)

  const Passenger({
    required this.name,
    required this.appointmentTime,
    required this.needCompanion,
    required this.note,
  });

  factory Passenger.fromJson(Map<String, dynamic> json) {
    return Passenger(
      name: json['name'] as String? ?? '',
      appointmentTime: json['appointment_time'] as String? ?? '',
      needCompanion: json['need_companion'] as bool? ?? false,
      note: json['note'] as String? ?? '',
    );
  }
}

/// 오는 편 회차
class ReturnTrip {
  final int round; // 1회차, 2회차
  final String departTime; // 병원 출발
  final List<String> passengers; // 승객 이름

  const ReturnTrip({
    required this.round,
    required this.departTime,
    required this.passengers,
  });

  factory ReturnTrip.fromJson(Map<String, dynamic> json) {
    return ReturnTrip(
      round: json['round'] as int? ?? 0,
      departTime: json['depart_time'] as String? ?? '',
      passengers: List<String>.from(json['passengers'] as List? ?? const []),
    );
  }
}
