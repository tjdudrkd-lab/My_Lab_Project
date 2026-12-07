import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/stops.dart';
import '../data/trip_builder.dart' show confirmDaysBefore;
import '../models/plan.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/logout_button.dart';
import '../widgets/manager_card.dart';
import '../widgets/notification_bell.dart';
import '../widgets/settings_button.dart';
import '../widgets/stat_box.dart';
import '../widgets/uploaded_photo.dart';
import 'auth/operator_review_screen.dart';
import 'operator_event_screen.dart';
import 'operator_guides_screen.dart';
import 'operator_new_screen.dart';
import 'operator_received_calendar.dart';
import 'reservation_edit_screen.dart';

/// 운영자: 운행 계획(만들기·AI 매니저·승인 → 안내문 보내기) + 확인 필요 예약 + 이용 제한 검토
/// 오른쪽 위: 알림(할 일) · 가입 심사 · 설정 · 로그아웃. 날짜는 운행 계획 카드의 날짜 알약
/// 디자인: DESIGN_v2 4-7 (AI 매니저 네이비 카드 늘 위, 맨 아래 [지연·추가 검사·결행] + [전체 승인])
class OperatorScreen extends StatefulWidget {
  final int initialTab; // 알림에서 '확인 필요'·'이용 제한 검토'로 바로 올 때

  const OperatorScreen({super.key, this.initialTab = 0});

  @override
  State<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends State<OperatorScreen> {
  final _repo = ReservationRepository();

  String _date = '';
  Plan? _plan;
  List<Reservation>? _checks;
  List<Reservation> _received = const []; // 그날 접수된 예약 (계획 짜기 전·후 확인용)
  bool _loaded = false;
  bool _working = false; // 버튼 연속 누름 방지
  final Set<String> _selected = {}; // 골라서 승인할 운행 id
  String? _error;
  late int _tab = widget.initialTab; // 0: 운행 계획, 1: 확인 필요, 2: 이용 제한 검토, 3: 접수 목록 (화면에는 두 번째)
  List<Map<String, dynamic>> _flags = const []; // '이용 제한 검토' 표시된 어르신 (남용 방지 ③)
  int _unsent = 0; // 이 날짜에 승인했는데 안 보낸 안내문 수
  Key _bellKey = UniqueKey(); // 할 일이 바뀌면 종 빨간 점 다시 확인

  @override
  void initState() {
    super.initState();
    _start();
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
      var received = const <Reservation>[];
      try {
        received = await _repo.getReceived(_date);
      } catch (_) {
        // 접수 목록을 못 받아도 운행 계획은 보여 줌
      }
      if (!mounted) return;
      setState(() {
        _received = received;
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
    } else if (link == 'new') {
      // 어르신·보호자가 새로 올린 예약 (사진 + 읽은 내용 + [확인했어요])
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const OperatorNewScreen()));
      if (mounted) await _load();
    } else {
      await NotificationBell.openLink(context, link);
    }
  }

  /// 날짜 알약에서 고른 날짜로 다시 불러오기
  Future<void> _setDate(String date) async {
    setState(() {
      _date = date;
      _loaded = false;
      _selected.clear();
    });
    await _load();
  }

  /// AI 매니저가 계획을 만든 뒤: 그 날짜로 다시 불러오기
  Future<void> _afterManager(String? date) async {
    if (date != null && date.isNotEmpty) _date = date;
    await _load();
  }

  Future<void> _createPlan() =>
      _run(() => _repo.createPlan(_date), done: '운행 계획을 만들었어요. 확인하고 승인해 주세요.');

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
        title: Text('운행 ${ids.length}개를 승인할까요?'),
        content: Text(rest > 0
            ? '이 운행 탑승자 안내문을 확인하고 보내는 화면으로 가요.\n나머지 $rest개 운행은 승인 대기로 남아요.'
            : '이 운행까지 승인하면 계획 전체가 승인돼요.\n승인하면 안내문 화면으로 가요.'),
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

  /// 운행 D-3 전이면 아직 승인 못 함 (그 전까지 예약이 더 들어올 수 있어서). 서버도 같은 규칙
  bool _tooEarly(String date) => daysUntil(date) > confirmDaysBefore;

  String _approveOpenDay(String date) {
    final d = DateTime.tryParse(date);
    return d == null ? '' : formatShortDate(ymd(d.subtract(const Duration(days: confirmDaysBefore))));
  }

  /// 승인 취소: 안내문을 아직 안 보낸 운행만 풀림. 보낸 운행은 그대로
  Future<void> _unapprove(Plan plan) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('승인을 취소할까요?'),
        content: const Text('안내문을 아직 안 보낸 운행만 승인 대기로 돌아가요.\n'
            '이미 안내문을 보낸 운행은 그대로예요.\n기사 화면에는 승인 전으로 보여요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('닫기')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('승인 취소'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    var res = (undone: 0, kept: 0);
    final done = await _run(() async {
      res = await _repo.unapproveTrips(plan);
      _selected.clear();
    }, local: () => _plan = plan.withStatus('승인 대기').withApprovedTrips({}));
    if (done && mounted) {
      showNote(context,
          '운행 ${res.undone}개 승인을 취소했어요${res.kept > 0 ? ' · 안내문을 보낸 ${res.kept}개는 그대로예요' : ''}');
    }
  }

  Future<void> _reject(Plan plan) =>
      _run(() => _repo.rejectPlan(plan, '운영자 반려'), done: '반려했어요.');

  /// 확정 → 그 날짜 운행 계획이 있으면 다시 만들고 승인을 풀어 둠 (다시 승인해야 함)
  Future<void> _confirm(Reservation r) async {
    var msg = '${formatShortDate(r.date)} 예약을 확정했어요.';
    final ok = await _run(() async {
      await _repo.confirmReservation(r);
      msg += await _replanNote(r);
    }, local: () => _checks?.remove(r));
    if (ok && mounted) showNote(context, msg);
  }

  /// 예약을 확정·고친 뒤 계획 다시 만들기 → 안내 문구
  Future<String> _replanNote(Reservation r) async {
    final res = await _repo.replanFor(r);
    if (!res.replanned) return '';
    return [
      ' 운행 계획을 다시 만들었어요.',
      if (res.reset) ' 승인이 풀렸으니 다시 승인해 주세요.',
      if (res.changed > 0) ' 안내문을 받은 ${res.changed}명에게 변경안내가 갔어요.',
    ].join();
  }

  /// 접수된 예약 한 줄을 눌렀을 때 (운영자): 고치기 · 취소 · 확인 필요 탭
  Future<void> _manage(Reservation r) async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${r.patientName.isEmpty ? '' : '${r.patientName} 어르신 · '}${formatShortDate(r.date)} ${formatHm(r.time)}',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              const Text('운행 계획이 있는 날이면 고친 뒤 계획을 다시 만들고 승인이 풀려요.',
                  style: TextStyle(fontSize: 13, color: AppColors.sub)),
              const SizedBox(height: 14),
              PillButton(
                label: '예약 고치기',
                icon: Icons.edit_calendar_outlined,
                height: 52,
                fontSize: 16,
                onPressed: () => Navigator.pop(ctx, 'edit'),
              ),
              const SizedBox(height: 8),
              PillButton(
                label: '예약 취소',
                icon: Icons.event_busy_outlined,
                height: 52,
                fontSize: 16,
                background: Colors.white,
                foreground: AppColors.red,
                iconColor: AppColors.red,
                borderColor: AppColors.line,
                onPressed: () => Navigator.pop(ctx, 'cancel'),
              ),
              if (r.status == '확인 필요') ...[
                const SizedBox(height: 8),
                TextButton(onPressed: () => Navigator.pop(ctx, 'checks'), child: const Text('확인 필요 탭에서 보기')),
              ],
            ],
          ),
        ),
      ),
    );
    if (!mounted || pick == null) return;
    switch (pick) {
      case 'edit':
        await _edit(r);
      case 'cancel':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('예약을 취소할까요?'),
            content: const Text('배차된 예약이면 그 분만 빼요. 다른 분 탑승 시각·차는 그대로예요.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('닫기')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('예약 취소'),
              ),
            ],
          ),
        );
        if (ok == true) await _cancel(r);
      case 'checks':
        setState(() => _tab = 1);
    }
  }

  Future<void> _cancel(Reservation r) => _run(() => _repo.cancelReservation(r),
      done: '예약을 취소했어요.', local: () => _checks?.remove(r));

  /// 수정 화면에서 고친 뒤 저장하면 확정 처리 (서버 POST /reservations/{id}/edit)
  Future<void> _edit(Reservation r) async {
    final edited = await Navigator.push<Reservation>(
      context,
      MaterialPageRoute(builder: (_) => ReservationEditScreen(reservation: r)),
    );
    if (edited == null || !mounted) return;
    var msg = '고친 내용으로 확정했어요.';
    final ok = await _run(() async {
      await _repo.updateReservation(edited);
      msg += await _replanNote(edited);
    }, local: () => _checks?.remove(r));
    if (ok && mounted) showNote(context, msg);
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
        3 => [ReceivedCalendarTab(onCheckTap: () => setState(() => _tab = 1))],
        _ => _flagsTab(_flags),
      };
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
        // 탭 알약 줄 (DESIGN_v2 P2, 글자 13). 넘치면 가로로 밀어서 봄
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChipButton(
                label: '운행 계획',
                small: true,
                selected: _tab == 0,
                onTap: () => setState(() => _tab = 0),
              ),
              const SizedBox(width: 8),
              // 배차가 아직 확정되지 않은 접수: 달력 + 고른 날 목록 (D)
              ChoiceChipButton(
                label: '접수 목록',
                small: true,
                selected: _tab == 3,
                onTap: () => setState(() => _tab = 3),
              ),
              const SizedBox(width: 8),
              ChoiceChipButton(
                label: checkCount > 0 ? '확인 필요 $checkCount' : '확인 필요',
                small: true,
                selected: _tab == 1,
                onTap: () => setState(() => _tab = 1),
              ),
              const SizedBox(width: 8),
              ChoiceChipButton(
                label: _flags.isNotEmpty ? '이용 제한 검토 ${_flags.length}' : '이용 제한 검토',
                small: true,
                selected: _tab == 2,
                onTap: () => setState(() => _tab = 2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ...body,
      ],
      bottom: _tab == 0 && plan != null ? _planButtons(plan) : null,
    );
  }

  List<Widget> _receivedAfterPlan(Plan plan) {
    final assigned = {
      for (final l in plan.legs)
        if (l.direction == '가는편')
          for (final s in l.stops)
            for (final p in s.passengers) p.reservationId,
    };
    void toChecks() => setState(() => _tab = 1);
    if (!plan.isApproved) {
      if (_received.isEmpty) return const [];
      return [
        const SizedBox(height: 10),
        _ReceivedCard(items: _received, assigned: assigned, onCheckTap: toChecks, onManage: _manage),
      ];
    }
    final late = _received.where((r) => !r.isCancelled && r.id.isNotEmpty && !assigned.contains(r.id)).toList();
    if (late.isEmpty) return const [];
    return [
      const SizedBox(height: 10),
      _ReceivedCard(items: late, assigned: assigned, late: true, onCheckTap: toChecks, onManage: _manage),
    ];
  }

  /// 맨 아래: [지연·추가 검사·결행 생겼어요] (흰 보조) 위, [운행 계획 전체 승인] (노랑) 아래
  Widget _planButtons(Plan plan) {
    final picked = plan.legs.where((l) => _selected.contains(l.tripId) && !plan.isLegApproved(l)).length;
    final early = _tooEarly(plan.date);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_repo.isServer) ...[
          PillButton(
            label: '지연·추가 검사·결행 생겼어요',
            icon: Icons.edit_calendar,
            iconColor: AppColors.amber,
            background: Colors.white,
            foreground: AppColors.ink,
            borderColor: AppColors.line,
            height: 52,
            fontSize: 15,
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
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            if (plan.byManager && !plan.isApproved && !plan.isRejected) ...[
              SizedBox(
                width: 96,
                child: PillButton(
                  label: '반려',
                  background: Colors.white,
                  foreground: AppColors.red,
                  borderColor: AppColors.line,
                  onPressed: _working ? null : () => _reject(plan),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: PillButton(
                label: plan.isApproved
                    ? '승인 완료'
                    : early
                        ? '${_approveOpenDay(plan.date)}부터 승인'
                        : picked > 0
                        ? '운행 $picked개 승인'
                        : plan.isPartlyApproved
                            ? '남은 운행 모두 승인'
                            : '운행 계획 전체 승인',
                icon: plan.isApproved ? Icons.check_circle : null,
                background: AppColors.yellow,
                foreground: AppColors.ink,
                onPressed: (plan.isApproved || _working || early)
                    ? null
                    : picked > 0
                        ? () => _approveSelected(plan)
                        : () => _approve(plan),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 계획 카드 머리: "운행 계획 [승인 대기]   [11/20(금) ▾]"
  Widget _cardHead(Plan? plan) {
    // 이 날 '확인 필요' 예약이 있으면 승인 대기 대신 '확인 필요' (먼저 확인 → 확정하면 계획이 다시 만들어짐)
    final checks = _received.where((r) => !r.isCancelled && r.status == '확인 필요').length;
    final Widget? state = plan == null
        ? null
        : plan.isApproved
            ? const Tag.done('승인됨')
            : plan.isRejected
                ? const Tag.danger('반려')
                : checks > 0
                    ? Tag.danger('확인 필요 $checks')
                    : plan.isPartlyApproved
                        ? Tag.info('일부 승인 ${plan.approvedLegCount}/${plan.legs.length}')
                        : const Tag.warn('승인 대기');
    return Row(
      children: [
        const Text('운행 계획', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        if (state != null) ...[const SizedBox(width: 8), state],
        if (plan != null && plan.isApproved && checks > 0) ...[
          const SizedBox(width: 6),
          Tag.danger('확인 필요 $checks'),
        ],
        const Spacer(),
        DatePill(date: _date, onPicked: (_working || !_repo.isServer) ? null : _setDate),
      ],
    );
  }

  List<Widget> _planTab(Plan? plan) {
    final manager = ManagerCard(onDone: _afterManager);
    if (plan == null) {
      return [
        manager,
        const SizedBox(height: 14),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _cardHead(null),
              const SizedBox(height: 14),
              const Text('이 날 운행 계획이 아직 없어요', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('확정된 예약으로 배차를 만들어요. 확인 필요 예약은 빠져요.',
                  style: TextStyle(fontSize: 14, color: AppColors.sub)),
              const SizedBox(height: 14),
              PillButton(
                label: '운행 계획 만들기',
                icon: Icons.route,
                height: 52,
                fontSize: 16,
                onPressed: _working ? null : _createPlan,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 계획 짜기 전: 이 날 들어온 예약부터 확인
        _ReceivedCard(items: _received, onCheckTap: () => setState(() => _tab = 1), onManage: _manage),
      ];
    }
    final vehicles = plan.vehicles;
    final spareUsed = vehicles.where((v) => v.isSpare).length;
    final early = _tooEarly(plan.date);
    final canPick = !(plan.isApproved || plan.isRejected || plan.byManager || _working || early);
    return [
      manager,
      const SizedBox(height: 14),
      SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHead(plan),
            const SizedBox(height: 12),
            StatRow([
              StatBox(label: spareUsed > 0 ? '차량 (예비 $spareUsed)' : '차량', value: '${vehicles.length}대'),
              StatBox(label: '승객', value: '${plan.passengerCount}명'),
              StatBox(label: '동행 필요', value: '${plan.companionCount}명', highlight: plan.companionCount > 0),
            ]),
            if (early) ...[
              const SizedBox(height: 8),
              NoticeLine(
                '운행 4일 전까지는 승인할 수 없어요. ${_approveOpenDay(plan.date)}(D-$confirmDaysBefore)부터 승인돼요. '
                '그 전까지 들어오는 예약은 계획을 다시 만들어 넣어요.',
                tone: Tone.info,
                icon: Icons.lock_clock,
              ),
            ],
            for (final w in plan.warnings) ...[
              const SizedBox(height: 8),
              NoticeLine(w, tone: Tone.warn),
            ],
            if (plan.excluded.isNotEmpty) ...[
              const SizedBox(height: 8),
              NoticeLine(
                '배차에서 빠진 예약 ${plan.excluded.length}건 → 확인 필요 탭에서 정리해 주세요'
                ' (${plan.excluded.map((e) => e.reason).toSet().join(', ')})',
                tone: Tone.danger,
                onTap: () => setState(() => _tab = 1),
              ),
            ],
            for (final v in vehicles)
              _VehicleRows(
                vehicle: v,
                plan: plan,
                selected: _selected,
                onToggle: canPick ? _toggleLeg : null,
              ),
          ],
        ),
      ),
      // 계획 짠 뒤 다시 확인용: 접수된 예약 한 줄씩 + 배차 들어갔는지.
      // 전체 승인하면 안 보임. 단, 승인 뒤에 새로 들어와 차에 안 탄 예약이 있으면 그것만 빨갛게
      ..._receivedAfterPlan(plan),
      const SizedBox(height: 10),
      if (canPick)
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text('운행을 눌러 고르면 그 운행만 먼저 승인할 수 있어요',
              style: TextStyle(fontSize: 13, color: AppColors.sub)),
        ),
      if (_unsent > 0) ...[
        NoticeLine(
          '승인했지만 안내문 $_unsent건을 아직 안 보냈어요. 보내기 전에는 어르신·보호자·기사에게 안 가요.',
          tone: Tone.danger,
          icon: Icons.campaign_outlined,
          onTap: _openGuides,
        ),
        const SizedBox(height: 8),
      ],
      PillButton(
        label: _unsent > 0 ? '안내문 확인하고 보내기' : '안내문 확인하기',
        icon: _unsent > 0 ? Icons.send : Icons.mark_chat_read_outlined,
        iconColor: _unsent > 0 ? AppColors.yellow : null,
        background: _unsent > 0 ? AppColors.night : Colors.white,
        foreground: _unsent > 0 ? AppColors.yellow : AppColors.navy,
        borderColor: _unsent > 0 ? null : AppColors.line,
        height: 52,
        fontSize: 15,
        onPressed: _openGuides,
      ),
      // 승인 취소: 안내문 보내기 전 운행만 (보낸 운행은 서버가 그대로 둠)
      if (plan.approvedLegCount > 0 && !plan.byManager)
        Center(
          child: TextButton.icon(
            onPressed: _working ? null : () => _unapprove(plan),
            icon: const Icon(Icons.undo, color: AppColors.red, size: 20),
            label: const Text('승인 취소 (안내문 보내기 전 운행만)',
                style: TextStyle(color: AppColors.red, fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ),
      if (_repo.isServer && !plan.isApproved)
        Center(
          child: TextButton.icon(
            onPressed: _working ? null : _createPlan,
            icon: const Icon(Icons.refresh, color: AppColors.navy, size: 20),
            label: const Text('예약이 바뀌었으면 계획 다시 만들기',
                style: TextStyle(color: AppColors.navy, fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ),
    ];
  }

  /// 제한 해제: 메모를 한 줄 적고 해제 (서버가 해제한 운영자·메모를 기록함)
  Future<void> _clearFlag(Map<String, dynamic> f) async {
    final name = (f['name'] ?? '이').toString();
    final ctrl = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$name 어르신 제한 해제'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('메모', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                autofocus: true,
                minLines: 2,
                maxLines: 4,
                style: const TextStyle(fontSize: 14),
                decoration: const InputDecoration(hintText: '예) 보호자와 통화 완료, 다른 병원 영수증을 잘못 올림'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.night, foregroundColor: AppColors.yellow),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('해제'),
          ),
        ],
      ),
    );
    if (note == null || !mounted) return;
    if (note.trim().isEmpty) {
      showNote(context, '메모를 한 줄 적어 주세요.');
      return;
    }
    await _run(() => _repo.clearReceiptFlag(f['user_id'].toString(), note),
        done: '$name 어르신 제한을 해제했어요.', local: () => _flags = [..._flags]..remove(f));
  }

  /// 남용 방지 ③: 영수증의 병원·날짜가 예약과 반복해서 안 맞은 어르신 (A abuse.py)
  List<Widget> _flagsTab(List<Map<String, dynamic>> flags) {
    const about = NoticeLine(
      '영수증은 또렷한데 병원·날짜가 예약과 여러 번 안 맞은 어르신이에요. '
      '이분이 넣은 예약은 "확인 필요"로 와요. 보호자와 통화하는 등 사정을 확인한 뒤 해제해 주세요.',
      title: '자동으로 막지 않아요',
      tone: Tone.warn,
    );
    if (!_repo.isServer) {
      return const [about, SizedBox(height: 12), CenterMessage(text: '로그인하면 서버의 목록을 볼 수 있어요')];
    }
    if (flags.isEmpty) {
      return const [about, SizedBox(height: 12), CenterMessage(text: '검토할 어르신이 없어요')];
    }
    return [
      about,
      const SizedBox(height: 14),
      for (final f in flags) ...[
        _FlagCard(flag: f, busy: _working, onClear: () => _clearFlag(f)),
        const SizedBox(height: 14),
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
        style: TextStyle(fontSize: 13, height: 1.45, color: AppColors.sub),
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
        const SizedBox(height: 14),
      ],
    ];
  }
}

/// 이용 제한 검토 카드: [!] 이름 어르신 [이용 제한 검토] · 몇 번 안 맞았는지 · 기록 · [제한 해제]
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
    final name = (flag['name'] ?? '').toString();
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconDot(icon: Icons.warning_amber_rounded, tone: Tone.danger),
              const SizedBox(width: 12),
              Expanded(
                child: Text(name.isEmpty ? '(이름 없음)' : '$name 어르신',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
              const Tag.danger('이용 제한 검토'),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '최근 $days일 동안 영수증이 예약과 $count번 안 맞았어요 (기준 $limit번)'
            '${since.isEmpty ? '' : ' · $since부터'}',
            style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.sub),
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
          const SizedBox(height: 14),
          PillButton(
            label: '제한 해제',
            icon: Icons.lock_open,
            iconColor: AppColors.yellow,
            background: AppColors.night,
            foreground: AppColors.yellow,
            height: 52,
            fontSize: 16,
            onPressed: busy ? null : onClear,
          ),
        ],
      ),
    );
  }
}

/// 계획 카드 안 차량 한 대: 구분선 · "1호차  운행 3번 · 07:30 첫 출발 · 동행 1명" · 운행 줄(오른쪽 체크 칸)
class _VehicleRows extends StatelessWidget {
  final Vehicle vehicle;
  final Plan plan; // 운행별 승인 여부 확인용
  final Set<String> selected; // 운영자가 고른 운행
  final void Function(String tripId)? onToggle; // null 이면 고르기 없음

  const _VehicleRows({
    required this.vehicle,
    required this.plan,
    required this.selected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 26),
        Row(
          children: [
            Text(vehicleLabel(v.id), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            if (v.isSpare) ...[const SizedBox(width: 6), const Tag.warn('예비')],
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '운행 ${v.legs.length}번 · ${formatHm(v.firstDepart)} 첫 출발 · 동행 ${v.companionCount}명',
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 13, color: AppColors.sub),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        for (final leg in v.legs)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: (onToggle == null || plan.isLegApproved(leg)) ? null : () => onToggle!(leg.tripId),
            child: Row(
              children: [
                SizedBox(
                  width: 50,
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
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      '${formatHm(leg.departTime)}→${formatHm(leg.arriveTime)}  '
                      '${leg.stops.map((s) => '${placeArea(s.name)}(${s.passengers.map((p) => p.displayName).join(', ')})').join(' · ')}',
                      style: const TextStyle(fontSize: 13, height: 1.45),
                    ),
                  ),
                ),
                if (plan.isLegApproved(leg))
                  const Padding(padding: EdgeInsets.only(left: 6), child: Tag.done('승인됨'))
                else if (onToggle != null)
                  CheckBox30(value: selected.contains(leg.tripId), onChanged: (_) => onToggle!(leg.tripId))
                else
                  const Padding(padding: EdgeInsets.only(left: 6), child: Tag.warn('승인 전')),
              ],
            ),
          ),
      ],
    );
  }
}

/// 확인 필요 예약 카드 (DESIGN_v2 4-7): 이름 어르신 + [신뢰도] / 병원 · 날짜 / 확인할 점 / [수정][취소][맞아요, 확정]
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
    final pct = (r.confidence * 100).round();
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r.patientName.isNotEmpty ? '${r.patientName} 어르신' : '예약 ${r.docType}',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              if (r.date.isEmpty) const Tag.warn('날짜를 못 읽었어요') else Tag.warn('신뢰도 $pct%'),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  [
                    r.hospital.isNotEmpty ? r.hospital : '병원 정보 없음',
                    if (r.pickupStop.isNotEmpty) placeArea(stopName(r.pickupStop)),
                    if (r.department.isNotEmpty) r.department,
                  ].join(' · '),
                  style: const TextStyle(fontSize: 14, color: AppColors.sub),
                ),
              ),
              Text(
                r.date.isEmpty ? '—' : '${formatShortDate(r.date)} ${formatHm(r.time)}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          if (r.needCompanion || r.prep.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              [if (r.needCompanion) '보호자 동행 필요', if (r.prep.isNotEmpty) '준비: ${r.prep.join(', ')}'].join(' · '),
              style: const TextStyle(fontSize: 13, color: AppColors.sub),
            ),
          ],
          // 어르신이 올린 예약증 사진 (있을 때만, 누르면 크게)
          if (r.photoUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            UploadedPhoto(path: r.photoUrl),
          ],
          const SizedBox(height: 10),
          NoticeLine(
            r.checkReasons.isEmpty
                ? '확인할 점: 판독 신뢰도가 낮아요 ($pct%)'
                : '확인할 점: ${r.checkReasons.join(', ')}',
            tone: Tone.warn,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: PillButton(
                  label: '수정',
                  background: Colors.white,
                  foreground: AppColors.ink,
                  borderColor: AppColors.line,
                  height: 46,
                  fontSize: 14,
                  onPressed: busy ? null : onEdit,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: PillButton(
                  label: '취소',
                  background: Colors.white,
                  foreground: AppColors.red,
                  borderColor: AppColors.line,
                  height: 46,
                  fontSize: 14,
                  onPressed: busy ? null : onCancel,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: PillButton(
                  label: '맞아요, 확정',
                  height: 46,
                  fontSize: 14,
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

/// 접수된 예약 (운영자 운행 계획 탭)
/// 계획 짜기 전: 그날 들어온 예약 전부 (확인 필요가 아니어도)
/// 계획 짠 뒤(assigned 있음): 한 줄씩 + 배차에 들어갔는지 [배차]/[빠짐] → 다시 확인용. 전체 승인하면 안 보임
class _ReceivedCard extends StatelessWidget {
  final List<Reservation> items;
  final Set<String>? assigned;
  final bool late; // 승인 뒤에 새로 들어와 차에 안 탄 예약만
  final VoidCallback onCheckTap;
  final ValueChanged<Reservation>? onManage; // 줄을 누르면 고치기·취소

  const _ReceivedCard(
      {required this.items, this.assigned, this.late = false, required this.onCheckTap, this.onManage});

  @override
  Widget build(BuildContext context) {
    final live = items.where((r) => !r.isCancelled).toList();
    final cancelled = items.length - live.length;
    final needCheck = live.where((r) => r.status == '확인 필요').length;
    final companion = live.where((r) => r.needCompanion).length;
    // 예약 번호가 없는 것(체험 데이터)은 배차 여부를 따지지 않음
    final out = assigned == null ? 0 : live.where((r) => r.id.isNotEmpty && !assigned!.contains(r.id)).length;
    return SoftCard(
      borderColor: late ? AppColors.red : AppColors.line,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(late ? '승인 뒤 들어온 예약' : assigned == null ? '접수된 예약' : '접수된 예약 다시 보기',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              Tag.info('${live.length}건'),
              const Spacer(),
              if (companion > 0) Tag.warn('동행 $companion'),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              if (late)
                '차에 안 탔어요. 확인 필요 탭에서 보고 전화 안내·대체 수단을 정해 주세요'
              else if (assigned != null)
                out > 0 ? '배차에서 빠진 예약 $out건' : '모든 예약이 배차에 들어갔어요',
              if (needCheck > 0) '확인 필요 $needCheck건',
              if (cancelled > 0) '취소 $cancelled건',
            ].join(' · ').ifEmpty('계획을 만들기 전에 이 날 들어온 예약을 확인해요'),
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: out > 0 ? AppColors.red : AppColors.sub),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const Text('이 날 접수된 예약이 없어요',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.sub)),
          for (final r in items)
            _ReceivedLine(
              r: r,
              assigned: assigned == null || r.isCancelled || r.id.isEmpty ? null : assigned!.contains(r.id),
              onCheckTap: onCheckTap,
              onManage: onManage,
            ),
        ],
      ),
    );
  }
}

/// 한 줄: 10:30  김순자 어르신 · 문막  [동행] [확인 필요]/[배차]/[빠짐]/[취소]
class _ReceivedLine extends StatelessWidget {
  final Reservation r;
  final bool? assigned; // null: 계획 전이거나 취소
  final VoidCallback onCheckTap;
  final ValueChanged<Reservation>? onManage;

  const _ReceivedLine({required this.r, required this.assigned, required this.onCheckTap, this.onManage});

  @override
  Widget build(BuildContext context) {
    final off = r.isCancelled;
    final who = r.patientName.isNotEmpty ? '${r.patientName} 어르신' : '이름 없음';
    final place = r.pickupStop.isNotEmpty ? placeArea(stopName(r.pickupStop)) : '';
    final check = r.status == '확인 필요';
    final tags = <Widget>[
      if (r.needCompanion && !off) const Tag.warn('동행'),
      if (off)
        const Tag(text: '취소', background: Color(0xFFE9ECF1), foreground: AppColors.sub)
      else if (check)
        const Tag.danger('확인 필요')
      else if (assigned == true)
        const Tag.done('배차')
      else if (assigned == false)
        const Tag.danger('빠짐'),
    ];
    return InkWell(
      onTap: off
          ? null
          : onManage != null
              ? () => onManage!(r)
              : (check ? onCheckTap : null),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
        child: Row(
          children: [
            SizedBox(
              width: 50,
              child: Text(r.time.isEmpty ? '--:--' : formatHm(r.time),
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: off ? AppColors.sub : AppColors.navy,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            Expanded(
              child: Text(
                place.isEmpty ? who : '$who · $place',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: off ? AppColors.sub : AppColors.ink,
                  decoration: off ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            for (final t in tags) Padding(padding: const EdgeInsets.only(left: 4), child: t),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

