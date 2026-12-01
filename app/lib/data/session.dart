import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// 앱을 켤 때 저장된 로그인 되살리기 결과
enum RestoreResult {
  /// 저장된 로그인이 살아 있음 → 바로 내 화면
  restored,

  /// 저장된 로그인이 없거나 만료됨 → 로그인 화면
  none,

  /// 서버에 연결을 못 함 (잠든 서버·인터넷 끊김). 저장된 로그인은 지우지 않음
  offline,
}

/// 로그인한 사람 정보.
/// 로그인 열쇠(토큰)는 기기에 저장해서 앱을 껐다 켜도 로그인 유지 (서버 쪽 유효기간 30일).
/// 로그아웃하거나 서버가 만료라고 하면 지움.
class Session {
  static Map<String, dynamic>? user;

  static const _tokenKey = 'hangeoleum_token';
  static const _serverKey = 'hangeoleum_server'; // 다른 서버 토큰을 잘못 쓰지 않게 주소도 같이 저장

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
    await _save(Api.token);
  }

  /// 앱을 켤 때: 저장된 로그인 열쇠로 서버에 "아직 유효한가" 물어보고 되살림 (GET /auth/me)
  static Future<RestoreResult> restore() async {
    final prefs = await _prefs();
    final saved = prefs?.getString(_tokenKey);
    if (saved == null || saved.isEmpty) return RestoreResult.none;
    if (prefs?.getString(_serverKey) != Api.baseUrl) {
      await _save(null); // 다른 서버에서 받은 열쇠 → 버림
      return RestoreResult.none;
    }
    Api.token = saved;
    try {
      // 잠든 무료 서버는 깨는 데 1분쯤 걸려서 넉넉히 기다림
      user = Map<String, dynamic>.from(
          await Api.get('/auth/me').timeout(const Duration(seconds: 90)) as Map);
      return RestoreResult.restored;
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        await clear(); // 만료·로그아웃된 열쇠
        return RestoreResult.none;
      }
      Api.token = null;
      return RestoreResult.offline;
    } catch (_) {
      Api.token = null; // 연결 실패: 저장된 열쇠는 남겨 두고 다음에 다시
      return RestoreResult.offline;
    }
  }

  /// 기기에 저장된 로그인까지 지움 (서버 호출 없이)
  static Future<void> clear() async {
    Api.token = null;
    user = null;
    await _save(null);
  }

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null; // 저장소를 못 쓰는 환경이면 로그인 유지 없이 동작
    }
  }

  static Future<void> _save(String? token) async {
    final prefs = await _prefs();
    if (prefs == null) return;
    if (token == null) {
      await prefs.remove(_tokenKey);
      await prefs.remove(_serverKey);
    } else {
      await prefs.setString(_tokenKey, token);
      await prefs.setString(_serverKey, Api.baseUrl);
    }
  }

  /// 운영자 승인 여부 등 최신 상태 다시 받기
  static Future<void> refresh() async {
    user = Map<String, dynamic>.from(await Api.get('/auth/me') as Map);
  }

  static Future<void> logout() async {
    try {
      await Api.post('/auth/logout');
    } catch (_) {}
    await clear();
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
