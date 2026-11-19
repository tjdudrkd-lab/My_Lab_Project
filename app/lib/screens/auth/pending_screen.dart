import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/session.dart';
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
        const Icon(Icons.schedule, size: 72, color: AppColors.pine),
        const SizedBox(height: 16),
        const Text('가입 신청이 접수됐어요',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.ink)),
        const SizedBox(height: 8),
        const Text('운영 담당자가 서류를 확인하면\n바로 이용할 수 있어요 (보통 1~2일)',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 18, height: 1.5, color: AppColors.slate)),
        const SizedBox(height: 24),
        for (final e in roles.entries)
          Card(
            child: ListTile(
              title: Text(roleKo[e.key] ?? e.key, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              trailing: Text(statusKo[e.value] ?? e.value,
                  style: TextStyle(
                      fontSize: 18, color: e.value == 'rejected' ? Colors.red.shade800 : AppColors.pine)),
            ),
          ),
        const SizedBox(height: 16),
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
        const SizedBox(height: 12),
        WideButton(label: '로그아웃', outlined: true, color: AppColors.slate, onPressed: () => logoutAndGoLogin(context)),
      ],
    );
  }
}
