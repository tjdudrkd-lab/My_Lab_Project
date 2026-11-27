/// 안내문 한 건 (서버 notifications 문서). A의 make_guide 결과를 D가 저장한 것.
class Guide {
  final String reservationId;
  final String date;
  final String targetUserId; // 예약한 어르신 uid
  final String target; // senior(어르신) / guardian(보호자) / driver(기사)
  final String type; // 전날안내 / 변경안내
  final String message;
  final String writtenBy; // llm(AI 작성) / template(정해진 틀)
  final bool sent;
  final String createdAt; // ISO 시각

  const Guide({
    required this.reservationId,
    required this.date,
    required this.targetUserId,
    required this.target,
    required this.type,
    required this.message,
    required this.writtenBy,
    required this.sent,
    required this.createdAt,
  });

  factory Guide.fromJson(Map<String, dynamic> json) => Guide(
        reservationId: json['reservation_id'] as String? ?? '',
        date: json['date'] as String? ?? '',
        targetUserId: json['target_user_id'] as String? ?? '',
        target: json['target'] as String? ?? '',
        type: json['type'] as String? ?? '',
        message: json['message'] as String? ?? '',
        writtenBy: json['written_by'] as String? ?? '',
        sent: json['sent'] as bool? ?? false,
        createdAt: json['created_at'] as String? ?? '',
      );

  static const targets = ['senior', 'guardian', 'driver'];
  static const targetLabels = {'senior': '어르신', 'guardian': '보호자', 'driver': '기사'};

  String get targetLabel => targetLabels[target] ?? target;
  bool get byAi => writtenBy == 'llm';
}
