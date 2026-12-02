import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 앱 글자 크기 (설정 톱니바퀴 → 글자 크기 막대 5칸). 기기에 저장해서 다음에 켜도 그대로.
/// 휴대폰 자체 글자 크기 설정에 곱해서 쓰고, 화면 줄이 깨지지 않게 최대 1.35배로 묶음.
class TextSize {
  TextSize._();

  /// 막대 5칸: 작게 · 조금 작게 · 보통 · 조금 크게 · 크게
  static const scales = [0.9, 0.95, 1.0, 1.15, 1.3];
  static const labels = ['작게', '조금 작게', '보통', '조금 크게', '크게'];
  static const normal = 2;

  /// 휴대폰 설정 × 앱 설정을 합친 최대 배율 (이보다 크면 메인 화면 줄이 깨질 수 있음)
  static const maxCombined = 1.35;

  static final level = ValueNotifier<int>(normal);
  static const _key = 'hangeoleum_text_size';

  static double get scale => scales[level.value];

  /// 앱을 켤 때 저장된 칸 불러오기 (main.dart)
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_key);
      if (saved != null && saved >= 0 && saved < scales.length) level.value = saved;
    } catch (_) {
      // 저장소를 못 쓰면 보통 크기로
    }
  }

  static Future<void> set(int value) async {
    level.value = value.clamp(0, scales.length - 1);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_key, level.value);
    } catch (_) {}
  }

  /// 휴대폰 글자 크기 설정과 합친 최종 배율
  static TextScaler combine(TextScaler system) {
    final s = math.min(system.scale(1.0) * scale, maxCombined);
    return TextScaler.linear(math.max(s, 0.8));
  }
}
