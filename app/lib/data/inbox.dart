import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_notification.dart';
import 'reservation_repository.dart';
import 'session.dart';

/// 알림함: 역할별로 받은 알림을 모으고, 어디까지 봤는지 기기에 기억 (새 알림 빨간 점).
/// elder: 나에게 온 안내문 / guardian: 가족 안내·탑승 알림 / driver: 내 차 승객 안내 / operator: 할 일
class Inbox {
  Inbox._();

  static final _repo = ReservationRepository();

  static Future<List<AppNotification>> _one(String role) {
    switch (role) {
      case 'elder':
        return _repo.getElderInbox();
      case 'guardian':
        return _repo.getNotifications();
      case 'driver':
        return _repo.getDriverInbox();
      case 'operator':
        return _operator();
      default:
        return Future.value(const []);
    }
  }

  /// 운영자: 할 일(처리하면 빠짐) + 알림 기록(접수·수정·취소·탑승, 처리해도 남음. 최근 2주)
  /// 기록을 못 불러와도 할 일은 보여 줌
  static Future<List<AppNotification>> _operator() async {
    final todos = await _repo.getOperatorTodos();
    List<AppNotification> feed = const [];
    try {
      feed = await _repo.getOperatorFeed();
    } catch (_) {}
    return [...todos, ...feed];
  }

  /// 여러 역할이면 합쳐서. 할 일(운영자)이 맨 위, 나머지는 최신순.
  /// 한 역할을 못 불러와도(연결된 어르신 없음 등) 나머지는 보여 줌. 전부 실패하면 첫 오류를 그대로
  static Future<List<AppNotification>> load(List<String> roles) async {
    final out = <AppNotification>[];
    Object? firstError;
    var ok = 0;
    for (final r in roles) {
      try {
        out.addAll(await _one(r));
        ok++;
      } catch (e) {
        firstError ??= e;
      }
    }
    if (ok == 0 && firstError != null) throw firstError;
    out.sort((a, b) {
      final todo = (b.link.isNotEmpty ? 1 : 0) - (a.link.isNotEmpty ? 1 : 0);
      return todo != 0 ? todo : b.time.compareTo(a.time);
    });
    return out;
  }

  static String _key(List<String> roles) =>
      'hangeoleum_seen_${Session.uid ?? 'demo'}_${roles.join('_')}';

  /// 마지막으로 알림 화면을 본 시각 "2026-11-20 07:42" (없으면 빈 칸)
  static Future<String> lastSeen(List<String> roles) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_key(roles)) ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> markSeen(List<String> roles, String time) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(roles), time);
    } catch (_) {}
  }

  /// 새 알림인지: 할 일은 처리할 때까지 늘 새 알림, 나머지는 마지막으로 본 뒤에 온 것
  static bool isNew(AppNotification n, String seen) =>
      n.link.isNotEmpty || n.time.compareTo(seen) > 0;

  /// 지금 시각 (알림 시각과 같은 모양)
  static String now() {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }
}
