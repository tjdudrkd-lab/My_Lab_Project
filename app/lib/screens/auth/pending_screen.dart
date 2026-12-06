import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';
import '../../widgets/logout_button.dart';
import 'auth_widgets.dart';
import 'hub_screen.dart';
import 'signup_form_screen.dart';

/// 승인된 역할이 아직 없을 때: 심사 중 / 반려 안내
class PendingScreen extends StatefulWidget {
  const PendingScreen({super.key});

  @override
  State<PendingScreen> createState() => _PendingScreenState();
}

class _PendingScreenState extends State<PendingScreen> {
  bool _busy = false;

  Future<void> _check() async {
    setState(() => _busy = true);
    try {
      await Session.refresh();
      if (!mounted) return;
      if (Session.approvedRoles.isNotEmpty) {
        goHome(context);
      } else {
        setState(() {});
        showMessage(context, '아직 확인 중이에요. 조금만 기다려 주세요');
      }
    } catch (_) {
      if (mounted) showMessage(context, '서버에 연결할 수 없어요');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final roles = Session.roles;
    final rejected = roles.entries.where((e) => e.value == 'rejected').map((e) => e.key).toList();

    return AuthPage(
      showBack: false,
      children: [
        // 로그아웃: 다른 화면들과 같은 자리 (오른쪽 위)
        const Align(alignment: Alignment.centerRight, child: LogoutButton(compact: true)),
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: 96,
            height: 96,
            decoration: const BoxDecoration(color: AppColors.navyTint, shape: BoxShape.circle),
            child: const Icon(Icons.schedule, size: 52, color: AppColors.navy),
          ),
        ),
        const SizedBox(height: 20),
        const Text('가입 신청이 접수됐어요',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.ink, letterSpacing: -1)),
        const SizedBox(height: 8),
        const Text('운영 담당자가 서류를 확인하면\n바로 이용할 수 있어요 (보통 1~2일)',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 17, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.sub)),
        const SizedBox(height: 24),
        for (final e in roles.entries)
          AuthListTile(
            icon: _roleIcon(e.key),
            title: roleKo[e.key] ?? e.key,
            trailing: Tag(
              text: statusKo[e.value] ?? e.value,
              background: e.value == 'rejected'
                  ? AppColors.redTint
                  : e.value == 'approved'
                      ? AppColors.navyTint
                      : AppColors.yellowTint,
              foreground: e.value == 'rejected'
                  ? AppColors.red
                  : e.value == 'approved'
                      ? AppColors.navy
                      : AppColors.amber,
            ),
          ),
        const SizedBox(height: 12),
        if (rejected.isNotEmpty) ...[
          const NoticeBox('반려된 신청이 있어요. 운영 담당자에게 사유를 듣고 다시 신청할 수 있어요.'),
          for (final r in rejected)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: WideButton(
                label: '${roleKo[r]} 다시 신청',
                outlined: true,
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => SignupFormScreen(role: r, addRole: true))),
              ),
            ),
        ],
        WideButton(label: '승인됐는지 다시 확인', busy: _busy, onPressed: _check),
      ],
    );
  }

  static IconData _roleIcon(String role) => switch (role) {
        'elder' => Icons.elderly,
        'guardian' => Icons.family_restroom,
        'driver' => Icons.directions_bus,
        _ => Icons.fact_check,
      };
}
