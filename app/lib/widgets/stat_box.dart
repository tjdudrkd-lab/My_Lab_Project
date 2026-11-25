import 'package:flutter/material.dart';
import '../app_colors.dart';

/// 작은 요약 칸 (라벨 + 값). highlight=true면 노란색으로 강조.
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: highlight ? AppColors.yellowTint : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: highlight ? AppColors.yellow : AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.sub)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: highlight ? AppColors.amber : AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}
