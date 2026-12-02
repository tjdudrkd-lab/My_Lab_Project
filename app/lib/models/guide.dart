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
  final String sendStatus; // 보냄 / 못 보냄 / (AI 매니저) 승인 대기·실패 … 안 보냈으면 빈 칸
  final String sentAt; // 보낸 시각 ISO (안 보냈으면 빈 칸)
  final String sendDetail; // 보낸 결과 한 줄 ("연결된 보호자가 없어요 …")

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
    this.sentAt = '',
    this.sendDetail = '',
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
        sentAt: json['sent_at'] as String? ?? '',
        sendDetail: json['send_detail'] as String? ?? '',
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
        sentAt: sentAt,
        sendDetail: sendDetail,
      );

  /// 이미 보낸 안내문은 고칠 수 없음 (서버도 막음)
  bool get canEdit => !sent && sendStatus != '보냄';

  bool get isSent => sent || sendStatus == '보냄';

  /// 운영자가 [보내기]로 보내는 안내문 (변경안내·탑승알림은 바로 보여서 따로 안 보냄)
  bool get needsSend => type.isEmpty || type == '전날안내';

  /// 아직 안 보낸 상태 (보낼 수 있음). 서버 operator_tools.SENDABLE 과 같은 기준
  bool get waiting => needsSend && !isSent && const ['', '실패', '승인됨-발송 기능 없음'].contains(sendStatus);

  static const targets = ['senior', 'guardian', 'driver'];
  static const targetLabels = {'senior': '어르신', 'guardian': '보호자', 'driver': '기사'};

  String get targetLabel => targetLabels[target] ?? target;
  bool get byAi => writtenBy == 'llm';
}
