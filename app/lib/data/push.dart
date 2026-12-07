import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'session.dart';
import 'push_impl/push_stub.dart' if (dart.library.js_interop) 'push_impl/push_web.dart' as impl;

/// 휴대폰 알림 상태
enum PushState {
  /// 이 브라우저는 안 됨 (오래된 브라우저 등)
  unsupported,

  /// 아이폰: Safari '공유 → 홈 화면에 추가'로 연 한걸음에서만 됨
  iosHome,

  /// 아직 안 켬
  off,

  /// 켜짐 (이 기기가 서버에 등록됨)
  on,

  /// 휴대폰/브라우저 설정에서 알림을 막아 둠
  blocked,
}

/// 휴대폰 알림(웹 푸시). 앱 설치 없이 브라우저/홈 화면 앱으로 받아요.
/// 켜기: 서버 GET /push-config → 브라우저 허락 → Firebase 기기 토큰 → POST /push-tokens (D)
/// 보내기는 서버(D notify.push)가 함: 탑승 알림, 보호자에게 보내는 알림 등.
class Push {
  static final state = ValueNotifier<PushState>(PushState.off);

  static const _tokenKey = 'hangeoleum_push_token';

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  /// 화면을 열 때 지금 상태 다시 보기
  static Future<PushState> refresh() async {
    final st = impl.status();
    final saved = (await _prefs())?.getString(_tokenKey);
    final next = switch (st) {
      'ios-home' => PushState.iosHome,
      'unsupported' => PushState.unsupported,
      'denied' => PushState.blocked,
      'granted' when saved != null && saved.isNotEmpty => PushState.on,
      _ => PushState.off,
    };
    state.value = next;
    return next;
  }

  /// 알림 켜기. 성공하면 null, 안 되면 어르신·보호자가 읽을 한국어 안내
  static Future<String?> enable() async {
    if (!Session.loggedIn) return '로그인한 뒤에 켤 수 있어요';
    Map cfg;
    try {
      cfg = await Api.get('/push-config') as Map;
    } catch (_) {
      return '서버에 연결할 수 없어요. 잠시 뒤 다시 눌러 주세요';
    }
    if (cfg['enabled'] != true) {
      return '서버에 알림 설정이 아직 없어요. 운영센터에 알려 주세요';
    }
    final res = await impl.enable(jsonEncode(cfg));
    if (!res.startsWith('ok:')) {
      await refresh();
      return _reason(res.substring(res.indexOf(':') + 1));
    }
    final token = res.substring(3);
    try {
      await Api.post('/push-tokens', {'token': token, 'platform': 'web'});
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return '서버에 연결할 수 없어요. 잠시 뒤 다시 눌러 주세요';
    }
    await (await _prefs())?.setString(_tokenKey, token);
    state.value = PushState.on;
    return null;
  }

  /// 로그아웃할 때: 이 기기로 더 이상 안 오게 (다른 사람이 같은 휴대폰으로 로그인할 수 있어서)
  static Future<void> disableOnLogout() => disable();

  /// 알림 끄기 (설정 창 [끄기] · 로그아웃). 서버 등록 지우기 + 이 브라우저 구독 해제
  static Future<void> disable() async {
    final prefs = await _prefs();
    final token = prefs?.getString(_tokenKey);
    if (token == null || token.isEmpty) return;
    try {
      await Api.delete('/push-tokens', {'token': token, 'platform': 'web'});
    } catch (_) {
      // 서버가 잠들어 있어도 로그아웃은 계속
    }
    try {
      await impl.disable();
    } catch (_) {}
    await prefs?.remove(_tokenKey);
    state.value = PushState.off;
  }

  static String _reason(String code) => switch (code) {
        'denied' => '알림이 막혀 있어요. 휴대폰 설정에서 이 사이트 알림을 허용해 주세요',
        'ios-home' => '아이폰은 Safari 아래 공유 버튼 → "홈 화면에 추가" 한 뒤, 홈 화면의 한걸음에서 켜 주세요',
        'unsupported' => '이 브라우저는 알림을 지원하지 않아요. 크롬이나 삼성 인터넷으로 열어 주세요',
        'no-config' => '서버에 알림 설정이 아직 없어요. 운영센터에 알려 주세요',
        _ => '알림을 켜지 못했어요. 잠시 뒤 다시 눌러 주세요',
      };

  /// 상태별 한 줄 안내 (설정 창·보호자 화면에서 사용)
  static String describe(PushState s) => switch (s) {
        PushState.on => '이 휴대폰으로 탑승·귀가 알림이 와요',
        PushState.off => '켜 두면 앱을 닫아도 휴대폰으로 알림이 와요',
        PushState.blocked => '알림이 막혀 있어요. 한 번 막으면 앱에서 다시 물어볼 수 없어서, 휴대폰에서 직접 "허용"으로 바꿔야 해요',
        PushState.iosHome => _reason('ios-home'),
        PushState.unsupported => _reason('unsupported'),
      };
}
