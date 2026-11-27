import 'package:flutter/material.dart';
import '../app_colors.dart';

enum DotStyle { filled, ring, hollow }

/// 세로 타임라인 한 줄: (시각) ● 내용
/// lineAbove / lineBelow로 점 위아래 선 색을 정함 (null이면 선 없음)
class TimelineRow extends StatelessWidget {
  final String? timeLabel;
  final Color dotColor;
  final DotStyle dotStyle;
  final Color? lineAbove;
  final Color? lineBelow;
  final double dotTop;
  final double bottomGap;
  final double dotSize; // 점 지름 (어르신 화면은 22)
  final double lineWidth; // 세로선 굵기 (어르신 화면은 5)
  final double timeFontSize; // 왼쪽 시각 글자 (어르신 화면은 19)
  final double timeWidth; // 왼쪽 시각 칸 폭
  final Widget child;

  const TimelineRow({
    super.key,
    this.timeLabel,
    required this.dotColor,
    this.dotStyle = DotStyle.filled,
    this.lineAbove,
    this.lineBelow,
    this.dotTop = 4,
    this.bottomGap = 22,
    this.dotSize = 16,
    this.lineWidth = 3,
    this.timeFontSize = 16,
    this.timeWidth = 54,
    required this.child,
  });

  Widget _dot() {
    final size = dotSize;
    return switch (dotStyle) {
      DotStyle.filled => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(color: dotColor.withAlpha(50), spreadRadius: 4),
            ],
          ),
        ),
      DotStyle.ring => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: dotColor, width: dotSize >= 20 ? 5 : 4),
          ),
        ),
      DotStyle.hollow => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: dotColor, width: 2),
          ),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (timeLabel != null)
            SizedBox(
              width: timeWidth,
              child: Padding(
                padding: EdgeInsets.only(top: dotTop > 3 ? dotTop - 3 : 0),
                child: Text(
                  timeLabel!,
                  style: TextStyle(
                    fontSize: timeFontSize,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          SizedBox(
            width: dotSize + 10,
            child: Column(
              children: [
                Container(
                  width: lineWidth,
                  height: dotTop,
                  color: lineAbove ?? Colors.transparent,
                ),
                _dot(),
                Expanded(
                  child: Container(
                    width: lineWidth,
                    color: lineBelow ?? Colors.transparent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomGap),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
