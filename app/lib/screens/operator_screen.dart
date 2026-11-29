import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/stops.dart';
import '../models/plan.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/stat_box.dart';
import 'auth/operator_review_screen.dart';
import 'operator_event_screen.dart';
import 'operator_guides_screen.dart';
import 'reservation_edit_screen.dart';

/// 운영자: 운행 계획(만들기·AI 매니저·승인) + 확인 필요 예약 (+ 로그인했으면 가입 심사)
class OperatorScreen extends StatefulWidget {
  const OperatorScreen({super.key});

  @override
  State<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends State<OperatorScreen> {
  final _repo = ReservationRepository();
  final _managerText = TextEditingController(text: '내일 운행 계획 만들어줘');

  String _date = '';
  Plan? _plan;
  List<Reservation>? _checks;
  bool _loaded = false;
  bool _working = false; // 버튼 연속 누름 방지
  String? _error;
  int _tab = 0; // 0: 운행 계획, 1: 확인 필요

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _managerText.dispose();
    super.dispose();
  }

  String _errorText(Object e) {
    if (e is UserMessage) return e.message;
    if (e is ApiException) return e.message;
    return '서버에 연결할 수 없어요. 백엔드가 켜져 있는지 확인해 주세요.';
  }

  Future<void> _start() async {
    try {
      _date = await _repo.pickServiceDate();
    } catch (e) {
      _date = ymd(DateTime.now());
    }
    await _load();
  }

  Future<void> _load() async {
    try {
      final plan = await _repo.getPlan(_date);
      final checks = await _repo.getCheckReservations();
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _checks = checks;
        _loaded = true;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loaded = true;
          _error = _errorText(e);
        });
      }
    }
  }

  /// 버튼 동작 공통: 진행 중 표시 + 오류 안내 + 끝나면 화면 갱신
  /// 서버: 다시 불러오기 / 가짜 데이터: local 로 화면만 바꿈 (저장할 곳이 없어서)
  Future<void> _run(Future<void> Function() job,
      {String? done, void Function()? local}) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await job();
      if (mounted && done != null) showNote(context, done);
      if (_repo.isServer) {
        await _load();
      } else if (local != null && mounted) {
        setState(local);
      }
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _changeDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? now,
      firstDate: DateTime(2026),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: '운행 날짜',
      cancelText: '취소',
      confirmText: '확인',
    );
    if (picked == null) return;
    setState(() {
      _date = ymd(picked);
      _loaded = false;
    });
    await _load();
  }

  Future<void> _createPlan() =>
      _run(() => _repo.createPlan(_date), done: '운행 계획을 만들었어요. 확인하고 승인해 주세요.');

  Future<void> _askManager() async {
    final request = _managerText.text.trim();
    if (request.isEmpty) {
      showNote(context, '부탁할 내용을 적어 주세요.');
      return;
    }
    if (_working) return;
    setState(() => _working = true);
    try {
      final r = await _repo.askManager(request);
      if (!mounted) return;
      final date = r['date'] as String?;
      if (date != null && date.isNotEmpty) _date = date;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('AI 운영 매니저'),
          content: Text(
            [
              r['summary'] as String? ?? '',
              for (final w in (r['warnings'] as List? ?? const [])) '· $w',
              if ((r['agent_message'] as String? ?? '').isNotEmpty)
                r['agent_message'] as String,
            ].where((t) => t.isNotEmpty).join('\n'),
            style: const TextStyle(fontSize: 15, height: 1.5),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('확인'),
            ),
          ],
        ),
      );
      await _load();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _approve(Plan plan) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('운행 계획을 승인할까요?'),
        content: const Text('승인하면 어르신·보호자·기사 안내문이 만들어져요.'),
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
    await _run(() => _repo.approvePlan(plan),
        done: '승인했어요.', local: () => _plan = plan.withStatus('승인됨'));
  }

  Future<void> _reject(Plan plan) =>
      _run(() => _repo.rejectPlan(plan, '운영자 반려'), done: '반려했어요.');

  Future<void> _confirm(Reservation r) => _run(() => _repo.confirmReservation(r),
      done: '${formatShortDate(r.date)} 예약을 확정했어요.',
      local: () => _checks?.remove(r));

  Future<void> _cancel(Reservation r) => _run(() => _repo.cancelReservation(r),
      done: '예약을 취소했어요.', local: () => _checks?.remove(r));

  /// 수정 화면에서 고친 뒤 저장하면 확정 처리 (서버 POST /reservations/{id}/edit)
  Future<void> _edit(Reservation r) async {
    final edited = await Navigator.push<Reservation>(
      context,
      MaterialPageRoute(builder: (_) => ReservationEditScreen(reservation: r)),
    );
    if (edited == null || !mounted) return;
    await _run(() => _repo.updateReservation(edited),
        done: '고친 내용으로 확정했어요.', local: () => _checks?.remove(r));
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final checks = _checks;
    final checkCount = checks?.length ?? 0;

    final List<Widget> body;
    if (!_loaded) {
      body = const [CenterMessage()];
    } else if (_error != null) {
      body = [CenterMessage(text: _error)];
    } else {
      body = _tab == 0 ? _planTab(plan) : _checksTab(checks ?? const []);
    }

    Widget? bottom;
    if (_tab == 0 && plan != null) {
      bottom = Row(
        children: [
          if (plan.byManager && !plan.isApproved && !plan.isRejected) ...[
            SizedBox(
              width: 96,
              child: PillButton(
                label: '반려',
                background: Colors.white,
                foreground: AppColors.ink,
                borderColor: AppColors.line,
                height: 60,
                fontSize: 17,
                onPressed: _working ? null : () => _reject(plan),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: PillButton(
              label: plan.isApproved ? '승인 완료' : '운행 계획 승인',
              icon: plan.isApproved ? Icons.check_circle : Icons.check,
              height: 60,
              fontSize: 19,
              onPressed: (plan.isApproved || _working) ? null : () => _approve(plan),
            ),
          ),
        ],
      );
    }

    return AppPage(
      top: AppTopBar(
        title: '운영자',
        trailing: _repo.isServer
            ? TextButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const OperatorReviewScreen()),
                ),
                icon: const Icon(Icons.how_to_reg, color: AppColors.navy),
                label: const Text('가입 심사',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: AppColors.navy)),
              )
            : null,
      ),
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
      bottom: bottom,
    );
  }

  /// 날짜 줄: "11월 20일 (금) 운행 계획  [날짜 바꾸기]"
  Widget _dateRow(Plan? plan) {
    return Row(
      children: [
        Expanded(
          child: Text(
            '${formatShortDate(_date)} 운행 계획',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
          ),
        ),
        if (plan != null)
          Tag(
            text: plan.isApproved
                ? '승인됨'
                : plan.isRejected
                    ? '반려'
                    : '승인 대기',
            background: plan.isApproved ? AppColors.navyTint : AppColors.yellowTint,
            foreground: plan.isApproved ? AppColors.navy : AppColors.amber,
          ),
        if (_repo.isServer)
          IconButton(
            tooltip: '날짜 바꾸기',
            icon: const Icon(Icons.calendar_month, color: AppColors.navy),
            onPressed: _working ? null : _changeDate,
          ),
      ],
    );
  }

  /// AI 운영 매니저에게 한 줄로 부탁하기 (서버 연결 때만)
  Widget _managerCard() {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_awesome, color: AppColors.navy, size: 20),
              SizedBox(width: 6),
              Text('AI 운영 매니저',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 4),
          const Text('부탁하면 배차와 안내문까지 만들어 승인 대기로 올려요',
              style: TextStyle(fontSize: 13, color: AppColors.sub)),
          const SizedBox(height: 10),
          TextField(
            controller: _managerText,
            onSubmitted: (_) => _askManager(),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.background,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          PillButton(
            label: _working ? '처리 중…' : 'AI에게 부탁하기',
            icon: Icons.send,
            height: 50,
            fontSize: 16,
            onPressed: _working ? null : _askManager,
          ),
        ],
      ),
    );
  }

  List<Widget> _planTab(Plan? plan) {
    if (plan == null) {
      return [
        _dateRow(null),
        const SizedBox(height: 16),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('이 날 운행 계획이 아직 없어요',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              const Text('확정된 예약으로 배차를 만들어요. 확인 필요 예약은 빠져요.',
                  style: TextStyle(fontSize: 14, color: AppColors.sub)),
              const SizedBox(height: 12),
              PillButton(
                label: '운행 계획 만들기',
                icon: Icons.route,
                height: 52,
                fontSize: 17,
                onPressed: _working ? null : _createPlan,
              ),
            ],
          ),
        ),
        if (_repo.isServer) ...[
          const SizedBox(height: 12),
          _managerCard(),
        ],
      ];
    }
    final vehicles = plan.vehicles;
    final spareUsed = vehicles.where((v) => v.isSpare).length;
    return [
      _dateRow(plan),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: StatBox(
              label: '차량',
              value: spareUsed > 0
                  ? '${vehicles.length - spareUsed}대 + 예비'
                  : '${vehicles.length}대',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: StatBox(label: '승객', value: '${plan.passengerCount}명')),
          const SizedBox(width: 8),
          Expanded(
            child: StatBox(
              label: '동행 필요',
              value: '${plan.companionCount}명',
              highlight: plan.companionCount > 0,
            ),
          ),
        ],
      ),
      for (final w in plan.warnings) ...[
        const SizedBox(height: 8),
        _WarnLine(text: w),
      ],
      if (plan.excluded.isNotEmpty) ...[
        const SizedBox(height: 8),
        _WarnLine(
          text: '배차에서 빠진 예약 ${plan.excluded.length}건 '
              '(${plan.excluded.map((e) => e.reason).toSet().join(', ')}) → 확인 필요 탭에서 정리해 주세요',
        ),
      ],
      const SizedBox(height: 12),
      PillButton(
        label: '안내문 확인하기',
        icon: Icons.mark_chat_read_outlined,
        background: Colors.white,
        foreground: AppColors.navy,
        borderColor: AppColors.navy,
        height: 52,
        fontSize: 16,
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => OperatorGuidesScreen(plan: plan)),
          );
          if (mounted && _repo.isServer) await _load();
        },
      ),
      if (_repo.isServer) ...[
        const SizedBox(height: 8),
        PillButton(
          label: '지연·추가 검사·결행 생겼어요',
          icon: Icons.edit_calendar,
          background: Colors.white,
          foreground: AppColors.amber,
          borderColor: AppColors.yellow,
          height: 52,
          fontSize: 16,
          onPressed: _working
              ? null
              : () async {
                  final changed = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(builder: (_) => OperatorEventScreen(plan: plan)),
                  );
                  if (changed == true && mounted) await _load();
                },
        ),
      ],
      const SizedBox(height: 16),
      for (final v in vehicles) ...[
        _VehicleCard(vehicle: v),
        const SizedBox(height: 12),
      ],
      if (_repo.isServer && !plan.isApproved) ...[
        TextButton.icon(
          onPressed: _working ? null : _createPlan,
          icon: const Icon(Icons.refresh, color: AppColors.navy),
          label: const Text('예약이 바뀌었으면 계획 다시 만들기',
              style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 4),
        _managerCard(),
      ],
    ];
  }

  List<Widget> _checksTab(List<Reservation> checks) {
    if (checks.isEmpty) {
      return const [CenterMessage(text: '확인할 예약이 없어요')];
    }
    return [
      const Text(
        '판독 신뢰도가 낮거나 확인할 점이 있는 예약이에요. 원본 서류와 비교해 정리해 주세요.',
        style: TextStyle(fontSize: 14, color: AppColors.sub),
      ),
      const SizedBox(height: 12),
      for (final r in checks) ...[
        _CheckCard(
          reservation: r,
          busy: _working,
          onConfirm: () => _confirm(r),
          onCancel: () => _cancel(r),
          onEdit: () => _edit(r),
        ),
        const SizedBox(height: 12),
      ],
    ];
  }
}

class _WarnLine extends StatelessWidget {
  final String text;

  const _WarnLine({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.yellowTint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info, color: AppColors.amber, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

/// 차량 한 대의 하루: 운행마다 한 줄 (가는 편 / 귀가 편)
class _VehicleCard extends StatelessWidget {
  final Vehicle vehicle;

  const _VehicleCard({required this.vehicle});

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tag(
                text: vehicleLabel(v.id),
                background: v.isSpare ? AppColors.yellow : AppColors.navy,
                foreground: v.isSpare ? AppColors.ink : Colors.white,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '운행 ${v.legs.length}번 · ${formatHm(v.firstDepart)} 첫 출발',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              Text('동행 ${v.companionCount}명',
                  style: const TextStyle(fontSize: 13, color: AppColors.sub)),
            ],
          ),
          const Divider(height: 22, color: AppColors.line),
          for (final leg in v.legs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      leg.isOutbound ? '가는 편' : '귀가',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: leg.isOutbound ? AppColors.navy : AppColors.amber,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${formatHm(leg.departTime)}→${formatHm(leg.arriveTime)}  '
                      '${leg.stops.map((s) => '${placeArea(s.name)}(${s.passengers.map((p) => p.displayName).join(', ')})').join(' · ')}',
                      style: const TextStyle(fontSize: 14, height: 1.5),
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

/// 확인 필요 예약 카드: 판독 내용·이유·신뢰도, 수정/취소/확정
class _CheckCard extends StatelessWidget {
  final Reservation reservation;
  final bool busy;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final VoidCallback onEdit;

  const _CheckCard({
    required this.reservation,
    required this.busy,
    required this.onConfirm,
    required this.onCancel,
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
                  r.date.isEmpty
                      ? '날짜를 못 읽었어요'
                      : '${formatShortDate(r.date)} ${formatClock(r.time)}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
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
              if (r.pickupStop.isNotEmpty) placeArea(stopName(r.pickupStop)),
              r.department.isNotEmpty ? r.department : r.docType,
            ].join(' · '),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          if (r.needCompanion)
            const Text('보호자 동행 필요', style: TextStyle(fontSize: 15)),
          if (r.prep.isNotEmpty)
            Text('준비: ${r.prep.join(', ')}', style: const TextStyle(fontSize: 15)),
          if (r.checkReasons.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '확인할 점: ${r.checkReasons.join(', ')}',
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.red),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox(
                width: 72,
                child: PillButton(
                  label: '수정',
                  background: Colors.white,
                  foreground: AppColors.ink,
                  borderColor: AppColors.line,
                  height: 48,
                  fontSize: 15,
                  onPressed: busy ? null : onEdit,
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 72,
                child: PillButton(
                  label: '취소',
                  background: Colors.white,
                  foreground: AppColors.red,
                  borderColor: AppColors.line,
                  height: 48,
                  fontSize: 15,
                  onPressed: busy ? null : onCancel,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: PillButton(
                  label: '맞아요, 확정',
                  height: 48,
                  fontSize: 15,
                  onPressed: busy ? null : onConfirm,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
