import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 기사: 오늘 운행표. 내 차의 운행(가는 편·귀가 편)을 시간 순서대로.
/// 다른 호차는 조회만 가능.
class DriverScreen extends StatefulWidget {
  const DriverScreen({super.key});

  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  final _repo = ReservationRepository();
  late final String _myVehicleId = _repo.myVehicleId;
  late String _selectedId = _myVehicleId;
  late Future<Plan?> _plan;
  String _date = '';

  // 탑승 확인 (내 차만). "운행id|예약번호". 서버: trip_logs에 저장 + 보호자 탑승 알림
  final Set<String> _boarded = {};
  final Set<String> _saving = {}; // 서버에 보내는 중인 승객 (연속 누름 방지)

  @override
  void initState() {
    super.initState();
    _plan = _load();
  }

  Future<Plan?> _load() async {
    _date = await _repo.pickServiceDate();
    final plan = await _repo.getPlan(_date);
    if (plan != null) {
      try {
        _boarded.addAll(await _repo.getBoarded(_date));
      } catch (_) {
        // 기록을 못 불러와도 운행표는 보여줌
      }
    }
    return plan;
  }

  /// 누르면 바로 표시하고 서버에 저장. 실패하면 되돌리고 알려 줌
  Future<void> _toggle(String key) async {
    if (_saving.contains(key)) return;
    final on = !_boarded.contains(key);
    final parts = key.split('|');
    setState(() {
      on ? _boarded.add(key) : _boarded.remove(key);
      _saving.add(key);
    });
    try {
      await _repo.setBoarded(_date, parts[0], parts[1], on);
    } catch (e) {
      if (mounted) {
        setState(() => on ? _boarded.remove(key) : _boarded.add(key));
        showNote(context,
            e is ApiException ? e.message : '탑승 확인을 저장하지 못했어요. 다시 눌러 주세요.');
      }
    } finally {
      if (mounted) setState(() => _saving.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Plan?>(
      future: _plan,
      builder: (context, snap) {
        final List<Widget> body;
        if (snap.connectionState != ConnectionState.done) {
          body = const [CenterMessage()];
        } else if (snap.hasError) {
          final e = snap.error;
          body = [
            CenterMessage(
                text: e is ApiException ? e.message : '운행표를 불러오지 못했어요'),
          ];
        } else if (snap.data == null) {
          body = [
            CenterMessage(
                text: '${formatShortDate(_date)} 운행 계획이 아직 없어요\n운영자가 만들면 여기 보여요'),
          ];
        } else {
          body = _schedule(snap.data!);
        }
        return AppPage(top: const AppTopBar(title: '오늘 운행표'), children: body);
      },
    );
  }

  List<Widget> _schedule(Plan plan) {
    final vehicles = plan.vehicles;
    if (vehicles.isEmpty) {
      return const [CenterMessage(text: '이 날은 배차된 운행이 없어요')];
    }
    Vehicle? vehicle;
    for (final v in vehicles) {
      if (v.id == _selectedId) vehicle = v;
    }
    final isMine = _selectedId == _myVehicleId;
    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final v in vehicles)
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
        CenterMessage(text: '${vehicleLabel(_selectedId)}는 이 날 운행이 없어요')
      else ...[
        _header(plan, vehicle, isMine),
        if (!plan.isApproved) ...[
          const SizedBox(height: 12),
          const _Notice(text: '운영자 승인 전이에요. 시간이 바뀔 수 있어요.'),
        ],
        const SizedBox(height: 20),
        if (isMine)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text('승객을 누르면 탑승 확인',
                style: TextStyle(fontSize: 13, color: AppColors.sub)),
          ),
        for (final leg in vehicle.legs) ...[
          _LegCard(
            leg: leg,
            boarded: _boarded,
            onToggle: isMine ? _toggle : null,
          ),
          const SizedBox(height: 12),
        ],
      ],
    ];
  }

  Widget _header(Plan plan, Vehicle vehicle, bool isMine) {
    final total = vehicle.passengerCount;
    final checked =
        _boarded.where((k) => vehicle.legs.any((l) => k.startsWith('${l.tripId}|'))).length;
    return Container(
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
            '오늘 운행 ${vehicle.legs.length}번',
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
                    label: '첫 출발', value: formatHm(vehicle.firstDepart)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: isMine
                    ? _HeaderStat(label: '탑승 확인', value: '$checked/$total')
                    : _HeaderStat(label: '승객', value: '$total명'),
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
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;

  const _Notice({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.yellowTint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.info, color: AppColors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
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

/// 운행 1건 카드. 가는 편: 거점마다 타는 사람 → 병원 도착 / 귀가 편: 병원 출발 → 거점마다 내리는 사람
class _LegCard extends StatelessWidget {
  final Leg leg;
  final Set<String> boarded;
  final void Function(String key)? onToggle; // null이면 조회만

  const _LegCard({
    required this.leg,
    required this.boarded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final out = leg.isOutbound;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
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
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  leg.routeName,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.sub,
                  ),
                ),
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
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                formatHm(stop.time),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  outbound ? '${stop.name} 승차' : '${stop.name} 하차',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.sub,
                  ),
                ),
              ),
            ],
          ),
          for (final p in stop.passengers)
            _PassengerRow(
              passenger: p,
              outbound: outbound,
              boarded: boarded.contains('$tripId|${p.reservationId}'),
              onTap: onToggle == null
                  ? null
                  : () => onToggle!('$tripId|${p.reservationId}'),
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
              onTap == null
                  ? Icons.person_outline
                  : (boarded ? Icons.check_circle : Icons.radio_button_unchecked),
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
                      Text(
                        p.displayName,
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w900),
                      ),
                      Text(
                        '진료 ${formatHm(p.appointmentTime)}',
                        style:
                            const TextStyle(fontSize: 13, color: AppColors.sub),
                      ),
                      if (!outbound && !p.confirmed)
                        const Text(
                          '진료 끝 전 · 예상',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.amber),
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
