import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'common.dart';

/// 주소를 새 탭(휴대폰은 다른 앱)으로 열기. 탑승권 PDF·음성 파일용
Future<void> openLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), webOnlyWindowName: '_blank');
  if (!ok && context.mounted) showNote(context, '파일을 열 수 없어요: $url');
}

/// 카카오맵 길안내 (목적지까지 자동차). 카카오 키는 필요 없음.
/// 휴대폰: 카카오맵 앱이 있으면 앱으로, 없으면 웹 지도로 / PC: 웹 지도로
Future<void> openKakaoRoute(
    BuildContext context, String name, double lat, double lng) async {
  if (!kIsWeb) {
    final app = Uri.parse('kakaomap://route?ep=$lat,$lng&by=CAR');
    try {
      if (await launchUrl(app, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // 카카오맵 앱이 없으면 아래 웹 지도로
    }
  }
  final web = Uri.parse(
      'https://map.kakao.com/link/to/${Uri.encodeComponent(name)},$lat,$lng');
  final ok = await launchUrl(web,
      mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
  if (!ok && context.mounted) showNote(context, '지도를 열 수 없어요');
}
