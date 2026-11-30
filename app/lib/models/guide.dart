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
  final bool edited; // 운영자가 고친 글인지
  final String originalMessage; // 고치기 전 처음 글 (안 고쳤으면 빈 칸)
  final String sendStatus; // AI 매니저 안내문: 승인 대기 / 보냄 / … (없으면 빈 칸)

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
    this.edited = false,
    this.originalMessage = '',
    this.sendStatus = '',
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
        edited: json['edited'] as bool? ?? false,
        originalMessage: json['original_message'] as String? ?? '',
        sendStatus: json['send_status'] as String? ?? '',
      );

  /// 글만 바꾼 사본 (체험 모드에서 고친 글 보여주기)
  Guide withMessage(String text) => Guide(
        reservationId: reservationId,
        date: date,
        targetUserId: targetUserId,
        target: target,
        type: type,
        message: text,
        writtenBy: writtenBy,
        sent: sent,
        createdAt: createdAt,
        edited: true,
        originalMessage: originalMessage.isEmpty ? message : originalMessage,
        sendStatus: sendStatus,
      );

  /// 이미 보낸 안내문은 고칠 수 없음 (서버도 막음)
  bool get canEdit => !sent && sendStatus != '보냄';

  static const targets = ['senior', 'guardian', 'driver'];
  static const targetLabels = {'senior': '어르신', 'guardian': '보호자', 'driver': '기사'};

  String get targetLabel => targetLabels[target] ?? target;
  bool get byAi => writtenBy == 'llm';
}
