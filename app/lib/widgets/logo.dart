import 'package:flutter/material.dart';
import '../app_colors.dart';

/// 노란 원 + 파란 원이 겹친 한걸음 로고
class HangeoleumLogo extends StatelessWidget {
  final double size;

  const HangeoleumLogo({super.key, this.size = 22});

  Widget _dot(Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size * 1.5,
          height: size,
          child: Stack(
            children: [
              Positioned(left: 0, child: _dot(AppColors.yellow)),
              Positioned(left: size * 0.5, child: _dot(AppColors.navy)),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '한걸음',
          style: TextStyle(
            fontSize: size * 0.8,
            fontWeight: FontWeight.w900,
            color: AppColors.ink,
          ),
        ),
      ],
    );
  }
}
