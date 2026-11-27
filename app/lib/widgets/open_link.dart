import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'common.dart';

/// 주소를 새 탭(휴대폰은 다른 앱)으로 열기. 탑승권 PDF·음성 파일용
Future<void> openLink(BuildContext context, String url) async {
  final ok = await launchUrl(Uri.parse(url), webOnlyWindowName: '_blank');
  if (!ok && context.mounted) showNote(context, '파일을 열 수 없어요: $url');
}
