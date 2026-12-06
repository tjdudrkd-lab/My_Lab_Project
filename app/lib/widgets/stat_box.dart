import 'package:flutter/material.dart';
import '../app_colors.dart';

/// 숫자 칸 (DESIGN_v2 P4): navyTint 바탕, 테두리 없음, 값 22 w900 navy, 라벨 12 w700 sub.
/// highlight=true 면 연노랑 바탕 + amber 값 (주의할 숫자)
class StatBox extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const StatBox({
    super.key,
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? AppColors.yellowTint : AppColors.navyTint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 글자가 커져도 칸 안에서 한 줄로
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                color: highlight ? AppColors.amber : AppColors.navy,
              ),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(label,
                maxLines: 1,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.sub)),
          ),
        ],
      ),
    );
  }
}

/// 숫자 칸 3~4개를 간격 8로 나란히
class StatRow extends StatelessWidget {
  final List<StatBox> boxes;

  const StatRow(this.boxes, {super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < boxes.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: boxes[i]),
        ],
      ],
    );
  }
}
