import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../models/app_notification.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 보호자 알림 목록 (종 버튼)
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final Future<List<AppNotification>> _list;

  @override
  void initState() {
    super.initState();
    _list = ReservationRepository().getNotifications();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AppNotification>>(
      future: _list,
      builder: (context, snap) {
        final List<Widget> body;
        if (snap.connectionState != ConnectionState.done) {
          body = const [CenterMessage()];
        } else if (snap.hasError) {
          body = [CenterMessage(text: snap.error.toString())];
        } else if ((snap.data ?? const []).isEmpty) {
          body = const [CenterMessage(text: '받은 알림이 없어요')];
        } else {
          body = [
            for (final n in snap.data!) ...[
              _NotificationTile(notification: n),
              const SizedBox(height: 10),
            ],
          ];
        }
        return AppPage(top: const AppTopBar(title: '알림'), children: body);
      },
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotification notification;

  const _NotificationTile({required this.notification});

  (IconData, Color, Color) _style(String type) {
    switch (type) {
      case 'boarding':
        return (Icons.directions_bus, AppColors.navy, AppColors.navyTint);
      case 'return':
        return (Icons.home, AppColors.ink, AppColors.yellowTint);
      case 'check':
        return (Icons.info_outline, AppColors.amber, AppColors.yellowTint);
      default:
        return (Icons.event, AppColors.navy, AppColors.navyTint);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final (icon, color, tint) = _style(n.type);
    return SoftCard(
      padding: const EdgeInsets.all(16),
      borderColor: n.read ? AppColors.line : AppColors.navy,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  n.title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(n.body,
                    style: const TextStyle(fontSize: 14, height: 1.45)),
                const SizedBox(height: 6),
                Text(
                  '${formatShortDate(n.datePart)} ${formatClock(n.timePart)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.sub),
                ),
              ],
            ),
          ),
          if (!n.read)
            Container(
              width: 9,
              height: 9,
              margin: const EdgeInsets.only(top: 6, left: 8),
              decoration: const BoxDecoration(
                color: AppColors.red,
                shape: BoxShape.circle,
              ),
            ),
        ],
      ),
    );
  }
}
