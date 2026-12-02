import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/stops.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import 'common.dart';

/// 운행 1건 카드 (기사 운행 일정 · 운영자 운행표 보기에서 같이 씀).
/// 가는 편: 거점마다 타는 사람 → 병원 도착 / 귀가 편: 병원 출발 → 거점마다 내리는 사람
/// 위 줄: [가는 편][승인 전]          [길안내] ← 누르면 정류장 순서대로 점선 길 지도
class LegCard extends StatelessWidget {
  final Leg leg;
  final bool approved; // 운영자 승인된 운행인지 (운행별 선택 승인)
  final Set<String> boarded; // 탑승 확인된 "운행id|예약번호"
  final void Function(String key)? onToggle; // null이면 조회만
  final VoidCallback? onRoute; // 길안내 지도. null이면 버튼 없음

  const LegCard({
    super.key,
    required this.leg,
    required this.approved,
    this.boarded = const {},
    this.onToggle,
    this.onRoute,
  });

  @override
  Widget build(BuildContext context) {
    final out = leg.isOutbound;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tag(
                text: out ? '가는 편' : '귀가 편',
                background: out ? AppColors.navy : AppColors.yellow,
                foreground: out ? Colors.white : AppColors.ink,
              ),
              if (!approved) ...[
                const SizedBox(width: 6),
                const Tag(text: '승인 전', background: AppColors.yellowTint, foreground: AppColors.amber),
              ],
              const Spacer(),
              if (onRoute != null)
                TextButton.icon(
                  onPressed: onRoute,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.navy,
                    backgroundColor: AppColors.navyTint,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    minimumSize: const Size(0, 38),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.route, size: 18),
                  label: const Text('길안내', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            out
                ? '${formatHm(leg.departTime)} 출발 → ${formatHm(leg.arriveTime)} 병원 도착'
                : '${formatHm(leg.departTime)} 병원 정문 출발',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
          ),
          if (leg.routeName.isNotEmpty)
            Text(leg.routeName,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.sub)),
          const Divider(height: 22, color: AppColors.line),
          for (var i = 0; i < leg.stops.length; i++)
            _StopBlock(
              order: i + 1,
              stop: leg.stops[i],
              outbound: out,
              tripId: leg.tripId,
              boarded: boarded,
              onToggle: onToggle,
            ),
          if (out)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: Row(
                children: [
                  const Icon(Icons.local_hospital, color: AppColors.navy, size: 26),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${formatHm(leg.arriveTime)} ${hospital.name} 정문 도착',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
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

class _StopBlock extends StatelessWidget {
  final int order;
  final Stop stop;
  final bool outbound;
  final String tripId;
  final Set<String> boarded;
  final void Function(String key)? onToggle;

  const _StopBlock({
    required this.order,
    required this.stop,
    required this.outbound,
    required this.tripId,
    required this.boarded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: outbound ? AppColors.navy : AppColors.night,
                child: Text(
                  '$order',
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 10),
              Text(formatHm(stop.time), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  outbound ? '${stop.name} 승차' : '${stop.name} 하차',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.sub),
                ),
              ),
            ],
          ),
          for (final p in stop.passengers)
            _PassengerRow(
              passenger: p,
              outbound: outbound,
              boarded: boarded.contains('$tripId|${p.reservationId}'),
              onTap: onToggle == null ? null : () => onToggle!('$tripId|${p.reservationId}'),
            ),
        ],
      ),
    );
  }
}

class _PassengerRow extends StatelessWidget {
  final Passenger passenger;
  final bool outbound;
  final bool boarded;
  final VoidCallback? onTap; // null이면 조회만

  const _PassengerRow({
    required this.passenger,
    required this.outbound,
    required this.boarded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = passenger;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(36, 6, 2, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              onTap == null ? Icons.person_outline : (boarded ? Icons.check_circle : Icons.radio_button_unchecked),
              size: 28,
              color: boarded ? AppColors.navy : AppColors.faint,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 8,
                    children: [
                      Text(p.displayName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      Text('진료 ${formatHm(p.appointmentTime)}',
                          style: const TextStyle(fontSize: 13, color: AppColors.sub)),
                      if (!outbound && !p.confirmed)
                        const Text(
                          '진료 끝 전 · 예상',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.amber),
                        ),
                    ],
                  ),
                  if (p.note.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Tag(text: p.note, background: AppColors.yellowTint, foreground: AppColors.amber),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
