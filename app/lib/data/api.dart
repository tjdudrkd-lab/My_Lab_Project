import 'dart:convert';

import 'package:http/http.dart' as http;

/// 백엔드(D) 호출 도구. 앱의 모든 서버 호출은 이 파일을 거친다.
///
/// 사용 예)
///   final r = await Api.post('/reservations/text', {'text': '...', 'user_id': 'u001', 'pickup_stop': 'S1'});
///   final list = await Api.get('/reservations', query: {'date': '2026-11-20'});
class Api {
  /// 백엔드 주소. 실행·빌드할 때 --dart-define=API_BASE=주소 로 바꿈 (없으면 내 컴퓨터)
  /// - 크롬(웹)·윈도우 앱으로 실행: 그냥 실행 (http://127.0.0.1:8000)
  /// - 안드로이드 에뮬레이터: --dart-define=API_BASE=http://10.0.2.2:8000
  /// - 실제 휴대폰: 노트북의 내부 IP (예: --dart-define=API_BASE=http://192.168.0.12:8000),
  ///   서버는 --host 0.0.0.0 으로 켜기
  /// - 배포 후: --dart-define=API_BASE=https://배포주소
  static String baseUrl = const String.fromEnvironment(
    'API_BASE',
    defaultValue: 'http://127.0.0.1:8000',
  );

  /// 로그인하면 Session 이 채워 줌. 비어 있으면 로그인 없이 호출.
  static String? token;

  static Map<String, String> get _headers => {
        'Content-Type': 'application/json; charset=utf-8',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  static Uri _uri(String path, [Map<String, String?>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null) q[k] = v;
    });
    return Uri.parse('$baseUrl$path').replace(queryParameters: q.isEmpty ? null : q);
  }

  static Future<dynamic> get(String path, {Map<String, String?>? query}) async {
    return _handle(await http.get(_uri(path, query), headers: _headers));
  }

  static Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    return _handle(await http.post(_uri(path), headers: _headers, body: jsonEncode(body ?? {})));
  }

  static Future<dynamic> delete(String path) async {
    return _handle(await http.delete(_uri(path), headers: _headers));
  }

  /// 파일 + 폼 값 보내기 (사진 예약·영수증 사진). FastAPI UploadFile = 'file'
  static Future<dynamic> upload(
    String path, {
    required List<int> bytes,
    String filename = 'photo.jpg',
    Map<String, String?> fields = const {},
  }) async {
    final req = http.MultipartRequest('POST', _uri(path));
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    fields.forEach((k, v) {
      if (v != null) req.fields[k] = v;
    });
    req.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    return _handle(await http.Response.fromStream(await req.send()));
  }

  static dynamic _handle(http.Response res) {
    final text = utf8.decode(res.bodyBytes); // 한글 깨짐 방지
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    // FastAPI 오류는 {"detail": "..."} 모양
    final detail = data is Map && data['detail'] != null ? data['detail'].toString() : '서버 오류 (${res.statusCode})';
    throw ApiException(detail, res.statusCode);
  }
}

class ApiException implements Exception {
  final String message;
  final int statusCode;
  ApiException(this.message, this.statusCode);

  @override
  String toString() => message;
}
