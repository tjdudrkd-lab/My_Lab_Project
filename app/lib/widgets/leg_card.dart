import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/stops.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import 'common.dart';
import 'keep_words_text.dart';

/// 운행 1건 카드 (기사 운행 일정 · 운영자 운행 일정 보기에서 같이 씀). DESIGN_v2 P5 흰 카드.
/// 가는 편: 거점마다 타는 사람 → 병원 도착 / 귀가 편: 병원 정문 승차 → 거점마다 내리는 사람
/// 위 줄: [가는 편][승인 전]          [길안내]
/// 승객 줄: "김영감 어르신 · 진료 10:30 [동행 필요]"            [체크 칸]
class LegCard extends StatelessWidget {
  final Leg leg;
  final bool approved; // 운영자 승인된 운행인지 (운행별 선택 승인)
  final Set<String> boarded; // 탑승 확인된 "운행id|예약번호"
  final void Function(String key)? onToggle; // null이면 체크 칸은 보기만
  final VoidCallback? onRoute; // 길안내 지도. null이면 버튼 없음
  final bool showChecks; // 체크 칸 보이기 (탑승 기록이 없는 미리보기면 false)

  const LegCard({
    super.key,
    required this.leg,
    required this.approved,
    this.boarded = const {},
    this.onToggle,
    this.onRoute,
    this.showChecks = true,
  });

  @override
  Widget build(BuildContext context) {
    final out = leg.isOutbound;
    final guessed = !out && leg.stops.any((s) => s.passengers.any((p) => !p.confirmed));
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
      borderColor: guessed ? AppColors.yellow : AppColors.line,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Row(
              children: [
                Tag(
                  text: out ? '가는 편' : '귀가 편',
                  background: out ? AppColors.navy : AppColors.yellow,
                  foreground: out ? Colors.white : AppColors.ink,
                ),
                if (!approved) ...[
                  const SizedBox(width: 6),
                  const Tag.warn('승인 전'),
                ],
                const Spacer(),
                if (onRoute != null)
                  TextButton.icon(
                    onPressed: onRoute,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.navy,
                      backgroundColor: AppColors.navyTint,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      minimumSize: const Size(0, 36),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.route, size: 18),
                    label: const Text('길안내', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              out
                  ? '${formatHm(leg.departTime)} 출발 → ${formatHm(leg.arriveTime)} 병원 도착'
                  : '${formatHm(leg.departTime)} 병원 정문 출발',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
          if (leg.routeName.isNotEmpty)
            Text(leg.routeName, style: const TextStyle(fontSize: 13, color: AppColors.sub)),
          // 귀가 편 예상 시간: 눈에 띄게 (진료가 끝나야 확정)
          if (guessed) ...[
            const SizedBox(height: 10),
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: NoticeLine(
                '아직 예상 시간이에요 · 진료가 끝난 어르신이 영수증을 찍으면 확정돼요',
                tone: Tone.warn,
                icon: Icons.schedule,
              ),
            ),
          ],
          const Padding(
            padding: EdgeInsets.only(right: 8),
            child: Divider(height: 22),
          ),
          // 귀가 편: 병원 정문에서 타는 줄
          if (!out)
            _PlaceRow(
              icon: Icons.local_hospital,
              text: '${formatHm(leg.departTime)} ${hospital.name} 정문 승차',
            ),
          for (var i = 0; i < leg.stops.length; i++)
            _StopBlock(
              order: i + 1,
              stop: leg.stops[i],
              outbound: out,
              tripId: leg.tripId,
              boarded: boarded,
              onToggle: onToggle,
              showChecks: showChecks,
            ),
          if (out)
            _PlaceRow(
              icon: Icons.local_hospital,
              text: '${formatHm(leg.arriveTime)} ${hospital.name} 정문 도착',
            ),
        ],
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _PlaceRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6, right: 8),
      child: Row(
        children: [
          Icon(icon, color: AppColors.navy, size: 26),
          const SizedBox(width: 8),
          Expanded(
            child: KeepWordsText(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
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
  final bool showChecks;

  const _StopBlock({
    required this.order,
    required this.stop,
    required this.outbound,
    required this.tripId,
    required this.boarded,
    required this.onToggle,
    required this.showChecks,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: outbound ? AppColors.navy : AppColors.night,
                  child: Text(
                    '$order',
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(width: 10),
                Text(formatHm(stop.time), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    outbound ? '${stop.name} 승차' : '${stop.name} 하차',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.sub),
                  ),
                ),
              ],
            ),
          ),
          for (final p in stop.passengers)
            _PassengerRow(
              passenger: p,
              outbound: outbound,
              boarded: boarded.contains('$tripId|${p.reservationId}'),
              onTap: onToggle == null ? null : () => onToggle!('$tripId|${p.reservationId}'),
              showCheck: showChecks,
            ),
        ],
      ),
    );
  }
}

/// 승객 한 줄: 왼쪽 이름·진료·태그, 오른쪽 체크 칸 (켬 = 네이비 + 흰 체크)
class _PassengerRow extends StatelessWidget {
  final Passenger passenger;
  final bool outbound;
  final bool boarded;
  final VoidCallback? onTap; // null이면 보기만
  final bool showCheck;

  const _PassengerRow({
    required this.passenger,
    required this.outbound,
    required this.boarded,
    required this.onTap,
    required this.showCheck,
  });

  @override
  Widget build(BuildContext context) {
    final p = passenger;
    final name = p.name.isEmpty ? p.displayName : '${p.name} 어르신';
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(36, 0, 0, 0),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      Text('진료 ${formatHm(p.appointmentTime)}',
                          style: const TextStyle(fontSize: 13, color: AppColors.sub)),
                      if (p.needCompanion) const Tag.warn('동행 필요'),
                      if (!outbound && !p.confirmed) const Tag.warn('예상 · 진료 끝 전'),
                      if (!outbound && p.confirmed) const Tag.done('진료 끝'),
                    ],
                  ),
                  if (p.note.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(p.note,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.amber)),
                  ],
                ],
              ),
            ),
          ),
          if (showCheck)
            CheckBox30(value: boarded, onChanged: onTap == null ? null : (_) => onTap!())
          else
            const SizedBox(width: 8),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(12), child: row);
  }
}
