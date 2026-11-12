import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../widgets/big_button.dart';
import 'elder_screen.dart';
import 'guardian_screen.dart';
import 'driver_screen.dart';
import 'operator_screen.dart';

class RoleSelectScreen extends StatelessWidget {
  const RoleSelectScreen({super.key});

  void _go(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
              children: [
                const Text(
                  '한걸음',
                  style: TextStyle(
                    fontSize: 44,
                    fontWeight: FontWeight.w800,
                    color: AppColors.pine,
                    letterSpacing: -1,
                  ),
                ),
                const Text(
                  '원주세브란스기독병원 동행 셔틀',
                  style: TextStyle(fontSize: 15, color: AppColors.slate),
                ),
                const SizedBox(height: 16),
                const Text(
                  '누구로 시작할까요?',
                  style: TextStyle(fontSize: 22, color: AppColors.ink),
                ),
                const SizedBox(height: 32),
                BigButton(
                  label: '어르신',
                  description: '서류를 찍고 차 타는 시간을 확인해요',
                  icon: Icons.elderly,
                  color: AppColors.pine,
                  large: true,
                  onTap: () => _go(context, const ElderScreen()),
                ),
                const SizedBox(height: 16),
                BigButton(
                  label: '보호자',
                  description: '가족의 병원 일정과 탑승·귀가 알림을 봐요',
                  icon: Icons.family_restroom,
                  color: AppColors.guardianBlue,
                  onTap: () => _go(context, const GuardianScreen()),
                ),
                const SizedBox(height: 12),
                BigButton(
                  label: '기사',
                  description: '오늘 운행표와 승차 순서를 봐요',
                  icon: Icons.directions_bus,
                  color: AppColors.busAmber,
                  onTap: () => _go(context, const DriverScreen()),
                ),
                const SizedBox(height: 12),
                BigButton(
                  label: '운영자',
                  description: '운행 계획을 승인하고 확인할 예약을 봐요',
                  icon: Icons.fact_check,
                  color: AppColors.slate,
                  onTap: () => _go(context, const OperatorScreen()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
