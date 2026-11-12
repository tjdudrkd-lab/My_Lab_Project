import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../models/plan.dart';
import '../utils/format.dart';

class DriverScreen extends StatefulWidget {
  const DriverScreen({super.key});

  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  // 아직 로그인 기능이 없어서 1호차 기사로 고정 (나중에 로그인한 기사의 차량으로)
  static const _myVehicleId = '1호차';
  static const _today = '2026-11-20';

  final _repo = ReservationRepository();
  late final Future<Plan> _plan;

  // 탑승 확인한 승객 이름. 나중에: 체크 시 보호자에게 탑승 알림(FCM) 보내기
  final Set<String> _boarded = {};

  @override
  void initState() {
    super.initState();
    _plan = _repo.getPlan(_today);
  }

  Vehicle? _findMyVehicle(Plan plan) {
    for (final v in plan.vehicles) {
      if (v.id == _myVehicleId) return v;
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
    return Scaffold(
      appBar: AppBar(title: const Text('기사')),
      body: FutureBuilder<Plan>(
        future: _plan,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || snapshot.data == null) {
            return const Center(
              child: Text('운행표를 불러오지 못했어요.',
                  style: TextStyle(fontSize: 16)),
            );
          }
          final plan = snapshot.data!;
          final vehicle = _findMyVehicle(plan);
          if (vehicle == null) {
            return const Center(
              child: Text('오늘 배정된 운행이 없어요',
                  style: TextStyle(fontSize: 17, color: AppColors.slate)),
            );
          }
          return _buildSchedule(plan, vehicle);
        },
      ),
    );
  }

  Widget _buildSchedule(Plan plan, Vehicle vehicle) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              '${formatShortDate(plan.date)} 운행표',
              style: const TextStyle(fontSize: 15, color: AppColors.slate),
            ),
            const SizedBox(height: 2),
            Text(
              '${vehicle.id} · ${vehicle.hospital}',
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            if (!plan.isApproved) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.noticeBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: AppColors.busAmber),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '운영자 승인 전이에요. 시간이 바뀔 수 있어요.',
                        style: TextStyle(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),

            // 요약: 출발 / 탑승 확인 / 동행 필요
            Row(
              children: [
                Expanded(
                  child: _StatBox(
                    label: '출발',
                    value: formatTime(vehicle.departTime),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatBox(
                    label: '탑승 확인',
                    value: '${_boarded.length} / ${vehicle.passengerCount}명',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _StatBox(
                    label: '동행 필요',
                    value: '${vehicle.companionCount}명',
                    highlight: vehicle.companionCount > 0,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            const _SectionTitle(text: '가는 편', hint: '승객을 누르면 탑승 확인'),
            for (final stop in vehicle.stops)
              _StopCard(
                stop: stop,
                boarded: _boarded,
                onToggle: _toggleBoarded,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
              child: Row(
                children: [
                  const Icon(Icons.local_hospital, color: AppColors.pine),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${formatTime(vehicle.arriveTime)} ${vehicle.hospital} 도착 예정',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),

            const _SectionTitle(text: '오는 편'),
            for (final trip in vehicle.returnTrips) _ReturnCard(trip: trip),
          ],
        ),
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
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          if (hint != null) ...[
            const SizedBox(width: 8),
            Text(hint!,
                style: const TextStyle(fontSize: 13, color: AppColors.slate)),
          ],
        ],
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _StatBox({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: highlight ? AppColors.noticeBg : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFDDE3E0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 13, color: AppColors.slate)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: highlight ? AppColors.busAmber : AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// 승차 거점 한 곳: 순서 번호, 시각, 장소, 그곳에서 타는 승객들
class _StopCard extends StatelessWidget {
  final Stop stop;
  final Set<String> boarded;
  final void Function(String name) onToggle;

  const _StopCard({
    required this.stop,
    required this.boarded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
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
              CircleAvatar(
                radius: 16,
                backgroundColor: AppColors.busAmber,
                child: Text(
                  '${stop.order}',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formatTime(stop.pickupTime),
                      style: const TextStyle(
                          fontSize: 19, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      stop.pickupPoint,
                      style: const TextStyle(
                          fontSize: 16, color: AppColors.slate),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final p in stop.passengers)
            _PassengerRow(
              passenger: p,
              boarded: boarded.contains(p.name),
              onTap: () => onToggle(p.name),
            ),
        ],
      ),
    );
  }
}

class _PassengerRow extends StatelessWidget {
  final Passenger passenger;
  final bool boarded;
  final VoidCallback onTap;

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
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              boarded ? Icons.check_box : Icons.check_box_outline_blank,
              size: 28,
              color: boarded ? AppColors.pine : AppColors.slate,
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
                            fontSize: 18, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${formatTime(p.appointmentTime)} 진료',
                        style: const TextStyle(
                            fontSize: 14, color: AppColors.slate),
                      ),
                    ],
                  ),
                  if (p.note.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.noticeBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        p.note,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.busAmber,
                        ),
                      ),
                    ),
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
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDDE3E0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.home, color: AppColors.pine, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${trip.round}회차 · ${formatTime(trip.departTime)} 병원 출발',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  trip.passengers.join(', '),
                  style: const TextStyle(fontSize: 16),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
