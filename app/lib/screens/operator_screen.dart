import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../data/stops.dart';
import '../models/plan.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/stat_box.dart';
import 'reservation_edit_screen.dart';

/// 운영자: 운행 계획 승인 + 확인 필요 예약 (시안 색과 모양에 맞춤)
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
  int _tab = 0; // 0: 운행 계획, 1: 확인 필요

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
    showNote(context, '승인했어요. 기사·보호자 안내 발송은 준비 중이에요.');
  }

  Future<void> _confirm(Reservation r) async {
    await _repo.confirmReservation(r);
    if (!mounted) return;
    setState(() => _checks?.remove(r));
    showNote(context, '${formatShortDate(r.date)} 예약을 확정했어요.');
  }

  /// 수정 화면에서 고친 뒤 저장하면 확정 처리
  Future<void> _edit(Reservation r) async {
    final edited = await Navigator.push<Reservation>(
      context,
      MaterialPageRoute(builder: (_) => ReservationEditScreen(reservation: r)),
    );
    if (edited == null || !mounted) return;
    await _repo.updateReservation(edited);
    if (!mounted) return;
    setState(() => _checks?.remove(r));
    showNote(context, '고친 내용으로 확정했어요.');
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final checks = _checks;
    final checkCount = checks?.length ?? 0;

    final List<Widget> body;
    if (_error != null) {
      body = [CenterMessage(text: _error)];
    } else if (plan == null || checks == null) {
      body = const [CenterMessage()];
    } else {
      body = _tab == 0 ? _planTab(plan) : _checksTab(checks);
    }

    return AppPage(
      top: AppTopBar(title: '운영자'),
      children: [
        Row(
          children: [
            ChoiceChipButton(
              label: '운행 계획',
              selected: _tab == 0,
              onTap: () => setState(() => _tab = 0),
            ),
            const SizedBox(width: 8),
            ChoiceChipButton(
              label: checkCount > 0 ? '확인 필요 $checkCount' : '확인 필요',
              selected: _tab == 1,
              onTap: () => setState(() => _tab = 1),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...body,
      ],
      bottom: (_tab == 0 && plan != null)
          ? PillButton(
              label: _approved ? '승인 완료' : '운행 계획 승인',
              icon: _approved ? Icons.check_circle : Icons.check,
              height: 60,
              fontSize: 19,
              onPressed: (_approved || _approving) ? null : _approve,
            )
          : null,
    );
  }

  List<Widget> _planTab(Plan plan) {
    final passengers =
        plan.vehicles.fold<int>(0, (sum, v) => sum + v.passengerCount);
    final companions =
        plan.vehicles.fold<int>(0, (sum, v) => sum + v.companionCount);
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              '${formatShortDate(plan.date)} 운행 계획',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
          ),
          Tag(
            text: _approved ? '승인됨' : '승인 전',
            background: _approved ? AppColors.navyTint : AppColors.yellowTint,
            foreground: _approved ? AppColors.navy : AppColors.amber,
          ),
        ],
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
              child: StatBox(
                  label: '차량',
                  value: '${plan.vehicles.length}대 + 예비 ${spareVehicles.length}')),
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
      for (final v in plan.vehicles) ...[
        _VehicleCard(vehicle: v),
        const SizedBox(height: 12),
      ],
    ];
  }

  List<Widget> _checksTab(List<Reservation> checks) {
    if (checks.isEmpty) {
      return const [CenterMessage(text: '확인할 예약이 없어요')];
    }
    return [
      const Text(
        '판독 신뢰도가 낮은 예약이에요. 원본 서류와 비교해 확정해 주세요.',
        style: TextStyle(fontSize: 14, color: AppColors.sub),
      ),
      const SizedBox(height: 12),
      for (final r in checks) ...[
        _CheckCard(
          reservation: r,
          onConfirm: () => _confirm(r),
          onEdit: () => _edit(r),
        ),
        const SizedBox(height: 12),
      ],
    ];
  }
}

/// 차량 한 대 요약: 출발·도착, 가는 편 거점별 승객, 오는 편 회차
class _VehicleCard extends StatelessWidget {
  final Vehicle vehicle;

  const _VehicleCard({required this.vehicle});

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    const lineStyle = TextStyle(fontSize: 15, height: 1.6);
    const labelStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w800,
      color: AppColors.sub,
    );
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tag(
                text: vehicleLabel(v.id),
                background: AppColors.navy,
                foreground: Colors.white,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${formatHm(v.departTime)} 출발 → ${formatHm(v.arriveTime)} 도착',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              Text('${v.passengerCount}명',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
            ],
          ),
          const Divider(height: 24, color: AppColors.line),
          const Text('가는 편', style: labelStyle),
          const SizedBox(height: 4),
          for (final s in v.stops)
            Text(
              '${s.order}. ${formatHm(s.pickupTime)} ${s.pickupPoint} — '
              '${s.passengers.map((p) => p.needCompanion ? '${p.name}(동행)' : p.name).join(', ')}',
              style: lineStyle,
            ),
          const SizedBox(height: 10),
          const Text('오는 편', style: labelStyle),
          const SizedBox(height: 4),
          for (final t in v.returnTrips)
            Text(
              '${t.round}회차 ${formatHm(t.departTime)} — ${t.passengers.join(', ')}',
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
    return SoftCard(
      borderColor: AppColors.yellow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${formatShortDate(r.date)} ${formatClock(r.time)}',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900),
                ),
              ),
              Tag(
                text: '신뢰도 ${(r.confidence * 100).round()}%',
                background: AppColors.yellowTint,
                foreground: AppColors.amber,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (r.patientName.isNotEmpty) r.patientName,
              r.department.isNotEmpty ? r.department : r.docType,
            ].join(' · '),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          if (r.needCompanion)
            const Text('보호자 동행 필요', style: TextStyle(fontSize: 15)),
          if (r.prep.isNotEmpty)
            Text('준비: ${r.prep.join(', ')}',
                style: const TextStyle(fontSize: 15)),
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox(
                width: 90,
                child: PillButton(
                  label: '수정',
                  background: Colors.white,
                  foreground: AppColors.ink,
                  borderColor: AppColors.line,
                  height: 48,
                  fontSize: 15,
                  onPressed: onEdit,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PillButton(
                  label: '맞아요, 확정',
                  height: 48,
                  fontSize: 15,
                  onPressed: onConfirm,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
