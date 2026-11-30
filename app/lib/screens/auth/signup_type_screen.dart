import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../widgets/big_button.dart';
import 'auth_widgets.dart';
import 'signup_form_screen.dart';

/// 가입 유형 고르기
class SignupTypeScreen extends StatelessWidget {
  const SignupTypeScreen({super.key});

  void _go(BuildContext context, String role) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => SignupFormScreen(role: role)));
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: '회원가입',
      children: [
        const Text('어떻게 이용하세요?',
            style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: AppColors.ink, letterSpacing: -1)),
        const SizedBox(height: 6),
        const Text('하나를 고르면 가입 신청서가 나와요',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.sub)),
        const SizedBox(height: 22),
        BigButton(
          label: '셔틀을 타는 어르신',
          description: '만 65세 이상 · 직접 또는 가족이 대신 신청',
          icon: Icons.elderly,
          color: AppColors.navy,
          large: true,
          onTap: () => _go(context, 'elder'),
        ),
        const SizedBox(height: 12),
        BigButton(
          label: '어르신을 돕는 보호자',
          description: '가족·요양보호사 · 일정과 귀가 알림 받기',
          icon: Icons.family_restroom,
          color: AppColors.yellow,
          onTap: () => _go(context, 'guardian'),
        ),
        const SizedBox(height: 12),
        BigButton(
          label: '셔틀 기사님',
          description: '운영자에게 받은 초대 코드가 필요해요',
          icon: Icons.directions_bus,
          color: Colors.white,
          onTap: () => _go(context, 'driver'),
        ),
        const SizedBox(height: 12),
        BigButton(
          label: '운영 담당자',
          description: '기관 초대 코드가 필요해요',
          icon: Icons.fact_check,
          color: Colors.white,
          onTap: () => _go(context, 'operator'),
        ),
        const SizedBox(height: 20),
        const NoticeBox('이미 보호자로 가입하셨나요? 로그인한 뒤 [어르신 이용 추가 신청]을 눌러 주세요.'),
      ],
    );
  }
}
