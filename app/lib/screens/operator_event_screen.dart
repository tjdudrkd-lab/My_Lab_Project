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
/// 디자인: DESIGN_v2 4-9 (나눔 탭 · 분 알약 + 직접 입력 · 흰 카드 안 체크 칸 · 맨 아래 노란 버튼)
class OperatorEventScreen extends StatefulWidget {
  final Plan plan;

  const OperatorEventScreen({super.key, required this.plan});

  @override
  State<OperatorEventScreen> createState() => _OperatorEventScreenState();
}

class _OperatorEventScreenState extends State<OperatorEventScreen> {
  static const _kinds = ['진료지연', '추가검사', '결행'];
  static const _kindLabels = {'진료지연': '진료 지연', '추가검사': '추가 검사', '결행': '결행'};
  static const _minutes = [15, 30, 60, 90];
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

  /// "김영감 어르신" (이름을 모르면 "승객 1234")
  static String _who(Passenger p) => p.name.isEmpty ? p.displayName : '${p.name} 어르신';

  /// 늦어지는 시간 직접 입력 (5~300분)
  Future<void> _customDelay() async {
    final ctrl = TextEditingController(text: _minutes.contains(_delay) ? '' : '$_delay');
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('몇 분 늦어지나요?'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(hintText: '예) 45', suffixText: '분'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('확인')),
        ],
      ),
    );
    if (text == null || !mounted) return;
    final m = int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (m == null || m < 5 || m > 300) {
      showNote(context, '5분에서 300분 사이로 적어 주세요.');
      return;
    }
    setState(() => _delay = m);
  }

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
        final names = [for (final r in _riders) if (_picked.contains(r.reservationId)) _who(r)];
        final who = names.isEmpty
            ? '아직 진료 안 끝난 모든 분'
            : names.length <= 2
                ? names.join(', ')
                : '${names.first} 외 ${names.length - 1}명';
        return '$who 진료가 $_delay분 늦어져요';
      case '추가검사':
        final p = _riders.where((r) => r.reservationId == _one);
        return p.isEmpty ? '검사 받는 분을 골라 주세요' : '${_who(p.first)} $_test 검사 추가';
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
        content: Text('${_summary()}\n\n시간이 바뀐 분께만 변경 안내가 바로 가요.'),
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
          content: Text(msg),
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
    final kindIndex = _kinds.indexOf(_kind);
    return AppPage(
      top: AppTopBar(title: '계획 다시 짜기', trailing: DatePill(date: widget.plan.date)),
      children: [
        const Text('무슨 일이 생겼나요?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        SegmentedTabs(
          labels: [for (final k in _kinds) _kindLabels[k]!],
          selected: kindIndex < 0 ? 0 : kindIndex,
          onChanged: (i) => setState(() => _kind = _kinds[i]),
        ),
        const SizedBox(height: 18),
        ..._form(),
        const SizedBox(height: 4),
        NoticeLine('${_summary()} · 시간이 바뀐 분께만 변경 안내가 가요', tone: Tone.info),
      ],
      bottom: PillButton(
        label: _working ? '다시 짜는 중…' : '계획 다시 짜기',
        background: AppColors.yellow,
        foreground: AppColors.ink,
        onPressed: _working ? null : _submit,
      ),
    );
  }

  /// 작은 제목 15 w800 (+ 아래 설명 한 줄)
  Widget _title(String text, [String? hint]) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            if (hint != null) Text(hint, style: const TextStyle(fontSize: 12, height: 1.45, color: AppColors.sub)),
          ],
        ),
      );

  List<Widget> _form() {
    switch (_kind) {
      case '진료지연':
        final custom = !_minutes.contains(_delay);
        return [
          _title('얼마나 늦어지나요'),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in _minutes)
                ChoiceChipButton(
                  label: '$m분',
                  selected: _delay == m,
                  onTap: () => setState(() => _delay = m),
                ),
              ChoiceChipButton(
                label: custom ? '직접 $_delay분' : '직접 입력',
                selected: custom,
                onTap: _customDelay,
              ),
            ],
          ),
          const SizedBox(height: 18),
          _title('누구 진료가 늦어지나요'),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
            child: Column(
              children: [
                _PickRow(
                  title: '아직 진료 안 끝난 모든 분',
                  selected: _picked.isEmpty,
                  onTap: () => setState(_picked.clear),
                ),
                const Divider(height: 8),
                ..._riderRows(
                  selected: (id) => _picked.contains(id),
                  onTap: (id) => setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ];
      case '추가검사':
        return [
          _title('무슨 검사'),
          Wrap(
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
          const SizedBox(height: 18),
          _title('누가 검사를 받나요'),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
            child: Column(
              children: _riderRows(
                selected: (id) => _one == id,
                onTap: (id) => setState(() => _one = id),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ];
      default:
        final legs = widget.plan.legs;
        return [
          _title('취소할 운행',
              '가는 편이면 대체 이동이 필요해요. 귀가 편이면 다음 차로 옮겨요. 승인 전 운행(회색)은 결행할 수 없어요.'),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(18, 6, 8, 6),
            child: legs.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('운행이 없어요', style: TextStyle(color: AppColors.sub)),
                  )
                : Column(
                    children: [
                      for (final l in legs)
                        if (widget.plan.isLegApproved(l))
                          _PickRow(
                            title: _legLabel(l),
                            sub: '${placeArea(l.routeName)} · ${l.passengerCount}명',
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
          const SizedBox(height: 12),
        ];
    }
  }

  List<Widget> _riderRows({
    required bool Function(String id) selected,
    required void Function(String id) onTap,
  }) {
    if (_riders.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('배차된 승객이 없어요', style: TextStyle(color: AppColors.sub)),
        ),
      ];
    }
    return [
      for (final p in _riders)
        _PickRow(
          title: _who(p),
          sub: formatHm(p.appointmentTime),
          selected: selected(p.reservationId),
          onTap: () => onTap(p.reservationId),
        ),
    ];
  }
}

/// 한 줄: 이름 15 w800 + 시각 13 sub ··· 오른쪽 체크 칸 (못 고르면 회색)
class _PickRow extends StatelessWidget {
  final String title;
  final String sub;
  final bool selected;
  final VoidCallback? onTap; // null 이면 회색 (고를 수 없음)

  const _PickRow({
    required this.title,
    this.sub = '',
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w800, color: off ? AppColors.faint : AppColors.ink)),
                if (sub.isNotEmpty)
                  Text(sub, style: TextStyle(fontSize: 13, color: off ? AppColors.faint : AppColors.sub)),
              ],
            ),
          ),
          if (off)
            const SizedBox(
              width: 48,
              height: 48,
              child: Icon(Icons.block, size: 22, color: AppColors.faint),
            )
          else
            CheckBox30(value: selected, onChanged: (_) => onTap!()),
        ],
      ),
    );
  }
}
