import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/session.dart';
import 'auth/login_screen.dart';
import '../widgets/common.dart';
import '../widgets/logo.dart';
import 'driver_screen.dart';
import 'elder_screen.dart';
import 'guardian_screen.dart';
import 'operator_screen.dart';

/// 1 시작: 역할 고르기
class RoleSelectScreen extends StatelessWidget {
  const RoleSelectScreen({super.key});

  /// 로그인해야만 각 화면으로 (로그인 안 했으면 로그인 화면으로. 체험용 가짜 데이터 없음)
  void _go(BuildContext context, Widget screen) {
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => Session.loggedIn ? screen : const LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 화면이 길면 역할 카드를 아래에 붙이고, 짧으면 스크롤 (넘침 빗금 방지)
      body: SafeArea(
        child: PhoneFrame(
          child: LayoutBuilder(
            builder: (context, viewport) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: viewport.maxHeight),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                     Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                      Row(
                        children: [
                          const HangeoleumLogo(),
                          const Spacer(),
                          // 어느 역할이든 로그인해야 들어갈 수 있음
                          TextButton.icon(
                            onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                              MaterialPageRoute(
                                  builder: (_) => const LoginScreen()),
                              (_) => false,
                            ),
                            icon: const Icon(Icons.login,
                                color: AppColors.navy, size: 20),
                            label: const Text(
                              '로그인',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 36),
                      const Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w900,
                            color: AppColors.ink,
                            height: 1.25,
                            letterSpacing: -1.5,
                          ),
                          children: [
                            TextSpan(text: '병원 가는 날도\n'),
                            TextSpan(
                              text: '든든하게',
                              style: TextStyle(color: AppColors.navy),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '원주세브란스기독병원 동행 셔틀',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                          color: AppColors.sub,
                        ),
                      ),
                      ],
                     ),
                     Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                      const SizedBox(height: 32),
                      _ElderCard(
                          onTap: () => _go(context, const ElderScreen())),
                      const SizedBox(height: 12),
                      _GuardianCard(
                          onTap: () => _go(context, const GuardianScreen())),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _SmallRoleCard(
                              title: '기사',
                              sub: '오늘 운행표',
                              onTap: () => _go(context, const DriverScreen()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _SmallRoleCard(
                              title: '운영자',
                              sub: '계획 승인',
                              onTap: () =>
                                  _go(context, const OperatorScreen()),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Center(
                        child: Text(
                          '로그인하면 내 화면이 열려요. 처음이면 회원가입을 해 주세요.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: AppColors.sub),
                        ),
                      ),
                      ],
                     ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 어르신: 가장 크게, 파란 카드
class _ElderCard extends StatelessWidget {
  final VoidCallback onTap;

  const _ElderCard({required this.onTap});

  Widget _circle(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.navy,
      borderRadius: BorderRadius.circular(32),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 230,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                right: -36,
                top: -36,
                child: _circle(170, AppColors.navySoft),
              ),
              Positioned(
                right: 70,
                top: 78,
                child: _circle(56, AppColors.navySoft.withAlpha(200)),
              ),
              Padding(
                padding: const EdgeInsets.all(26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Tag(
                      text: '처음이면 여기',
                      background: Colors.white,
                      foreground: AppColors.navy,
                    ),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '어르신',
                                style: TextStyle(
                                  fontSize: 46,
                                  letterSpacing: -1.5,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  height: 1.1,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                '서류 찍고 차 시간 보기',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 60,
                          height: 60,
                          decoration: const BoxDecoration(
                            color: AppColors.night,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.arrow_forward,
                              color: AppColors.yellow, size: 28),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 보호자: 노란 카드
class _GuardianCard extends StatelessWidget {
  final VoidCallback onTap;

  const _GuardianCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.yellow,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: const Padding(
          padding: EdgeInsets.fromLTRB(22, 18, 18, 18),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '보호자',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      '가족 일정과 탑승·귀가 알림',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: AppColors.ink, size: 28),
            ],
          ),
        ),
      ),
    );
  }
}

/// 기사·운영자: 작은 흰 카드
class _SmallRoleCard extends StatelessWidget {
  final String title;
  final String sub;
  final VoidCallback onTap;

  const _SmallRoleCard({
    required this.title,
    required this.sub,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(24),
      side: const BorderSide(color: AppColors.line, width: 2),
    );
    return Material(
      color: Colors.white,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                sub,
                style: const TextStyle(fontSize: 14, color: AppColors.sub),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
