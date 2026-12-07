import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/speaker.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'ticket_screen.dart';

/// 3 판독 결과: 어르신이 큰 글씨로 확인
class ElderResultScreen extends StatelessWidget {
  final Reservation reservation;

  const ElderResultScreen({super.key, required this.reservation});

  /// "네, 맞아요": 탑승권이 있으면 보여주고, 운행 계획 전이면 접수 안내 후 홈으로
  Future<void> _confirm(BuildContext context) async {
    Speaker.stop();
    final repo = ReservationRepository();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.confirmReading(reservation);
      final trip = await repo.getTicketFor(reservation);
      if (!context.mounted) return;
      if (trip == null) {
        Navigator.pop(context);
        messenger.showSnackBar(SnackBar(
          content: Text(reservation.needsCheck
              ? '예약을 접수했어요. 직원이 확인한 뒤 차 시간을 알려 드려요.'
              : '예약을 접수했어요. 진료 3일 전에 차 시간이 정해지면 알려 드려요.'),
        ));
        return;
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => TicketScreen(trip: trip)),
      );
    } catch (e) {
      if (context.mounted) {
        showNote(context, e is ApiException ? e.message : '서버에 연결할 수 없어요.');
      }
    }
  }

  /// "아니에요, 다시 찍을게요": 서버에 이미 저장된 예약은 취소로 바꾸고 돌아감
  Future<void> _retry(BuildContext context) async {
    Speaker.stop();
    try {
      await ReservationRepository().cancelReading(reservation);
    } catch (_) {
      // 취소가 안 돼도 다시 찍는 건 막지 않음 (운영자가 확인 필요 목록에서 정리)
    }
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final r = reservation;
    return AppPage(
      top: const AppTopBar(title: '이렇게 읽었어요'),
      children: [
        _ReadNotice(reservation: r),
        const SizedBox(height: 14),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (r.patientName.isNotEmpty) ...[
                _InfoRow(
                  icon: Icons.person_outline,
                  label: '타는 분',
                  value: '${r.patientName} 님',
                ),
                const Divider(
                    height: 1, indent: 20, endIndent: 20, color: AppColors.line),
              ],
              _InfoRow(
                icon: Icons.local_hospital_outlined,
                label: '병원',
                value: r.hospital,
                sub: r.department,
              ),
              // 날짜·시간: 가장 중요한 정보라 노란 칸에 제일 크게
              Container(
                color: AppColors.yellow,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: AppColors.navy,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.schedule,
                          color: Colors.white, size: 26),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formatShortDate(r.date),
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          Text(
                            formatClock(r.time),
                            style: const TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w900,
                              color: AppColors.ink,
                              height: 1.15,
                              letterSpacing: -1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (r.needCompanion)
                const _InfoRow(
                  icon: Icons.people_outline,
                  value: '보호자와 함께 가요',
                ),
              if (r.needCompanion && r.prep.isNotEmpty)
                const Divider(
                    height: 1, indent: 20, endIndent: 20, color: AppColors.line),
              if (r.prep.isNotEmpty)
                _InfoRow(
                  icon: Icons.restaurant,
                  label: '준비할 것',
                  value: r.prep.join('\n'),
                  iconColor: AppColors.red,
                  iconBackground: AppColors.redTint,
                  valueColor: AppColors.red,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton.icon(
            onPressed: () async {
              final ok = await Speaker.toggle(Speaker.forReading(r));
              if (!ok && context.mounted) showNote(context, '이 기기에서는 소리로 읽어 줄 수 없어요.');
            },
            icon: const Icon(Icons.volume_up_outlined,
                color: AppColors.navy, size: 26),
            label: const Text(
              '소리로 들어보기',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
        ),
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PillButton(
            label: '네, 맞아요',
            height: 80,
            fontSize: 26,
            onPressed: () => _confirm(context),
          ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => _retry(context),
            child: const Text(
              '아니에요, 다시 찍을게요',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 맨 위 한 줄: 잘 읽었는지 / 확인이 필요한지
class _ReadNotice extends StatelessWidget {
  final Reservation reservation;

  const _ReadNotice({required this.reservation});

  @override
  Widget build(BuildContext context) {
    final r = reservation;
    // 잘 읽혔는데 운영자 확인만 기다리는 경우 (서버: 어르신이 올린 예약은 운영자가 확인하고 확정)
    final onlyWaiting = r.needsCheck && r.checkReasons.every((x) => x.startsWith('어르신이 올린 예약'));
    if (onlyWaiting) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.navyTint,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.check_circle, color: AppColors.navy, size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '잘 읽었어요.\n직원이 확인하고 차 시간을 알려 드릴게요.',
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w800, height: 1.4),
              ),
            ),
          ],
        ),
      );
    }
    if (r.needsCheck) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.yellowTint,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info, color: AppColors.amber, size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '잘 안 보이는 글자가 있어요.\n직원이 한 번 더 확인할게요.',
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w800, height: 1.4),
              ),
            ),
          ],
        ),
      );
    }
    return Row(
      children: [
        const Icon(Icons.check_circle, color: AppColors.navy, size: 28),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${r.docType}${josa(r.docType, '을', '를')} 잘 읽었어요. 맞나요?',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String value;
  final Color iconColor;
  final Color iconBackground;
  final Color valueColor;
  final String sub; // 값 아래 작은 줄 (진료과 등)

  const _InfoRow({
    required this.icon,
    this.label,
    required this.value,
    this.sub = '',
    this.iconColor = AppColors.navy,
    this.iconBackground = AppColors.navyTint,
    this.valueColor = AppColors.ink,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration:
                BoxDecoration(color: iconBackground, shape: BoxShape.circle),
            child: Icon(icon, color: iconColor, size: 26),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (label != null)
                  Text(
                    label!,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: AppColors.sub,
                    ),
                  ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                    height: 1.35,
                  ),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
