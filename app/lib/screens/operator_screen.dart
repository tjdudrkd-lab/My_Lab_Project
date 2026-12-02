import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/stops.dart';
import '../models/plan.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/leg_card.dart';
import '../widgets/logout_button.dart';
import '../widgets/notification_bell.dart';
import '../widgets/settings_button.dart';
import '../widgets/stat_box.dart';
import 'auth/operator_review_screen.dart';
import 'operator_event_screen.dart';
import 'operator_guides_screen.dart';
import 'reservation_edit_screen.dart';
import 'route_map_screen.dart';

/// 운영자: 운행 계획(만들기·AI 매니저·승인 → 안내문 보내기) + 확인 필요 예약 + 이용 제한 검토
/// 오른쪽 위: 알림(할 일) · 가입 심사 · 설정 · 로그아웃
class OperatorScreen extends StatefulWidget {
  final int initialTab; // 알림에서 '확인 필요'·'이용 제한 검토'로 바로 올 때

  const OperatorScreen({super.key, this.initialTab = 0});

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
  final Set<String> _selected = {}; // 골라서 승인할 운행 id
  String? _error;
  late int _tab = widget.initialTab; // 0: 운행 계획, 1: 확인 필요, 2: 이용 제한 검토
  List<Map<String, dynamic>> _flags = const []; // '이용 제한 검토' 표시된 어르신 (남용 방지 ③)
  int _unsent = 0; // 이 날짜에 승인했는데 안 보낸 안내문 수
  String? _viewVehicle; // 운행표 보기(보기 전용)에서 고른 차
  Key _bellKey = UniqueKey(); // 할 일이 바뀌면 종 빨간 점 다시 확인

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
      List<Map<String, dynamic>> flags = const [];
      try {
        flags = await _repo.getReceiptFlags();
      } catch (_) {
        // 이용 제한 목록을 못 받아도 운행 계획·확인 필요는 보여 줌
      }
      final unsent = await _unsentCount();
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _checks = checks;
        _flags = flags;
        _unsent = unsent;
        _bellKey = UniqueKey();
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

  /// 이 날짜에 승인했는데 안 보낸 안내문 수 (서버가 옛 버전이면 0)
  Future<int> _unsentCount() async {
    try {
      for (final u in await _repo.getUnsentGuides()) {
        if (u.date == _date) return u.count;
      }
    } catch (_) {}
    return 0;
  }

  Future<void> _loadUnsent() async {
    final n = await _unsentCount();
    if (mounted) {
      setState(() {
        _unsent = n;
        _bellKey = UniqueKey();
      });
    }
  }

  /// 버튼 동작 공통: 진행 중 표시 + 오류 안내 + 끝나면 화면 갱신
  /// 서버: 다시 불러오기 / 가짜 데이터: local 로 화면만 바꿈 (저장할 곳이 없어서)
  /// 잘 됐으면 true
  Future<bool> _run(Future<void> Function() job,
      {String? done, void Function()? local}) async {
    if (_working) return false;
    setState(() => _working = true);
    try {
      await job();
      if (mounted && done != null) showNote(context, done);
      if (_repo.isServer) {
        await _load();
      } else if (local != null && mounted) {
        setState(local);
        await _loadUnsent(); // 체험 모드도 안 보낸 안내문 수는 다시 셈
      }
      return true;
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
      return false;
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  /// 안내문 화면 (확인·고치기·보내기). 승인 직후면 위에 "아직 안 보냈어요" 안내
  Future<void> _openGuides({bool justApproved = false}) async {
    final plan = _plan;
    if (plan == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => OperatorGuidesScreen(plan: plan, justApproved: justApproved)),
    );
    if (!mounted) return;
    _repo.isServer ? await _load() : await _loadUnsent();
  }

  /// 알림(할 일)을 눌렀을 때: 이 화면 안에서 바로 처리
  Future<void> _onLink(BuildContext context, String link) async {
    if (link.startsWith('guides:')) {
      final date = link.substring('guides:'.length);
      if (date != _date) {
        setState(() {
          _date = date;
          _loaded = false;
        });
        await _load();
      }
      if (mounted) {
        setState(() => _tab = 0);
        await _openGuides();
      }
    } else if (link == 'checks') {
      setState(() => _tab = 1);
    } else if (link == 'flags') {
      setState(() => _tab = 2);
    } else {
      await NotificationBell.openLink(context, link);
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
        content: Text(plan.byManager
            ? 'AI 매니저가 만든 안내문도 같이 보내져요.'
            : '승인하면 안내문 화면으로 가요.\n확인하고 [안내문 보내기]를 눌러야 어르신·보호자·기사에게 가요.'),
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
    final done = await _run(() async {
      await _repo.approvePlan(plan);
      _selected.clear();
    }, done: '승인했어요.', local: () => _plan = plan.withApprovedTrips({for (final l in plan.legs) l.tripId}));
    if (done && mounted && !plan.byManager) await _openGuides(justApproved: true);
  }

  /// 고른 운행만 승인. 그 운행 탑승자 안내문이 만들어지고, 나머지는 승인 대기로 남음
  Future<void> _approveSelected(Plan plan) async {
    final ids = [for (final l in plan.legs) if (_selected.contains(l.tripId) && !plan.isLegApproved(l)) l.tripId];
    if (ids.isEmpty) return;
    final rest = plan.legs.length - plan.approvedLegCount - ids.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('고른 운행 ${ids.length}개를 승인할까요?'),
        content: Text(rest > 0
            ? '이 운행 탑승자 안내문을 확인하고 보내는 화면으로 가요.\n나머지 $rest개 운행은 승인 대기로 남아요.'
            : '이번에 고른 운행까지 승인하면 계획 전체가 승인돼요.\n승인하면 안내문 화면으로 가요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('승인')),
        ],
      ),
    );
    if (ok != true) return;
    Set<String> done = {};
    final ok2 = await _run(() async {
      done = await _repo.approveTrips(plan, ids);
      _selected.clear();
    }, done: rest > 0 ? '운행 ${ids.length}개를 승인했어요.' : '계획 전체가 승인됐어요.',
        local: () => _plan = plan.withApprovedTrips(done));
    if (ok2 && mounted) await _openGuides(justApproved: true);
  }

  void _toggleLeg(String tripId) => setState(() {
        if (!_selected.remove(tripId)) _selected.add(tripId);
      });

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
      body = switch (_tab) {
        0 => _planTab(plan),
        1 => _checksTab(checks ?? const []),
        _ => _flagsTab(_flags),
      };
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
            child: Builder(builder: (context) {
              final picked = plan.legs
                  .where((l) => _selected.contains(l.tripId) && !plan.isLegApproved(l))
                  .length;
              return PillButton(
                label: plan.isApproved
                    ? '승인 완료'
                    : picked > 0
                        ? '고른 운행 $picked개 승인'
                        : plan.isPartlyApproved
                            ? '남은 운행 모두 승인'
                            : '운행 계획 전체 승인',
                icon: plan.isApproved ? Icons.check_circle : Icons.check,
                height: 60,
                fontSize: 19,
                onPressed: (plan.isApproved || _working)
                    ? null
                    : picked > 0
                        ? () => _approveSelected(plan)
                        : () => _approve(plan),
              );
            }),
          ),
        ],
      );
    }

    return AppPage(
      top: AppTopBar(
        title: '운영자',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            NotificationBell(key: _bellKey, roles: const ['operator'], onLink: _onLink),
            if (_repo.isServer) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: '가입 심사',
                child: CircleButton(
                  icon: Icons.how_to_reg,
                  outlined: true,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const OperatorReviewScreen()),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 8),
            const SettingsButton(),
            const SizedBox(width: 8),
            const LogoutButton(compact: true),
          ],
        ),
      ),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChipButton(
              label: '운행 계획',
              selected: _tab == 0,
              onTap: () => setState(() => _tab = 0),
            ),
            ChoiceChipButton(
              label: checkCount > 0 ? '확인 필요 $checkCount' : '확인 필요',
              selected: _tab == 1,
              onTap: () => setState(() => _tab = 1),
            ),
            ChoiceChipButton(
              label: _flags.isNotEmpty ? '이용 제한 검토 ${_flags.length}' : '이용 제한 검토',
              selected: _tab == 2,
              onTap: () => setState(() => _tab = 2),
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
                    : plan.isPartlyApproved
                        ? '일부 승인 ${plan.approvedLegCount}/${plan.legs.length}'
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

  /// 운행표 보기 (기사 화면처럼, 보기 전용): 차를 고르면 그 차의 운행을 정류장·승객까지
  List<Widget> _planView(Plan plan) {
    final vehicles = plan.vehicles;
    if (vehicles.isEmpty) return const [];
    final pick = vehicles.any((v) => v.id == _viewVehicle) ? _viewVehicle! : vehicles.first.id;
    final vehicle = vehicles.firstWhere((v) => v.id == pick);
    return [
      const SizedBox(height: 8),
      const Text('운행표 보기', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
      const Text('기사님 화면과 같은 모양이에요 (보기 전용)',
          style: TextStyle(fontSize: 13, color: AppColors.sub)),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final v in vehicles)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChipButton(
                  label: vehicleLabel(v.id),
                  selected: v.id == pick,
                  onTap: () => setState(() => _viewVehicle = v.id),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      for (final leg in vehicle.legs) ...[
        LegCard(
          leg: leg,
          approved: plan.isLegApproved(leg),
          onRoute: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => RouteMapScreen(leg: leg)),
          ),
        ),
        const SizedBox(height: 12),
      ],
    ];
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
      if (_unsent > 0) ...[
        _UnsentCard(count: _unsent, onTap: _openGuides),
        const SizedBox(height: 8),
      ],
      PillButton(
        label: _unsent > 0 ? '안내문 확인하고 보내기' : '안내문 확인하기',
        icon: _unsent > 0 ? Icons.send : Icons.mark_chat_read_outlined,
        background: _unsent > 0 ? AppColors.navy : Colors.white,
        foreground: _unsent > 0 ? Colors.white : AppColors.navy,
        borderColor: AppColors.navy,
        height: 52,
        fontSize: 16,
        onPressed: _openGuides,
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
      // 운행별 선택 승인: AI 매니저 계획·반려·전체 승인된 계획은 고를 수 없음
      if (!plan.isApproved && !plan.isRejected && !plan.byManager) ...[
        const Text('운행을 눌러 고르면 그 운행만 먼저 승인할 수 있어요',
            style: TextStyle(fontSize: 13, color: AppColors.sub)),
        const SizedBox(height: 8),
      ],
      for (final v in vehicles) ...[
        _VehicleCard(
          vehicle: v,
          plan: plan,
          selected: _selected,
          onToggle: (plan.isApproved || plan.isRejected || plan.byManager || _working)
              ? null
              : _toggleLeg,
        ),
        const SizedBox(height: 12),
      ],
      ..._planView(plan),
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

  /// 이용 제한 검토 풀기: 사정을 한 줄 적고 풀기 (서버가 푼 운영자·메모를 기록함)
  Future<void> _clearFlag(Map<String, dynamic> f) async {
    final name = (f['name'] ?? '이 어르신').toString();
    final ctrl = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$name 님 이용 제한 검토 풀기'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('어떤 사정인지 확인했는지 적어 주세요. 기록으로 남아요.'),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                autofocus: true,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: '예) 보호자와 통화, 다른 병원 영수증을 잘못 올림',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('풀기')),
        ],
      ),
    );
    if (note == null || !mounted) return;
    if (note.trim().isEmpty) {
      showNote(context, '확인한 사정을 한 줄 적어 주세요.');
      return;
    }
    await _run(() => _repo.clearReceiptFlag(f['user_id'].toString(), note),
        done: '$name 님 표시를 풀었어요.', local: () => _flags = [..._flags]..remove(f));
  }

  /// 남용 방지 ③: 영수증의 병원·날짜가 예약과 반복해서 안 맞은 어르신 (A abuse.py)
  List<Widget> _flagsTab(List<Map<String, dynamic>> flags) {
    const about = Text(
      '영수증은 또렷한데 병원·날짜가 예약과 여러 번 안 맞은 어르신이에요. '
      '셔틀 이용을 자동으로 막지는 않고, 이분이 직접 넣은 예약은 "확인 필요"로 와요. '
      '보호자와 통화하는 등 사정을 확인한 뒤 풀어 주세요.',
      style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.sub),
    );
    if (!_repo.isServer) {
      return const [about, SizedBox(height: 12), CenterMessage(text: '로그인하면 서버의 목록을 볼 수 있어요')];
    }
    if (flags.isEmpty) {
      return const [about, SizedBox(height: 12), CenterMessage(text: '검토할 어르신이 없어요')];
    }
    return [
      about,
      const SizedBox(height: 12),
      for (final f in flags) ...[
        _FlagCard(flag: f, busy: _working, onClear: () => _clearFlag(f)),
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

/// 이용 제한 검토 카드: 이름 · 몇 번 안 맞았는지 · 안 맞은 기록 · [풀기]
class _FlagCard extends StatelessWidget {
  final Map<String, dynamic> flag;
  final bool busy;
  final VoidCallback onClear;

  const _FlagCard({required this.flag, required this.busy, required this.onClear});

  static String _md(String? iso) {
    if (iso == null || iso.length < 10) return iso ?? '';
    final d = DateTime.tryParse(iso.substring(0, 10));
    return d == null ? iso : '${d.month}/${d.day}';
  }

  @override
  Widget build(BuildContext context) {
    final info = Map<String, dynamic>.from((flag['flag'] as Map?) ?? const {});
    final recent = [
      for (final r in (flag['recent'] as List? ?? const [])) Map<String, dynamic>.from(r as Map),
    ];
    final count = flag['count'] ?? info['count'] ?? recent.length;
    final days = flag['window_days'] ?? 60;
    final limit = flag['limit'] ?? 3;
    final since = _md(info['since']?.toString());
    final lines = recent.isNotEmpty
        ? [
            for (final r in recent.reversed.take(5))
              [
                _md(r['at']?.toString()),
                if ((r['receipt_hospital'] ?? '').toString().isNotEmpty) '영수증 ${r['receipt_hospital']}',
                if ((r['receipt_date'] ?? '').toString().isNotEmpty) '${_md(r['receipt_date']?.toString())} 진료',
                if ((r['reason'] ?? '').toString().isNotEmpty) '${r['reason']}',
              ].join(' · '),
          ]
        : [for (final r in (info['reasons'] as List? ?? const [])) r.toString()];
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${flag['name'] ?? '(이름 없음)'}',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.ink)),
              ),
              const Tag(text: '이용 제한 검토', background: AppColors.redTint, foreground: AppColors.red),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '최근 $days일 동안 영수증이 예약과 $count번 안 맞았어요 (기준 $limit번)'
            '${since.isEmpty ? '' : ' · $since부터'}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.sub),
          ),
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final l in lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text('• $l', style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.ink)),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          PillButton(
            label: '사정 확인하고 풀기',
            icon: Icons.lock_open,
            background: Colors.white,
            foreground: AppColors.navy,
            borderColor: AppColors.line,
            height: 52,
            fontSize: 16,
            onPressed: busy ? null : onClear,
          ),
        ],
      ),
    );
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
  final Plan plan; // 운행별 승인 여부 확인용
  final Set<String> selected; // 운영자가 고른 운행
  final void Function(String tripId)? onToggle; // null 이면 고르기 없음

  const _VehicleCard({
    required this.vehicle,
    required this.plan,
    required this.selected,
    required this.onToggle,
  });

  /// 운행 줄 앞 표시: 승인됨 ✔ / 고름 ☑ / 안 고름 ☐ / 고르기 없음
  Widget _mark(Leg leg) {
    if (plan.isLegApproved(leg)) {
      return const Icon(Icons.check_circle, color: AppColors.navy, size: 22);
    }
    if (onToggle == null) return const SizedBox(width: 22);
    return Icon(
      selected.contains(leg.tripId) ? Icons.check_box : Icons.check_box_outline_blank,
      color: selected.contains(leg.tripId) ? AppColors.navy : AppColors.faint,
      size: 22,
    );
  }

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
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: (onToggle == null || plan.isLegApproved(leg)) ? null : () => onToggle!(leg.tripId),
              child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _mark(leg),
                  const SizedBox(width: 6),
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

/// 승인했는데 안내문을 안 보냈을 때 (운영자 알림)
class _UnsentCard extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _UnsentCard({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.redTint,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const Icon(Icons.campaign_outlined, color: AppColors.red),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '승인했지만 안내문 $count건을 아직 안 보냈어요.\n보내기 전에는 어르신·보호자·기사에게 안 가요.',
                style: const TextStyle(fontSize: 14, height: 1.45, fontWeight: FontWeight.w800, color: AppColors.red),
              ),
            ),
            const Icon(Icons.chevron_right, color: AppColors.red),
          ],
        ),
      ),
    );
  }
}
