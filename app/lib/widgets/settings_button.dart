import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/text_size.dart';
import 'common.dart';

/// 오른쪽 위 설정(톱니바퀴). 누르면 아래에서 '글자 크기' 막대 5칸이 올라옴.
/// 막대를 움직이면 앱 전체 글자가 바로 바뀌고, 기기에 저장돼요.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  static Future<void> open(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _SettingsSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '설정 · 글자 크기',
      child: CircleButton(icon: Icons.settings_outlined, outlined: true, onTap: () => open(context)),
    );
  }
}

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: ValueListenableBuilder<int>(
          valueListenable: TextSize.level,
          builder: (context, level, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('설정', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.ink)),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Text('글자 크기',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
                  const Spacer(),
                  Tag(text: TextSize.labels[level], background: AppColors.navyTint, foreground: AppColors.navy),
                ],
              ),
              const SizedBox(height: 12),
              // 미리보기
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(18)),
                child: const Text('병원 가는 날도 든든하게\n9:00 문막읍 행정복지센터 앞에서 차를 타세요',
                    style: TextStyle(fontSize: 16, height: 1.5, fontWeight: FontWeight.w600, color: AppColors.ink)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  // 양 끝 "가"는 크기 비교용이라 앱 글자 크기 설정과 상관없이 고정
                  const Text('가',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.sub)),
                  Expanded(
                    child: Slider(
                      value: level.toDouble(),
                      min: 0,
                      max: (TextSize.scales.length - 1).toDouble(),
                      divisions: TextSize.scales.length - 1,
                      label: TextSize.labels[level],
                      activeColor: AppColors.navy,
                      onChanged: (v) => TextSize.set(v.round()),
                    ),
                  ),
                  const Text('가',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.ink)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Expanded(
                    child: Text('휴대폰 글자 크기 설정과 함께 적용돼요. 너무 크면 줄이 넘치지 않게 알아서 멈춰요.',
                        style: TextStyle(fontSize: 13, height: 1.45, color: AppColors.sub)),
                  ),
                  TextButton(
                    onPressed: level == TextSize.normal ? null : () => TextSize.set(TextSize.normal),
                    child: const Text('보통으로'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
