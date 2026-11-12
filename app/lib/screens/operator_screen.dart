import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../models/plan.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/stat_box.dart';

class OperatorScreen extends StatefulWidget {
  const OperatorScreen({super.key});

  @override
  State<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends State<OperatorScreen> {
  static const _today = '2026-11-20';
  final _repo = ReservationRepository();

  Plan? _plan;
  List<Reservation>? _checks;
  bool _approved = false;
  bool _approving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final plan = await _repo.getPlan(_today);
      final checks = await _repo.getCheckReservations();
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _approved = plan.isApproved;
        _checks = checks;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '불러오지 못했어요. 다시 열어 주세요.');
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message, style: const TextStyle(fontSize: 16))),
    );
  }

  Future<void> _approve() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('운행 계획을 승인할까요?'),
        content: const Text('승인하면 기사와 보호자에게 일정이 안내돼요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('승인'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _approving = true);
    await _repo.approvePlan(_today);
    if (!mounted) return;
    setState(() {
      _approving = false;
      _approved = true;
    });
    _say('승인했어요. 기사·보호자 안내 발송은 준비 중이에요.');
  }

  Future<void> _confirm(Reservation r) async {
    await _repo.confirmReservation(r);
    if (!mounted) return;
    setState(() => _checks?.remove(r));
    _say('${r.hospital} 예약을 확정했어요.');
  }

  @override
  Widget build(BuildContext context) {
    final checkCount = _checks?.length ?? 0;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('운영자'),
          bottom: TabBar(
            labelColor: AppColors.slate,
            indicatorColor: AppColors.slate,
            labelStyle:
                const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            tabs: [
              const Tab(text: '운행 계획'),
              Tab(text: checkCount > 0 ? '확인 필요 $checkCount' : '확인 필요'),
            ],
          ),
        ),
        body: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return Center(child: Text(_error!, style: const TextStyle(fontSize: 16)));
    }
    final plan = _plan;
    final checks = _checks;
    if (plan == null || checks == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return TabBarView(
      children: [
        _buildPlanTab(plan),
        _buildChecksTab(checks),
      ],
    );
  }

  Widget _buildPlanTab(Plan plan) {
    final passengers =
        plan.vehicles.fold<int>(0, (sum, v) => sum + v.passengerCount);
    final companions =
        plan.vehicles.fold<int>(0, (sum, v) => sum + v.companionCount);

    return _Constrained(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${formatShortDate(plan.date)} 운행 계획',
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              _StatusChip(approved: _approved),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                  child: StatBox(
                      label: '차량', value: '${plan.vehicles.length}대')),
              const SizedBox(width: 8),
              Expanded(child: StatBox(label: '승객', value: '$passengers명')),
              const SizedBox(width: 8),
              Expanded(
                child: StatBox(
                  label: '동행 필요',
                  value: '$companions명',
                  highlight: companions > 0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          for (final v in plan.vehicles) _VehicleCard(vehicle: v),
          const SizedBox(height: 8),
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.pine,
                textStyle:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              ),
              icon: Icon(_approved ? Icons.check_circle : Icons.check),
              label: Text(_approved ? '승인 완료' : '운행 계획 승인'),
              onPressed: (_approved || _approving) ? null : _approve,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChecksTab(List<Reservation> checks) {
    if (checks.isEmpty) {
      return const Center(
        child: Text('확인할 예약이 없어요',
            style: TextStyle(fontSize: 17, color: AppColors.slate)),
      );
    }
    return _Constrained(
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: checks.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) {
          if (i == 0) {
            return const Text(
              '판독 신뢰도가 낮은 예약이에요. 원본 서류와 비교해 확정해 주세요.',
              style: TextStyle(fontSize: 15, color: AppColors.slate),
            );
          }
          final r = checks[i - 1];
          return _CheckCard(
            reservation: r,
            onConfirm: () => _confirm(r),
            onEdit: () => _say('수정 기능은 준비 중이에요.'),
          );
        },
      ),
    );
  }
}

class _Constrained extends StatelessWidget {
  final Widget child;

  const _Constrained({required this.child});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: child,
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final bool approved;

  const _StatusChip({required this.approved});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: approved ? const Color(0xFFE3F0EB) : AppColors.noticeBg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        approved ? '승인됨' : '승인 전',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: approved ? AppColors.pine : AppColors.busAmber,
        ),
      ),
    );
  }
}

/// 차량 한 대 요약: 병원, 출발·도착, 가는 편 거점별 승객, 오는 편 회차
class _VehicleCard extends StatelessWidget {
  final Vehicle vehicle;

  const _VehicleCard({required this.vehicle});

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    const lineStyle = TextStyle(fontSize: 15, height: 1.5);
    const labelStyle = TextStyle(
        fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.slate);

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
              Text(v.id,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(v.hospital,
                    style: const TextStyle(
                        fontSize: 16, color: AppColors.slate)),
              ),
              Text('승객 ${v.passengerCount}명',
                  style: const TextStyle(fontSize: 14)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${formatTime(v.departTime)} 출발 → ${formatTime(v.arriveTime)} 도착',
            style: const TextStyle(fontSize: 15, color: AppColors.ink),
          ),
          const Divider(height: 24),
          const Text('가는 편', style: labelStyle),
          const SizedBox(height: 4),
          for (final s in v.stops)
            Text(
              '${s.order}. ${formatTime(s.pickupTime)} ${s.pickupPoint} — '
              '${s.passengers.map((p) => p.needCompanion ? '${p.name}(동행)' : p.name).join(', ')}',
              style: lineStyle,
            ),
          const SizedBox(height: 10),
          const Text('오는 편', style: labelStyle),
          const SizedBox(height: 4),
          for (final t in v.returnTrips)
            Text(
              '${t.round}회차 ${formatTime(t.departTime)} — ${t.passengers.join(', ')}',
              style: lineStyle,
            ),
        ],
      ),
    );
  }
}

/// 확인 필요 예약 카드: 판독 내용과 신뢰도, 확정/수정 버튼
class _CheckCard extends StatelessWidget {
  final Reservation reservation;
  final VoidCallback onConfirm;
  final VoidCallback onEdit;

  const _CheckCard({
    required this.reservation,
    required this.onConfirm,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final r = reservation;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.busAmber),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(r.hospital,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.noticeBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '신뢰도 ${(r.confidence * 100).round()}%',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.busAmber,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${formatShortDate(r.date)} ${formatTime(r.time)} · ${r.docType}',
            style: const TextStyle(fontSize: 15),
          ),
          if (r.needCompanion)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text('보호자 동행 필요', style: TextStyle(fontSize: 15)),
            ),
          if (r.prep.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('준비: ${r.prep.join(', ')}',
                  style: const TextStyle(fontSize: 15)),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton(
                onPressed: onEdit,
                child: const Text('수정'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.pine),
                  onPressed: onConfirm,
                  child: const Text('맞아요, 확정'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
