import 'package:flutter/material.dart';

/// 앱 전체 색 (최종 시안: 네이비 & 옐로, docs/design/DESIGN.md 1-1)
/// 글자색 짝: navy·night 위 → 흰색/노랑, yellow 위 → ink (흰 글자 금지)
class AppColors {
  static const navy = Color(0xFF0B3D91); // 주색
  static const navySoft = Color(0xFF1E4FA8); // 파란 카드 위 장식 원
  static const navyTint = Color(0xFFE3EAF6); // 아이콘 배경
  static const night = Color(0xFF0B1F3A); // 가장 진한 버튼
  static const yellow = Color(0xFFFFC800); // 보조색
  static const yellowTint = Color(0xFFFFF4CC);
  static const amber = Color(0xFF8A5D00); // 연한 노란 배경 위 아이콘·글자
  static const red = Color(0xFFB3261E); // 금식, 진료 중
  static const redTint = Color(0xFFFCE8E6);
  static const ink = Color(0xFF0B1F3A); // 기본 글자
  static const sub = Color(0xFF4A5568); // 보조 글자
  static const faint = Color(0xFFA9B6C8); // 아직 안 된 단계
  static const line = Color(0xFFD5DDE8);
  static const background = Color(0xFFF1F4F9);
  static const green = Color(0xFF1B7F4B); // 보호자 역할·귀가 편·완료 글자 (DESIGN_v2 2장)
  static const greenTint = Color(0xFFE3F4EA); // 위 태그 바탕
  static const paleBlue = Color(0xFFC9D6EE); // 네이비 카드 위 보조 글자 (연파랑)

  // ── 옛 색 이름 (D가 만든 로그인·가입 화면이 씀). 새 색으로 연결해 둠 ──
  static const pine = navy;
  static const pineLight = navySoft;
  static const guardianBlue = navy;
  static const busAmber = amber;
  static const slate = sub;
  static const noticeBg = yellowTint;
}
