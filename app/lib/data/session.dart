import 'api.dart';

/// 로그인한 사람 정보 (앱이 켜져 있는 동안만 기억. 앱을 끄면 다시 로그인)
class Session {
  static Map<String, dynamic>? user;

  static bool get loggedIn => user != null;
  static String? get uid => user?['uid'] as String?;
  static String get name => (user?['name'] as String?) ?? '';

  /// 어르신의 탑승 거점 (예약 등록 때 pickup_stop 으로 사용)
  static String? get pickupStop => user?['pickup_stop'] as String?;

  /// 역할별 상태: {"elder": "approved", "guardian": "pending"}
  static Map<String, String> get roles {
    final raw = (user?['roles'] as Map?) ?? {};
    return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
  }

  /// 승인된 역할만, 화면에 보여 줄 순서대로
  static List<String> get approvedRoles =>
      const ['elder', 'guardian', 'driver', 'operator'].where((r) => roles[r] == 'approved').toList();

  static Future<void> login(String phone, String password) async {
    final res = await Api.post('/auth/login', {'phone': phone, 'password': password}) as Map;
    Api.token = res['token'] as String;
    user = Map<String, dynamic>.from(res['user'] as Map);
  }

  /// 운영자 승인 여부 등 최신 상태 다시 받기
  static Future<void> refresh() async {
    user = Map<String, dynamic>.from(await Api.get('/auth/me') as Map);
  }

  static Future<void> logout() async {
    try {
      await Api.post('/auth/logout');
    } catch (_) {}
    Api.token = null;
    user = null;
  }
}

const roleKo = {'elder': '어르신', 'guardian': '보호자', 'driver': '기사', 'operator': '운영자'};
const statusKo = {'pending': '심사 중', 'approved': '이용 가능', 'rejected': '반려'};
const relations = ['자녀', '배우자', '손자녀', '형제자매', '요양보호사', '기타 가족'];
const vehicles = ['V1', 'V2', 'V3'];

/// 만 나이 (생년월일 8자리 숫자 "19520314"). 형식이 틀리거나 없는 날짜면 null
int? ageFrom(String birthDate) {
  final s = birthDate.replaceAll(RegExp(r'\D'), '');
  if (s.length != 8) return null;
  final y = int.parse(s.substring(0, 4)), m = int.parse(s.substring(4, 6)), d = int.parse(s.substring(6, 8));
  final b = DateTime(y, m, d);
  if (b.year != y || b.month != m || b.day != d) return null; // 2월 30일 같은 날짜 거르기
  final now = DateTime.now();
  var age = now.year - b.year;
  if (now.month < b.month || (now.month == b.month && now.day < b.day)) age--;
  return age < 0 ? null : age;
}
