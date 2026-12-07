import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/session.dart';
import '../screens/auth/hub_screen.dart';
import 'common.dart';

/// 각 역할 첫 화면 오른쪽 위 로그아웃 버튼. 누르면 한 번 더 물어보고 로그아웃 → 로그인 화면.
/// 로그인 유지(저장된 로그인)도 같이 지워짐.
/// compact=true 면 동그란 아이콘만 (보호자 위 줄처럼 자리가 좁을 때)
class LogoutButton extends StatelessWidget {
  final bool compact;

  const LogoutButton({super.key, this.compact = false});

  /// 한 번 더 묻고 로그아웃 (설정 화면 맨 아래 버튼도 이걸 씀)
  static Future<void> confirm(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('로그아웃할까요?'),
        content: Text('${Session.name.isEmpty ? '' : '${Session.name} 님, '}다음에 들어올 때 다시 로그인해야 해요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('로그아웃')),
        ],
      ),
    );
    if (ok == true && context.mounted) await logoutAndGoLogin(context);
  }

  @override
  Widget build(BuildContext context) {
    if (!Session.loggedIn) return const SizedBox.shrink();
    if (compact) {
      return Tooltip(
        message: '로그아웃',
        child: CircleButton(icon: Icons.logout, outlined: true, onTap: () => confirm(context)),
      );
    }
    const shape = StadiumBorder(side: BorderSide(color: AppColors.line, width: 1.5));
    return Material(
      color: Colors.white,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: () => confirm(context),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.logout, size: 18, color: AppColors.sub),
              SizedBox(width: 6),
              Text('로그아웃', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.sub)),
            ],
          ),
        ),
      ),
    );
  }
}
