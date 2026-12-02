import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 운영자: 그날 일이 생겼을 때 운행 계획 다시 짜기 (서버 POST /plans/{date}/events → B replan).
/// - 진료 지연: 몇 분 늦어지는지 + 누가 (안 고르면 아직 "진료 끝" 안 한 전원)
/// - 추가 검사: 누가 + 무슨 검사 (검사마다 걸리는 시간은 B 설정)
/// - 결행: 운행 하나 취소 (가는 편이면 대체 이동, 귀가 편이면 다음 차로).
///   승인 안 한 운행은 고를 수 없음 (회색). 아직 정해진 운행이 아니라 결행할 게 없고,
///   잘못 고르면 승인 전 운행이 새로 생겨 기사 화면에 보이던 문제를 막음
/// 바뀐 사람에게는 서버가 변경 안내문을 새로 만듦. 다시 짰으면 true 를 돌려줌.
class OperatorEventScreen extends StatefulWidget {
  final Plan plan;

  const OperatorEventScreen({super.key, required this.plan});

  @override
  State<OperatorEventScreen> createState() => _OperatorEventScreenState();
}

class _OperatorEventScreenState extends State<OperatorEventScreen> {
  static const _kinds = ['진료지연', '추가검사', '결행'];
  static const _kindLabels = {'진료지연': '진료 지연', '추가검사': '추가 검사', '결행': '결행'};
  static const _minutes = [20, 30, 40, 60, 90];
  // dispatch/data/config.json 의 test_minutes 와 같은 이름
  static const _tests = ['채혈', '엑스레이', '심전도', '초음파', 'CT', 'MRI', '내시경', '기타'];

  final _repo = ReservationRepository();
  String _kind = '진료지연';
  int _delay = 30;
  String _test = 'CT';
  final Set<String> _picked = {}; // 진료 지연: 고른 예약 번호들
  String? _one; // 추가 검사: 고른 예약 번호
  String? _tripId; // 결행: 고른 운행
  bool _working = false;

  /// 그날 타는 사람 (가는 편 기준, 한 사람 한 번)
  late final List<Passenger> _riders = () {
    final seen = <String>{};
    return [
      for (final leg in widget.plan.legs.where((l) => l.isOutbound))
        for (final s in leg.stops)
          for (final p in s.passengers)
            if (seen.add(p.reservationId)) p,
    ];
  }();

  Map<String, dynamic>? _event() {
    switch (_kind) {
      case '진료지연':
        return {
          'type': '진료지연',
          'minutes': _delay,
          if (_picked.isNotEmpty) 'reservation_ids': _picked.toList(),
        };
      case '추가검사':
        return _one == null ? null : {'type': '추가검사', 'reservation_id': _one, 'test': _test};
      default:
        final legs = widget.plan.legs.where((l) => l.tripId == _tripId);
        if (legs.isEmpty || !widget.plan.isLegApproved(legs.first)) return null;
        return {'type': '결행', 'trip_id': _tripId};
    }
  }

  String _summary() {
    switch (_kind) {
      case '진료지연':
        final who = _picked.isEmpty ? '아직 진료 안 끝난 모든 분' : '${_picked.length}명';
        return '$who 진료가 $_delay분 늦어져요';
      case '추가검사':
        final p = _riders.where((r) => r.reservationId == _one);
        return p.isEmpty ? '검사 받는 분을 골라 주세요' : '${p.first.displayName} 님 $_test 검사 추가';
      default:
        final l = widget.plan.legs.where((l) => l.tripId == _tripId);
        return l.isEmpty ? '취소할 운행을 골라 주세요' : '${_legLabel(l.first)} 운행 취소';
    }
  }

  String _legLabel(Leg l) =>
      '${vehicleLabel(l.vehicle)} ${l.isOutbound ? '가는 편' : '귀가 편'} ${formatHm(l.departTime)}';

  Future<void> _submit() async {
    final event = _event();
    if (event == null || _working) {
      if (event == null) showNote(context, _summary());
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('계획을 다시 짤까요?'),
        content: Text('${_summary()}\n\n시간이 바뀐 분께는 변경 안내가 바로 보여요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('다시 짜기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _working = true);
    try {
      final msg = await _repo.applyEvent(widget.plan.date, event);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('다시 짰어요'),
          content: Text(msg, style: const TextStyle(fontSize: 15, height: 1.5)),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('확인')),
          ],
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showNote(
            context,
            e is UserMessage || e is ApiException
                ? e.toString()
                : '서버에 연결할 수 없어요. 백엔드가 켜져 있는지 확인해 주세요.');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      top: AppTopBar(title: '${formatShortDate(widget.plan.date)} 계획 다시 짜기'),
      children: [
        const Text('무슨 일이 생겼나요?',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final k in _kinds)
              ChoiceChipButton(
                label: _kindLabels[k]!,
                selected: _kind == k,
                onTap: () => setState(() => _kind = k),
              ),
          ],
        ),
        const SizedBox(height: 16),
        ..._form(),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.yellowTint,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(_summary(),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        ),
      ],
      bottom: PillButton(
        label: _working ? '다시 짜는 중…' : '계획 다시 짜기',
        icon: Icons.route,
        height: 60,
        fontSize: 19,
        onPressed: _working ? null : _submit,
      ),
    );
  }

  List<Widget> _form() {
    switch (_kind) {
      case '진료지연':
        return [
          _Section(
            title: '얼마나 늦어지나요',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in _minutes)
                  ChoiceChipButton(
                    label: '$m분',
                    selected: _delay == m,
                    onTap: () => setState(() => _delay = m),
                  ),
              ],
            ),
          ),
          _Section(
            title: '누가',
            hint: '안 고르면 아직 "진료 끝"을 안 보낸 모든 분',
            child: _riderList(
              selected: (id) => _picked.contains(id),
              onTap: (id) => setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id)),
            ),
          ),
        ];
      case '추가검사':
        return [
          _Section(
            title: '무슨 검사',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in _tests)
                  ChoiceChipButton(
                    label: t,
                    selected: _test == t,
                    onTap: () => setState(() => _test = t),
                  ),
              ],
            ),
          ),
          _Section(
            title: '누가',
            child: _riderList(
              selected: (id) => _one == id,
              onTap: (id) => setState(() => _one = id),
            ),
          ),
        ];
      default:
        final legs = widget.plan.legs;
        return [
          _Section(
            title: '취소할 운행',
            hint: '가는 편이면 대체 이동이 필요해요. 귀가 편이면 다음 차로 옮겨요.\n'
                '승인 전 운행(회색)은 결행할 수 없어요.',
            child: legs.isEmpty
                ? const Text('운행이 없어요', style: TextStyle(color: AppColors.sub))
                : Column(
                    children: [
                      for (final l in legs)
                        if (widget.plan.isLegApproved(l))
                          _PickRow(
                            title: _legLabel(l),
                            sub: '${l.routeName} · ${l.passengerCount}명',
                            selected: _tripId == l.tripId,
                            onTap: () => setState(() => _tripId = l.tripId),
                          )
                        else
                          _PickRow(
                            title: _legLabel(l),
                            sub: '승인 전',
                            selected: false,
                            onTap: null,
                          ),
                    ],
                  ),
          ),
        ];
    }
  }

  Widget _riderList({
    required bool Function(String id) selected,
    required void Function(String id) onTap,
  }) {
    if (_riders.isEmpty) {
      return const Text('배차된 승객이 없어요', style: TextStyle(color: AppColors.sub));
    }
    return Column(
      children: [
        for (final p in _riders)
          _PickRow(
            title: p.displayName,
            sub: '진료 ${formatHm(p.appointmentTime)}',
            selected: selected(p.reservationId),
            onTap: () => onTap(p.reservationId),
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget child;

  const _Section({required this.title, this.hint, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            if (hint != null)
              Text(hint!, style: const TextStyle(fontSize: 12, color: AppColors.sub)),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _PickRow extends StatelessWidget {
  final String title;
  final String sub;
  final bool selected;
  final VoidCallback? onTap; // null 이면 회색 (고를 수 없음)

  const _PickRow({
    required this.title,
    required this.sub,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          children: [
            Icon(
              off ? Icons.block : (selected ? Icons.check_circle : Icons.radio_button_unchecked),
              size: 26,
              color: selected ? AppColors.navy : AppColors.faint,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800, color: off ? AppColors.faint : AppColors.ink)),
            ),
            Text(sub, style: TextStyle(fontSize: 13, color: off ? AppColors.faint : AppColors.sub)),
          ],
        ),
      ),
    );
  }
}
