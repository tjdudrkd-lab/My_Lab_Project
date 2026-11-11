/// 알림 한 건. 나중에 Firestore notifications 컬렉션에서 읽어옴.
/// 임시 모양: firestore_structure.md 확정되면 필드 이름 맞출 것.
class AppNotification {
  final String type; // schedule / boarding / return / check
  final String title;
  final String body;
  final String time; // "2026-11-20 07:42"
  final bool read;

  const AppNotification({
    required this.type,
    required this.title,
    required this.body,
    required this.time,
    required this.read,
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
