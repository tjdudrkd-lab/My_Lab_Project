/// shared/schema.json 모양 그대로의 예약 데이터.
/// 스키마가 바뀌면 이 파일의 필드와 fromJson/toJson 키 이름을 같이 고치면 됨.
///
/// patient_name, department는 수정 화면 때문에 앱에서 먼저 넣은 칸이에요.
/// 아직 스키마에 없으니 팀에 추가를 제안해야 함 (없어도 앱은 빈 칸으로 동작).
class Reservation {
  final String patientName; // "김순자" (스키마 추가 제안)
  final String hospital; // "원주세브란스기독병원" (현재 운행 병원은 이곳 하나)
  final String department; // "소화기내과 수면내시경" (스키마 추가 제안)
  final String date; // "2026-11-20"
  final String time; // "10:30"
  final String docType; // "예약증"
  final List<String> prep; // ["전날 밤 9시부터 금식"]
  final bool needCompanion;
  final double stayHours; // 2.5
  final double confidence; // 0.92 (사람이 고치면 1.0)

  const Reservation({
    this.patientName = '',
    required this.hospital,
    this.department = '',
    required this.date,
    required this.time,
    required this.docType,
    required this.prep,
    required this.needCompanion,
    required this.stayHours,
    required this.confidence,
  });

  factory Reservation.fromJson(Map<String, dynamic> json) {
    return Reservation(
      patientName: json['patient_name'] as String? ?? '',
      hospital: json['hospital'] as String? ?? '',
      department: json['department'] as String? ?? '',
      date: json['date'] as String? ?? '',
      time: json['time'] as String? ?? '',
      docType: json['doc_type'] as String? ?? '',
      prep: List<String>.from(json['prep'] as List? ?? const []),
      needCompanion: json['need_companion'] as bool? ?? false,
      stayHours: (json['stay_hours'] as num?)?.toDouble() ?? 0,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'patient_name': patientName,
        'hospital': hospital,
        'department': department,
        'date': date,
        'time': time,
        'doc_type': docType,
        'prep': prep,
        'need_companion': needCompanion,
        'stay_hours': stayHours,
        'confidence': confidence,
      };

  /// 임시 규칙: 신뢰도가 낮으면 "확인 필요".
  /// 스키마에 status 필드가 확정되면 그 값을 쓰도록 바꿀 것.
  bool get needsCheck => confidence < 0.7;
}
