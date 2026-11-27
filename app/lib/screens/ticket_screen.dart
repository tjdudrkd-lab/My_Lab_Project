import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 4 내 탑승권 (파란 배경)
/// A의 make_ticket_pdf()가 완성되면 "PDF로 저장" 버튼을 붙일 자리
class TicketScreen extends StatelessWidget {
  final Trip trip;

  const TicketScreen({super.key, required this.trip});

  @override
  Widget build(BuildContext context) {
    final r = trip.reservation;
    final notices = [
      ...r.prep,
      if (r.needCompanion) '보호자와 함께 오세요',
    ];
    return AppPage(
      background: AppColors.navy,
      backdrop: [
        Positioned(
          left: -140,
          bottom: -80,
          child: Container(
            width: 400,
            height: 400,
            decoration: BoxDecoration(
              color: AppColors.navySoft.withAlpha(90),
              shape: BoxShape.circle,
            ),
          ),
        ),
      ],
      top: const AppTopBar(title: '내 탑승권', onDark: true, centerTitle: true),
      children: [
        _Ticket(trip: trip),
        if (notices.isNotEmpty) ...[
          const SizedBox(height: 14),
          SoftCard(
            borderColor: null,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.yellow,
                    shape: BoxShape.circle,
                  ),
                  child: const Text(
                    '!',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    notices.join(',\n'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
      bottom: PillButton(
        label: '소리로 들려주세요',
        icon: Icons.volume_up_outlined,
        background: AppColors.night,
        foreground: AppColors.yellow,
        height: 64,
        fontSize: 20,
        onPressed: () => showNote(context, '소리 안내는 준비 중이에요.'),
      ),
    );
  }
}

class _Ticket extends StatelessWidget {
  final Trip trip;

  const _Ticket({required this.trip});

  @override
  Widget build(BuildContext context) {
    final r = trip.reservation;
    const small = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppColors.ink,
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: AppColors.yellow,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('한걸음 셔틀', style: small),
                    Text(
                      trip.vehicleId.isEmpty ? '배정 중' : vehicleLabel(trip.vehicleId),
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
                const Spacer(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('타는 분', style: small),
                    Text(
                      '${trip.elderName} 님',
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatShortDate(r.date)} 타는 시간',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.sub,
                  ),
                ),
                Text(
                  formatHm(trip.pickupTime),
                  style: const TextStyle(
                    fontSize: 76,
                    fontWeight: FontWeight.w900,
                    color: AppColors.navy,
                    height: 1.1,
                    letterSpacing: -2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  trip.pickupPoint,
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
          const _Perforation(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Row(
              children: [
                Expanded(
                  child: _Fact(
                    label: '병원 도착',
                    value: formatHm(trip.hospitalArriveTime),
                  ),
                ),
                Expanded(child: _Fact(label: '진료', value: formatHm(r.time))),
                Expanded(
                  child: _Fact(
                    label: '돌아오는 차',
                    value: trip.hasReturn
                        ? '${formatHm(trip.returnTime)}쯤'
                        : '진료 후',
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

/// 표를 뜯는 점선 + 양옆 반원 홈 (반원은 카드 모서리에서 잘려 보임)
class _Perforation extends StatelessWidget {
  const _Perforation();

  Widget _notch() => Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
          color: AppColors.navy,
          shape: BoxShape.circle,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            left: 22,
            right: 22,
            child: LayoutBuilder(
              builder: (context, c) {
                final count = (c.maxWidth / 10).floor();
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(
                    count,
                    (_) => Container(width: 5, height: 2, color: AppColors.line),
                  ),
                );
              },
            ),
          ),
          Positioned(left: -14, top: 0, child: _notch()),
          Positioned(right: -14, top: 0, child: _notch()),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  final String label;
  final String value;

  const _Fact({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.sub,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w900,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
