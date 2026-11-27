import 'package:flutter/material.dart';

/// 앱 전체 색 (디자인 시안 기준: 진한 파랑 + 노랑)
class AppColors {
  static const navy = Color(0xFF143C96); // 대표 파랑
  static const navySoft = Color(0xFF2E5BC4); // 파란 카드 위 장식 원
  static const navyTint = Color(0xFFE7EDF9); // 아이콘 배경
  static const night = Color(0xFF111C33); // 가장 진한 버튼
  static const yellow = Color(0xFFFFC700);
  static const yellowTint = Color(0xFFFFF4CC);
  static const amber = Color(0xFFB07800); // 노란 배경 위 글자
  static const red = Color(0xFFD7263D);
  static const redTint = Color(0xFFFDE8EB);
  static const ink = Color(0xFF111827); // 기본 글자
  static const sub = Color(0xFF6B7280); // 보조 글자
  static const faint = Color(0xFFB8C0CC); // 아직 안 된 단계
  static const line = Color(0xFFE3E7EF);
  static const background = Color(0xFFF3F5FA);

  // ── 옛 색 이름 (D가 만든 로그인·가입 화면이 씀). 새 색으로 연결해 둠 ──
  static const pine = navy;
  static const pineLight = navySoft;
  static const guardianBlue = navy;
  static const busAmber = amber;
  static const slate = sub;
  static const noticeBg = yellowTint;
}
