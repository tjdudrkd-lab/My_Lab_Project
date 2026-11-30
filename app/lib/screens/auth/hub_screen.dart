import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/session.dart';
import '../../widgets/big_button.dart';
import '../../widgets/logo.dart';
import '../driver_screen.dart';
import '../elder_screen.dart';
import '../guardian_screen.dart';
import '../operator_screen.dart';
import 'auth_widgets.dart';
import 'guardian_link_screen.dart';
import 'link_code_screen.dart';
import 'login_screen.dart';
import 'operator_review_screen.dart';
import 'pending_screen.dart';
import 'signup_form_screen.dart';

/// 로그인 뒤 어디로 갈지: 승인된 역할이 없으면 '심사 중', 있으면 내 화면 모음
void goHome(BuildContext context) {
  final next = Session.approvedRoles.isEmpty ? const PendingScreen() : const HubScreen();
  Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => next), (_) => false);
}

Future<void> logoutAndGoLogin(BuildContext context) async {
  await Session.logout();
  if (!context.mounted) return;
  Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
}

/// 내 화면 모음: 승인된 역할의 화면 + 역할별 추가 기능 + 역할 추가 신청 + 로그아웃
class HubScreen extends StatelessWidget {
  const HubScreen({super.key});

  void _go(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final roles = Session.approvedRoles;
    final pending = Session.roles.entries.where((e) => e.value == 'pending').map((e) => roleKo[e.key]).toList();
    final canAdd = const ['elder', 'guardian'].where((r) => !Session.roles.containsKey(r) || Session.roles[r] == 'rejected');

    return AuthPage(
      showBack: false,
      children: [
        const Align(alignment: Alignment.centerLeft, child: HangeoleumLogo()),
        const SizedBox(height: 28),
        Text('${Session.name} 님, 안녕하세요',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: AppColors.sub)),
        const SizedBox(height: 4),
        Text(roles.length > 1 ? '어느 화면으로 들어갈까요?' : '오늘도 한걸음',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: AppColors.ink, letterSpacing: -1)),
        const SizedBox(height: 22),
        if (roles.contains('elder')) ...[
          BigButton(
            label: '내 병원 셔틀',
            description: '서류를 찍고 차 타는 시간을 확인해요',
            icon: Icons.elderly,
            color: AppColors.navy,
            large: true,
            onTap: () => _go(context, const ElderScreen()),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '보호자 연결 번호',
            description: '가족에게 숫자 6개를 알려 주세요',
            icon: Icons.pin,
            color: Colors.white,
            onTap: () => _go(context, const LinkCodeScreen()),
          ),
          const SizedBox(height: 16),
        ],
        if (roles.contains('guardian')) ...[
          BigButton(
            label: '가족 일정 보기',
            description: '병원 일정과 탑승·귀가 알림을 봐요',
            icon: Icons.family_restroom,
            color: AppColors.yellow,
            onTap: () => _go(context, const GuardianScreen()),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '어르신 연결하기',
            description: '어르신 화면의 숫자 6개를 입력해요',
            icon: Icons.link,
            color: Colors.white,
            onTap: () => _go(context, const GuardianLinkScreen()),
          ),
          const SizedBox(height: 16),
        ],
        if (roles.contains('driver')) ...[
          BigButton(
            label: '오늘 운행표',
            description: '승차 순서와 승객 특이사항을 봐요',
            icon: Icons.directions_bus,
            color: AppColors.navy,
            onTap: () => _go(context, const DriverScreen()),
          ),
          const SizedBox(height: 16),
        ],
        if (roles.contains('operator')) ...[
          BigButton(
            label: '운행 계획 승인',
            description: '운행 계획과 확인할 예약을 봐요',
            icon: Icons.fact_check,
            color: AppColors.navy,
            onTap: () => _go(context, const OperatorScreen()),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '가입 심사 · 초대 코드',
            description: '가입 신청을 승인하고 기사 초대 코드를 만들어요',
            icon: Icons.how_to_reg,
            color: Colors.white,
            onTap: () => _go(context, const OperatorReviewScreen()),
          ),
          const SizedBox(height: 16),
        ],
        if (pending.isNotEmpty) NoticeBox('${pending.join(', ')} 이용은 운영 담당자가 확인하고 있어요.'),
        for (final r in canAdd)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: WideButton(
              label: '${roleKo[r]} 이용 추가 신청',
              outlined: true,
              height: 54,
              onPressed: () => _go(context, SignupFormScreen(role: r, addRole: true)),
            ),
          ),
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            onPressed: () => logoutAndGoLogin(context),
            icon: const Icon(Icons.logout, color: AppColors.sub, size: 20),
            label: const Text('로그아웃',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.sub)),
          ),
        ),
      ],
    );
  }
}
