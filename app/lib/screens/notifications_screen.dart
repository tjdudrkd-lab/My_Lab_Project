import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/inbox.dart';
import '../data/reservation_repository.dart';
import '../models/app_notification.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 알림 목록 (오른쪽 위 종 버튼). 역할마다 받은 알림 + 운영자 할 일.
/// 할 일을 누르면 그 알림을 돌려주고 닫힘 → 종 버튼이 그 화면으로 이동
/// 어르신·보호자는 맨 위에 '빠른 일정' (다음 탑승 한 줄, 네이비 카드)이 늘 붙어 있음
class NotificationsScreen extends StatefulWidget {
  final List<String> roles;

  const NotificationsScreen({super.key, required this.roles});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final Future<(List<AppNotification>, String)> _data = _load();
  late final Future<Trip?> _quick = _quickTrip();

  bool get _family => widget.roles.contains('elder') || widget.roles.contains('guardian');

  /// 목록 + 이 화면을 열기 전에 마지막으로 본 시각 (새 알림 표시용). 열었으니 지금까지 본 것으로 기록
  Future<(List<AppNotification>, String)> _load() async {
    final seen = await Inbox.lastSeen(widget.roles);
    final list = await Inbox.load(widget.roles);
    await Inbox.markSeen(widget.roles, Inbox.now());
    return (list, seen);
  }

  /// 빠른 일정: 어르신은 내 다음 일정, 보호자는 가족 중 가장 가까운 일정 (못 불러오면 없음)
  Future<Trip?> _quickTrip() async {
    if (!_family) return null;
    final repo = ReservationRepository();
    final trips = <Trip>[];
    try {
      if (widget.roles.contains('elder')) {
        final t = await repo.getElderToday();
        if (t != null) trips.add(t);
      }
    } catch (_) {}
    try {
      if (widget.roles.contains('guardian')) trips.addAll(await repo.getFamilyTrips());
    } catch (_) {}
    if (trips.isEmpty) return null;
    String key(Trip t) => '${t.reservation.date} ${t.hasPickup ? t.pickupTime : t.reservation.time}';
    trips.sort((a, b) => key(a).compareTo(key(b)));
    final today = ymd(DateTime.now());
    return trips.firstWhere((t) => t.reservation.date.compareTo(today) >= 0, orElse: () => trips.first);
  }

  String _errorText(Object? e) {
    if (e is UserMessage) return e.message;
    if (e is ApiException) return e.message;
    return '알림을 불러오지 못했어요.';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(List<AppNotification>, String)>(
      future: _data,
      builder: (context, snap) {
        final List<Widget> body;
        if (snap.connectionState != ConnectionState.done) {
          body = const [CenterMessage()];
        } else if (snap.hasError) {
          body = [CenterMessage(text: _errorText(snap.error))];
        } else if (snap.data!.$1.isEmpty) {
          body = [
            if (_family) _QuickCard(trip: _quick),
            CenterMessage(
              text: widget.roles.length == 1 && widget.roles.first == 'operator'
                  ? '지금 할 일이 없어요'
                  : '받은 알림이 없어요',
            ),
          ];
        } else {
          final (list, seen) = snap.data!;
          body = [
            if (_family) ...[
              _QuickCard(trip: _quick),
              const SectionLabel('받은 알림'),
            ],
            for (final n in list) ...[
              _NotificationTile(
                notification: n,
                isNew: Inbox.isNew(n, seen),
                onTap: n.link.isEmpty ? null : () => Navigator.pop(context, n),
              ),
              const SizedBox(height: 10),
            ],
          ];
        }
        return AppPage(top: const AppTopBar(title: '알림'), children: body);
      },
    );
  }
}

/// 빠른 일정 (어르신·보호자 알림 맨 위 고정): "내일 오전 7:18 탑승 / 귀래면 행정복지센터 앞 · 보호자와 함께"
class _QuickCard extends StatelessWidget {
  final Future<Trip?> trip;

  const _QuickCard({required this.trip});

  static String _day(String date) {
    final d = DateTime.tryParse(date);
    if (d == null) return date;
    final now = DateTime.now();
    final diff = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    return switch (diff) { 0 => '오늘', 1 => '내일', 2 => '모레', _ => formatShortDate(date) };
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Trip?>(
      future: trip,
      builder: (context, snap) {
        final t = snap.data;
        if (t == null) return const SizedBox.shrink();
        final r = t.reservation;
        final who = t.relation.isNotEmpty ? '${t.relation} · ' : '';
        final title = t.hasPickup
            ? '$who${_day(r.date)} ${formatClock(t.pickupTime)} 탑승'
            : '$who${_day(r.date)} ${formatClock(r.time)} 진료';
        final sub = t.hasPickup
            ? [t.pickupPoint, if (r.needCompanion) '보호자와 함께'].where((x) => x.isNotEmpty).join(' · ')
            : '차 타는 시간은 곧 알려 드려요';
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionLabel('빠른 일정'),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: AppColors.navy, borderRadius: BorderRadius.circular(24)),
                child: Row(
                  children: [
                    const IconDot(icon: Icons.directions_bus, background: AppColors.navySoft, color: AppColors.yellow),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
                          if (sub.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(sub, style: const TextStyle(fontSize: 13, color: AppColors.paleBlue)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final AppNotification notification;
  final bool isNew;
  final VoidCallback? onTap; // 할 일만 누를 수 있음

  const _NotificationTile({required this.notification, required this.isNew, this.onTap});

  (IconData, Color, Color) _style(String type) {
    switch (type) {
      case 'boarding':
        return (Icons.check_rounded, AppColors.navy, AppColors.navyTint);
      case 'return':
        return (Icons.schedule, AppColors.red, AppColors.redTint);
      case 'check':
        return (Icons.info_outline, AppColors.amber, AppColors.yellowTint);
      case 'drive':
        return (Icons.airport_shuttle, AppColors.navy, AppColors.navyTint);
      case 'todo':
        return (Icons.campaign_outlined, AppColors.red, AppColors.redTint);
      default:
        return (Icons.notifications_none, AppColors.amber, AppColors.yellowTint);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final (icon, color, tint) = _style(n.type);
    final card = SoftCard(
      padding: const EdgeInsets.all(16),
      borderColor: isNew ? (n.link.isNotEmpty ? AppColors.red : AppColors.navy) : AppColors.line,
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
                Text(n.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(n.body, style: const TextStyle(fontSize: 14, height: 1.45)),
                if (n.link.isEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${formatShortDate(n.datePart)} ${formatClock(n.timePart)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.sub),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null)
            const Padding(
              padding: EdgeInsets.only(left: 6, top: 8),
              child: Icon(Icons.chevron_right, color: AppColors.sub),
            )
          else if (isNew)
            Container(
              width: 9,
              height: 9,
              margin: const EdgeInsets.only(top: 6, left: 8),
              decoration: const BoxDecoration(color: AppColors.red, shape: BoxShape.circle),
            ),
        ],
      ),
    );
    if (onTap == null) return card;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(24), child: card);
  }
}
