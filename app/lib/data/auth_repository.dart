import 'api.dart';

/// 회원가입·로그인 관련 백엔드 호출 (backend/auth_routes.py 의 /auth/... 주소)
class AuthRepository {
  /// 셔틀 타실 곳 목록: [{id: S1, name: 문막읍 행정복지센터 앞, route: R1}, ...]
  Future<List<Map<String, dynamic>>> stops() async {
    final list = await Api.get('/auth/stops') as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// 가입 → {user, request, notices}
  Future<Map<String, dynamic>> signup(Map<String, dynamic> body) async {
    return Map<String, dynamic>.from(await Api.post('/auth/signup', body) as Map);
  }

  /// 로그인한 사람이 역할 추가 신청
  Future<Map<String, dynamic>> addRole(Map<String, dynamic> body) async {
    return Map<String, dynamic>.from(await Api.post('/auth/roles', body) as Map);
  }

  // ---------- 보호자 연결 ----------
  /// 어르신: {code: "482915", expires_at, minutes: 10}
  Future<Map<String, dynamic>> createLinkCode() async {
    return Map<String, dynamic>.from(await Api.post('/auth/link-code') as Map);
  }

  /// 보호자: 번호 입력 → 연결 요청
  Future<Map<String, dynamic>> requestLink(String code) async {
    return Map<String, dynamic>.from(await Api.post('/auth/links', {'code': code}) as Map);
  }

  /// {requests, guardians, elders, waiting}
  Future<Map<String, List<Map<String, dynamic>>>> links() async {
    final res = await Api.get('/auth/links') as Map;
    return res.map((k, v) => MapEntry(
        k.toString(), (v as List).map((e) => Map<String, dynamic>.from(e as Map)).toList()));
  }

  Future<void> respondLink(String linkId, bool accept) async {
    await Api.post('/auth/links/$linkId/respond', {'accept': accept});
  }

  // ---------- 운영자 ----------
  Future<List<Map<String, dynamic>>> requests({String status = 'pending'}) async {
    final list = await Api.get('/auth/requests', query: {'status': status}) as List;
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> review(String requestId, {required bool approve, bool docsChecked = false, String reason = ''}) async {
    await Api.post('/auth/requests/$requestId/review',
        {'approve': approve, 'docs_checked': docsChecked, 'reason': reason});
  }

  /// 기사·운영자 초대 코드 → {code, role, org, expires_at}
  Future<Map<String, dynamic>> createInvite(String role) async {
    return Map<String, dynamic>.from(await Api.post('/auth/invites', {'role': role}) as Map);
  }
}
