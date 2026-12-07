/// 예약 한 건. 서버(D) reservations 문서 모양 그대로 (backend/firestore_structure.md).
/// 가짜 데이터도 같은 키를 씀.
class Reservation {
  final String id; // reservation_id "r3fa9c2d1" (가짜 데이터는 비어 있을 수 있음)
  final String userId; // 예약한 어르신 uid
  final String pickupStop; // 탑승 거점 id "S2"
  final String patientName; // 앱에서만 쓰는 이름 칸 (서버 예약엔 없음. 이름은 users에서)
  final String hospital; // "원주세브란스기독병원"
  final String department; // 진료과. 서버는 저장 안 함 (민감정보) → 보통 비어 있음
  final String date; // "2026-11-20"
  final String time; // "10:30"
  final String docType; // "예약증", "예약 문자"
  final List<String> prep; // ["전날 밤 9시 이후 금식"]
  final bool needCompanion;
  final bool sedation; // 수면·마취 여부 (기사 안내 "거동 주의")
  final double stayHours; // 2.5
  final double confidence; // 0.92 (AI 판독 신뢰도)
  final String status; // 확정 / 확인 필요 / 취소 (가짜 데이터는 비어 있을 수 있음)
  final List<String> checkReasons; // '확인 필요'인 이유
  final String photoUrl; // 어르신이 올린 예약증 사진 (운영자만, 서버 서명 주소 "/photos/r…?exp=…"). 없으면 ''
  final bool afterApproval; // 운영 계획을 승인한 뒤에 들어온 예약 (운영자 접수 목록에 표시)
  final String createdAt; // 접수 시각 (서버 UTC ISO "2026-12-07T02:10:00+00:00"). 없으면 ''
  final String submittedBy; // 올린 사람: "family"(어르신·보호자) / "" (운영자 등)

  const Reservation({
    this.id = '',
    this.userId = '',
    this.pickupStop = '',
    this.patientName = '',
    required this.hospital,
    this.department = '',
    required this.date,
    required this.time,
    required this.docType,
    required this.prep,
    required this.needCompanion,
    this.sedation = false,
    required this.stayHours,
    required this.confidence,
    this.status = '',
    this.checkReasons = const [],
    this.photoUrl = '',
    this.afterApproval = false,
    this.createdAt = '',
    this.submittedBy = '',
  });

  factory Reservation.fromJson(Map<String, dynamic> json) {
    return Reservation(
      id: json['reservation_id'] as String? ?? '',
      userId: json['user_id'] as String? ?? '',
      pickupStop: json['pickup_stop'] as String? ?? '',
      patientName: json['patient_name'] as String? ?? '',
      hospital: json['hospital'] as String? ?? '',
      department: json['department'] as String? ?? '',
      date: json['date'] as String? ?? '',
      time: json['time'] as String? ?? '',
      docType: json['doc_type'] as String? ?? '',
      prep: List<String>.from(json['prep'] as List? ?? const []),
      needCompanion: json['need_companion'] as bool? ?? false,
      sedation: json['sedation'] as bool? ?? false,
      stayHours: (json['stay_hours'] as num?)?.toDouble() ?? 0,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      status: json['status'] as String? ?? '',
      checkReasons: List<String>.from(json['check_reasons'] as List? ?? const []),
      photoUrl: json['photo_url'] as String? ?? '',
      afterApproval: json['after_approval'] as bool? ?? false,
      createdAt: json['created_at'] as String? ?? '',
      submittedBy: json['submitted_by'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'reservation_id': id,
        'user_id': userId,
        'pickup_stop': pickupStop,
        'patient_name': patientName,
        'hospital': hospital,
        'department': department,
        'date': date,
        'time': time,
        'doc_type': docType,
        'prep': prep,
        'need_companion': needCompanion,
        'sedation': sedation,
        'stay_hours': stayHours,
        'confidence': confidence,
        'status': status,
        'check_reasons': checkReasons,
      };

  /// 서버가 정한 status가 있으면 그걸 따르고, 없으면(가짜 데이터) 신뢰도로 판단
  bool get needsCheck =>
      status.isNotEmpty ? status == '확인 필요' : confidence < 0.7;

  bool get isCancelled => status == '취소';
}
