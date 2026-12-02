import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/inbox.dart';
import '../data/reservation_repository.dart';
import '../models/app_notification.dart';
import '../screens/auth/operator_review_screen.dart';
import '../screens/notifications_screen.dart';
import '../screens/operator_guides_screen.dart';
import '../screens/operator_screen.dart';
import 'common.dart';

/// 오른쪽 위 알림 종 (설정 톱니바퀴 왼쪽). 새 알림이 있으면 빨간 점.
/// 누르면 알림 화면. 운영자 할 일을 누르면 onLink 로 (없으면 기본: 그 화면으로 이동)
class NotificationBell extends StatefulWidget {
  final List<String> roles;
  final Future<void> Function(BuildContext context, String link)? onLink;

  const NotificationBell({super.key, required this.roles, this.onLink});

  /// 운영자 할 일 기본 이동: 안내문 화면 / 운영자 화면의 탭 / 가입 심사
  static Future<void> openLink(BuildContext context, String link) async {
    if (link.startsWith('guides:')) {
      final date = link.substring('guides:'.length);
      try {
        final plan = await ReservationRepository().getPlan(date);
        if (!context.mounted) return;
        if (plan == null) {
          showNote(context, '그 날짜의 운행 계획이 없어요.');
          return;
        }
        await Navigator.push(context, MaterialPageRoute(builder: (_) => OperatorGuidesScreen(plan: plan)));
      } catch (e) {
        if (context.mounted) {
          showNote(context, e is ApiException ? e.message : '서버에 연결할 수 없어요.');
        }
      }
      return;
    }
    final Widget? screen = switch (link) {
      'checks' => const OperatorScreen(initialTab: 1),
      'flags' => const OperatorScreen(initialTab: 2),
      'review' => const OperatorReviewScreen(),
      _ => null,
    };
    if (screen != null) await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  bool _new = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    try {
      final list = await Inbox.load(widget.roles);
      final seen = await Inbox.lastSeen(widget.roles);
      if (mounted) setState(() => _new = list.any((n) => Inbox.isNew(n, seen)));
    } catch (_) {
      // 못 불러오면 점 없이 (화면에 들어가면 이유가 보임)
    }
  }

  Future<void> _open() async {
    final picked = await Navigator.push<AppNotification>(
      context,
      MaterialPageRoute(builder: (_) => NotificationsScreen(roles: widget.roles)),
    );
    if (!mounted) return;
    if (picked != null && picked.link.isNotEmpty) {
      await (widget.onLink ?? NotificationBell.openLink)(context, picked.link);
    }
    if (mounted) await _check();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '알림',
      child: Stack(
        children: [
          CircleButton(icon: Icons.notifications_none, outlined: true, onTap: _open),
          if (_new)
            Positioned(
              right: 9,
              top: 9,
              child: Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(color: AppColors.red, shape: BoxShape.circle),
              ),
            ),
        ],
      ),
    );
  }
}
