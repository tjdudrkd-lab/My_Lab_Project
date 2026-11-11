import 'reservation.dart';

/// 보호자가 보는 가족 한 사람의 병원 일정 + 탑승/귀가 정보.
/// 임시 모양: firestore_structure.md 확정되면 필드 이름 맞출 것.
class GuardianTrip {
  final String elderName; // "김순자"
  final String relation; // "어머니"
  final Reservation reservation;
  final String pickupPoint; // "하장면 마을회관"
  final String pickupTime; // "07:40"
  final String returnTime; // "13:30" (병원에서 귀가 차 출발)

  const GuardianTrip({
    required this.elderName,
    required this.relation,
    required this.reservation,
    required this.pickupPoint,
    required this.pickupTime,
    required this.returnTime,
  });

  factory GuardianTrip.fromJson(Map<String, dynamic> json) {
    return GuardianTrip(
      elderName: json['elder_name'] as String? ?? '',
      relation: json['relation'] as String? ?? '',
      reservation: Reservation.fromJson(
          Map<String, dynamic>.from(json['reservation'] as Map)),
      pickupPoint: json['pickup_point'] as String? ?? '',
      pickupTime: json['pickup_time'] as String? ?? '',
      returnTime: json['return_time'] as String? ?? '',
    );
  }
}
