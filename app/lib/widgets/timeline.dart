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
    required this.child,
  });

  Widget _dot() {
    const size = 16.0;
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
            border: Border.all(color: dotColor, width: 4),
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
              width: 54,
              child: Padding(
                padding: EdgeInsets.only(top: dotTop > 3 ? dotTop - 3 : 0),
                child: Text(
                  timeLabel!,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          SizedBox(
            width: 26,
            child: Column(
              children: [
                Container(
                  width: 3,
                  height: dotTop,
                  color: lineAbove ?? Colors.transparent,
                ),
                _dot(),
                Expanded(
                  child: Container(
                    width: 3,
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
