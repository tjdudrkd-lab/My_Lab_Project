import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../models/app_notification.dart';
import '../models/guardian_trip.dart';
import '../utils/format.dart';

class GuardianScreen extends StatefulWidget {
  const GuardianScreen({super.key});

  @override
  State<GuardianScreen> createState() => _GuardianScreenState();
}

class _GuardianScreenState extends State<GuardianScreen> {
  final _repo = ReservationRepository();
  late final Future<List<GuardianTrip>> _trips;
  late final Future<List<AppNotification>> _notifications;

  @override
  void initState() {
    super.initState();
    _trips = _repo.getGuardianTrips();
    _notifications = _repo.getNotifications();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('보호자'),
          bottom: const TabBar(
            labelColor: AppColors.guardianBlue,
            indicatorColor: AppColors.guardianBlue,
            labelStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            tabs: [Tab(text: '일정'), Tab(text: '알림')],
          ),
        ),
        body: TabBarView(
          children: [
            _FutureList<GuardianTrip>(
              future: _trips,
              emptyText: '다가오는 병원 일정이 없어요',
              itemBuilder: (trip) => _TripCard(trip: trip),
            ),
            _FutureList<AppNotification>(
              future: _notifications,
              emptyText: '받은 알림이 없어요',
              itemBuilder: (n) => _NotificationTile(notification: n),
            ),
          ],
        ),
      ),
    );
  }
}

/// 데이터를 기다렸다가 목록으로 보여주는 공통 틀 (불러오는 중 / 오류 / 빈 목록 처리)
class _FutureList<T> extends StatelessWidget {
  final Future<List<T>> future;
  final String emptyText;
  final Widget Function(T item) itemBuilder;

  const _FutureList({
    required this.future,
    required this.emptyText,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<T>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return const Center(
            child: Text('불러오지 못했어요. 잠시 후 다시 열어 주세요.',
                style: TextStyle(fontSize: 16)),
          );
        }
        final items = snapshot.data ?? [];
        if (items.isEmpty) {
          return Center(
            child: Text(emptyText,
                style: const TextStyle(fontSize: 17, color: AppColors.slate)),
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) => itemBuilder(items[i]),
            ),
          ),
        );
      },
    );
  }
}

/// 일정 카드: 누구 / 어느 병원 / 언제 + 탑승·귀가·동행·준비사항
class _TripCard extends StatelessWidget {
  final GuardianTrip trip;

  const _TripCard({required this.trip});

  @override
  Widget build(BuildContext context) {
    final r = trip.reservation;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDDE3E0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${trip.relation} ${trip.elderName}',
                style: const TextStyle(fontSize: 15, color: AppColors.slate),
              ),
              const Spacer(),
              if (r.needsCheck)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.noticeBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    '확인 중',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.busAmber,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            r.hospital,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${formatShortDate(r.date)} ${formatTime(r.time)} 진료',
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: AppColors.guardianBlue,
            ),
          ),
          const SizedBox(height: 16),
          _LabeledRow(
            icon: Icons.directions_bus,
            label: '탑승',
            value: '${formatTime(trip.pickupTime)} · ${trip.pickupPoint}',
          ),
          _LabeledRow(
            icon: Icons.home,
            label: '귀가',
            value: '${formatTime(trip.returnTime)}쯤 병원에서 출발',
          ),
          if (r.needCompanion)
            const _LabeledRow(
              icon: Icons.people,
              label: '동행',
              value: '보호자가 함께 가야 해요',
              emphasize: true,
            ),
          if (r.prep.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              '준비할 것',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            for (final p in r.prep)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('· $p', style: const TextStyle(fontSize: 16)),
              ),
          ],
        ],
      ),
    );
  }
}

class _LabeledRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool emphasize;

  const _LabeledRow({
    required this.icon,
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = emphasize ? AppColors.busAmber : AppColors.slate;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(width: 8),
          SizedBox(
            width: 40,
            child: Text(label, style: TextStyle(fontSize: 15, color: color)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: emphasize ? FontWeight.w600 : FontWeight.w400,
                color: AppColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 알림 한 줄: 종류별 아이콘 + 제목 + 내용 + 시각, 안 읽은 건 파란 점
class _NotificationTile extends StatelessWidget {
  final AppNotification notification;

  const _NotificationTile({required this.notification});

  (IconData, Color) _style(String type) {
    switch (type) {
      case 'boarding':
        return (Icons.directions_bus, AppColors.busAmber);
      case 'return':
        return (Icons.home, AppColors.pine);
      case 'check':
        return (Icons.info_outline, AppColors.slate);
      default:
        return (Icons.event, AppColors.guardianBlue);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final (icon, color) = _style(n.type);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: n.read ? Colors.white : const Color(0xFFEEF3FA),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFDDE3E0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: color.withAlpha(30),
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
                      fontSize: 17, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(n.body,
                    style: const TextStyle(fontSize: 15, height: 1.4)),
                const SizedBox(height: 6),
                Text(
                  '${formatShortDate(n.datePart)} ${formatTime(n.timePart)}',
                  style: const TextStyle(fontSize: 13, color: AppColors.slate),
                ),
              ],
            ),
          ),
          if (!n.read)
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(top: 6, left: 8),
              decoration: const BoxDecoration(
                color: AppColors.guardianBlue,
                shape: BoxShape.circle,
              ),
            ),
        ],
      ),
    );
  }
}
