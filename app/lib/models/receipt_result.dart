/// "진료 끝났어요"(영수증) 보낸 결과. 서버 /receipts/text 응답에서 필요한 것만.
class ReceiptResult {
  final bool ok; // 진료 확인됨
  final String returnDepart; // 귀가 차 병원 출발 "14:50" (없으면 빈 칸)
  final String returnStatus; // 확정 / 변경 / 대체 수단 필요
  final String nextDate; // 자동 등록된 다음 예약 "2026-12-03"
  final String nextTime; // "10:30"
  final List<String> issues; // 판독 문제

  const ReceiptResult({
    required this.ok,
    this.returnDepart = '',
    this.returnStatus = '',
    this.nextDate = '',
    this.nextTime = '',
    this.issues = const [],
  });

  factory ReceiptResult.fromServer(Map<String, dynamic> json) {
    final ret = json['return'] is Map
        ? Map<String, dynamic>.from(json['return'] as Map)
        : <String, dynamic>{};
    final next = json['next_reservation'] is Map
        ? Map<String, dynamic>.from(json['next_reservation'] as Map)
        : <String, dynamic>{};
    return ReceiptResult(
      ok: json['visit_confirmed'] == true,
      returnDepart: ret['after_round'] as String? ?? '',
      returnStatus: ret['status'] as String? ?? '',
      nextDate: next['date'] as String? ?? '',
      nextTime: next['time'] as String? ?? '',
      issues: [
        for (final i in (json['issues'] as List? ?? const [])) i.toString(),
      ],
    );
  }
}
