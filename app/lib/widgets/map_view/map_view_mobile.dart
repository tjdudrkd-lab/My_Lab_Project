import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 휴대폰: 앱 안 웹뷰로 지도 페이지를 띄움 (윈도우 PC 앱은 웹뷰가 없어 안내 글)
Widget buildMapView(String url) => _MobileMap(url: url);

class _MobileMap extends StatefulWidget {
  final String url;

  const _MobileMap({required this.url});

  @override
  State<_MobileMap> createState() => _MobileMapState();
}

class _MobileMapState extends State<_MobileMap> {
  WebViewController? _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onWebResourceError: (e) {
          // 지도 페이지 자체를 못 열었을 때만 (지도 그림 한 조각 실패는 무시)
          if ((e.isForMainFrame ?? false) && mounted) setState(() => _failed = true);
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) {
      return const Center(
        child: Text('이 기기(PC 앱)에서는 지도를 못 보여 줘요.\nChrome이나 휴대폰에서 열어 주세요.',
            textAlign: TextAlign.center),
      );
    }
    if (_failed) {
      return const Center(
        child: Text('지도 페이지를 열지 못했어요.\n서버가 켜져 있는지 확인해 주세요.',
            textAlign: TextAlign.center),
      );
    }
    return WebViewWidget(controller: c);
  }
}
