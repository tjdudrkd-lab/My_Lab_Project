import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/session.dart';
import '../screens/auth/hub_screen.dart';
import '../screens/role_select_screen.dart';

/// 노란 원 + 파란 원이 겹친 한걸음 로고.
/// 누르면 홈으로: 로그인했으면 내 화면 모음(허브), 안 했으면 첫 화면(역할 고르기)
class HangeoleumLogo extends StatelessWidget {
  final double size;

  const HangeoleumLogo({super.key, this.size = 22});

  Widget _dot(Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );

  void _goHome(BuildContext context) {
    if (Session.loggedIn) {
      goHome(context);
    } else {
      Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const RoleSelectScreen()), (_) => false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '한걸음 홈으로',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _goHome(context),
          child: _mark(),
        ),
      ),
    );
  }

  Widget _mark() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: size * 1.5,
          height: size,
          child: Stack(
            children: [
              Positioned(left: 0, child: _dot(AppColors.yellow)),
              Positioned(left: size * 0.5, child: _dot(AppColors.navy)),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '한걸음',
          style: TextStyle(
            fontSize: size * 0.8,
            fontWeight: FontWeight.w900,
            color: AppColors.ink,
          ),
        ),
      ],
    );
  }
}
