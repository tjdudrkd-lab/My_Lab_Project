/// 알림 한 건 (알림 종 → 알림 화면). 서버 notifications 문서나 운영자 할 일에서 만듦.
class AppNotification {
  final String type; // schedule / boarding / return / check / drive / todo
  final String title;
  final String body;
  final String time; // "2026-11-20 07:42"
  final bool read;

  /// 누르면 갈 곳 (운영자 할 일). "guides:2026-12-10" / "checks" / "flags" / "review". 없으면 빈 칸
  /// 할 일은 처리할 때까지 계속 '새 알림'으로 보임
  final String link;

  const AppNotification({
    required this.type,
    required this.title,
    required this.body,
    required this.time,
    required this.read,
    this.link = '',
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    return AppNotification(
      type: json['type'] as String? ?? '',
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      time: json['time'] as String? ?? '',
      read: json['read'] as bool? ?? false,
    );
  }

  String get datePart => time.split(' ').first;
  String get timePart => time.contains(' ') ? time.split(' ').last : '';
}
