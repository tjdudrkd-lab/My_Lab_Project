import 'package:flutter/material.dart';

/// 화면 비율 맞춤: 기준 폭(390, 보통 아이폰)에서 만든 모양을 휴대폰 폭에 맞춰 통째로 늘리거나 줄여요.
/// 어느 휴대폰에서든 같은 모양·같은 줄바꿈으로 보이고, 크기만 달라져요.
///
/// - 한도: 0.9배 ~ 1.2배. 작은 폰(320)에서 글씨가 너무 작아지지 않게, 큰 폰에서 너무 커지지 않게
/// - 접는 폰을 폈을 때·태블릿처럼 아주 넓으면 1.2배로 키운 화면을 가운데에 두고 양옆은 배경색 (PhoneFrame)
/// - 세로가 긴 폰은 아래가 조금 더 보이고 나머지는 스크롤
/// - 설정의 글자 크기 조절은 이 위에 그대로 곱해져요
/// - 키보드·노치(안전 영역)·이미지 선명도도 같은 비율로 맞춰서 넘김
class RatioScale extends StatelessWidget {
  final Widget child;

  /// 디자인 기준 폭 (논리 픽셀)
  static const baseWidth = 390.0;
  static const minScale = 0.9;
  static const maxScale = 1.2;

  const RatioScale({super.key, required this.child});

  static double scaleFor(double width) => (width / baseWidth).clamp(minScale, maxScale);

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    if (size.isEmpty) return child;
    final s = scaleFor(size.width);
    if ((s - 1).abs() < 0.01) return child; // 기준 폭과 거의 같으면 그대로 (390 언저리 폰)

    final inner = Size(size.width / s, size.height / s);
    EdgeInsets div(EdgeInsets e) => EdgeInsets.fromLTRB(e.left / s, e.top / s, e.right / s, e.bottom / s);
    return FittedBox(
      fit: BoxFit.contain,
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: inner,
        child: MediaQuery(
          data: mq.copyWith(
            size: inner,
            padding: div(mq.padding),
            viewPadding: div(mq.viewPadding),
            viewInsets: div(mq.viewInsets), // 키보드 높이
            systemGestureInsets: div(mq.systemGestureInsets),
            devicePixelRatio: mq.devicePixelRatio * s, // 키운 만큼 이미지·글자를 선명하게
          ),
          child: child,
        ),
      ),
    );
  }
}
