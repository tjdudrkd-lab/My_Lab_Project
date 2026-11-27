import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 기사: 오늘 운행표 (시안 색과 모양에 맞춤)
class DriverScreen extends StatefulWidget {
  const DriverScreen({super.key});

  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  // 아직 로그인 연결 전이라 V1(1호차) 기사로 고정 (나중에 Session.user['vehicle'])
  static const _myVehicleId = 'V1';
  static const _today = '2026-11-20';

  final _repo = ReservationRepository();
  late final Future<Plan> _plan;

  // 지금 보고 있는 차량. 내 차가 아니면 조회만 가능
  String _selectedId = _myVehicleId;

  // 탑승 확인한 승객 이름 (내 차만). 나중에: 체크 시 보호자에게 탑승 알림(FCM) 보내기
  final Set<String> _boarded = {};

  @override
  void initState() {
    super.initState();
    _plan = _repo.getPlan(_today);
  }

  Vehicle? _findVehicle(Plan plan, String id) {
    for (final v in plan.vehicles) {
      if (v.id == id) return v;
    }
    return null;
  }

  void _toggleBoarded(String name) {
    setState(() {
      if (!_boarded.remove(name)) _boarded.add(name);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Plan>(
      future: _plan,
      builder: (context, snap) {
        final List<Widget> body;
        if (snap.connectionState != ConnectionState.done) {
          body = const [CenterMessage()];
        } else if (snap.hasError || snap.data == null) {
          body = const [CenterMessage(text: '운행표를 불러오지 못했어요')];
        } else {
          body = _schedule(snap.data!);
        }
        return AppPage(top: const AppTopBar(title: '오늘 운행표'), children: body);
      },
    );
  }

  /// 맨 위 호차 고르기 + 고른 차량의 운행표
  List<Widget> _schedule(Plan plan) {
    final vehicle = _findVehicle(plan, _selectedId);
    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final v in plan.vehicles)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChipButton(
                  label: v.id == _myVehicleId
                      ? '${vehicleLabel(v.id)} · 내 차'
                      : vehicleLabel(v.id),
                  selected: v.id == _selectedId,
                  onTap: () => setState(() => _selectedId = v.id),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (vehicle == null)
        const CenterMessage(text: '오늘 배정된 운행이 없어요')
      else
        ..._vehicleSchedule(plan, vehicle, vehicle.id == _myVehicleId),
    ];
  }

  List<Widget> _vehicleSchedule(Plan plan, Vehicle vehicle, bool isMine) {
    return [
      // 맨 위 파란 카드: 차량, 병원, 요약
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.navy,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    formatShortDate(plan.date),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (!isMine)
                  const Tag(
                    text: '조회만 가능',
                    background: Colors.white,
                    foreground: AppColors.navy,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              vehicleLabel(vehicle.id),
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: Colors.white,
                height: 1.1,
              ),
            ),
            Text(
              vehicle.hospital,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _HeaderStat(
                    label: '출발',
                    value: formatHm(vehicle.departTime),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: isMine
                      ? _HeaderStat(
                          label: '탑승 확인',
                          value:
                              '${_boarded.length}/${vehicle.passengerCount}',
                        )
                      : _HeaderStat(
                          label: '승객',
                          value: '${vehicle.passengerCount}명',
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _HeaderStat(
                    label: '동행 필요',
                    value: '${vehicle.companionCount}명',
                    highlight: vehicle.companionCount > 0,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      if (!plan.isApproved) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.yellowTint,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Row(
            children: [
              Icon(Icons.info, color: AppColors.amber),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '운영자 승인 전이에요. 시간이 바뀔 수 있어요.',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 24),
      _SectionTitle(
        text: '가는 편',
        hint: isMine ? '승객을 누르면 탑승 확인' : '다른 호차는 조회만 가능해요',
      ),
      for (final stop in vehicle.stops) ...[
        _StopCard(
          stop: stop,
          boarded: isMine ? _boarded : const <String>{},
          onToggle: isMine ? _toggleBoarded : null,
        ),
        const SizedBox(height: 10),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Row(
          children: [
            const Icon(Icons.local_hospital, color: AppColors.navy),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${formatHm(vehicle.arriveTime)} 병원 도착 예정',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 28),
      const _SectionTitle(text: '오는 편'),
      for (final trip in vehicle.returnTrips) ...[
        _ReturnCard(trip: trip),
        const SizedBox(height: 10),
      ],
    ];
  }
}

class _HeaderStat extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _HeaderStat({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? AppColors.yellow : AppColors.navySoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: highlight ? AppColors.ink : Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: highlight ? AppColors.ink : Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final String? hint;

  const _SectionTitle({required this.text, this.hint});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            text,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          if (hint != null) ...[
            const SizedBox(width: 8),
            Text(hint!,
                style: const TextStyle(fontSize: 13, color: AppColors.sub)),
          ],
        ],
      ),
    );
  }
}

/// 승차 거점 한 곳: 순서, 시각, 장소, 그곳에서 타는 승객
class _StopCard extends StatelessWidget {
  final Stop stop;
  final Set<String> boarded;
  final void Function(String name)? onToggle; // null이면 조회만

  const _StopCard({
    required this.stop,
    required this.boarded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: AppColors.navy,
                child: Text(
                  '${stop.order}',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                formatHm(stop.pickupTime),
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  stop.pickupPoint,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.sub,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final p in stop.passengers)
            _PassengerRow(
              passenger: p,
              boarded: boarded.contains(p.name),
              onTap: onToggle == null ? null : () => onToggle!(p.name),
            ),
        ],
      ),
    );
  }
}

class _PassengerRow extends StatelessWidget {
  final Passenger passenger;
  final bool boarded;
  final VoidCallback? onTap; // null이면 조회만

  const _PassengerRow({
    required this.passenger,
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
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              onTap == null
                  ? Icons.person_outline
                  : (boarded ? Icons.check_circle : Icons.radio_button_unchecked),
              size: 30,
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
                      Text(
                        p.name,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        '진료 ${formatHm(p.appointmentTime)}',
                        style: const TextStyle(
                            fontSize: 13, color: AppColors.sub),
                      ),
                    ],
                  ),
                  if (p.note.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Tag(
                      text: p.note,
                      background: AppColors.yellowTint,
                      foreground: AppColors.amber,
                    ),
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

/// 오는 편 회차: 병원 출발 시각과 태울 승객
class _ReturnCard extends StatelessWidget {
  final ReturnTrip trip;

  const _ReturnCard({required this.trip});

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: AppColors.yellowTint,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.home, color: AppColors.ink, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${trip.round}회차 · ${formatHm(trip.departTime)} 병원 출발',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(trip.passengers.join(', '),
                    style: const TextStyle(fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
