import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../models/guide.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/open_link.dart';
import '../widgets/stat_box.dart';

/// 운영자: 그날 만들어진 안내문 확인 → 고치기 → [안내문 보내기] (어르신·보호자·기사별)
/// 운행을 승인하면 이 화면으로 옴. [보내기]를 누르기 전에는 어르신·보호자·기사 알림함에 안 감.
/// 승인한 운행 탑승자의 안내문만 보낼 수 있고, 보낸 안내문은 못 고침 (서버: backend/operator_tools.py)
/// - 위 날짜 알약으로 다른 날 안내문 보기
/// - 안내문마다 오른쪽 체크 칸: 고르면 그것만 보냄 (못 보낸 것 다시, 이미 보낸 것도 한 번 더 보낼 수 있음)
/// AI 운영 매니저 계획은 매니저 승인 때 같이 보내짐
/// 사람마다 운영자 메모를 남길 수 있음 (운영자끼리만 봄)
/// 디자인: DESIGN_v2 4-8 (숫자 칸 3개 · 안내 줄 · 흰 카드 · 맨 아래 night 보내기)
class OperatorGuidesScreen extends StatefulWidget {
  final Plan plan;
  final bool justApproved; // 방금 승인하고 들어왔으면 위에 안내

  const OperatorGuidesScreen({super.key, required this.plan, this.justApproved = false});

  @override
  State<OperatorGuidesScreen> createState() => _OperatorGuidesScreenState();
}

/// 예약 한 건의 운행 정보 (이름·탄 곳·시각)
class _Rider {
  final String name;
  final String stop;
  final String time;
  final String vehicle;

  const _Rider(this.name, this.stop, this.time, this.vehicle);
}

class _OperatorGuidesScreenState extends State<OperatorGuidesScreen> {
  final _repo = ReservationRepository();
  late Plan? _plan = widget.plan; // 날짜 알약으로 바꾸면 그 날 계획 (없으면 null)
  late String _date = widget.plan.date;
  late Future<List<Guide>> _guides;
  String _filter = 'all'; // all / senior / guardian / driver
  bool _working = false;
  bool _sending = false;
  Map<String, String> _memos = {}; // 예약 번호 → 운영자 메모
  final Set<String> _picked = {}; // 고른 안내문 "예약번호|대상"

  /// 승인된 운행에 탄 사람 (이 사람들 안내문만 보낼 수 있음)
  Set<String> get _approved {
    final plan = _plan;
    if (plan == null) return const {};
    return {
      for (final l in plan.legs.where(plan.isLegApproved))
        for (final s in l.stops)
          for (final p in s.passengers) p.reservationId,
    };
  }

  static String _key(Guide g) => '${g.reservationId}|${g.target}';

  List<Guide> _waiting(List<Guide> guides) {
    final ok = _approved;
    return [for (final g in guides) if (g.waiting && ok.contains(g.reservationId)) g];
  }

  /// 체크 칸으로 고를 수 있는 안내문: 승인한 운행의 전날안내 (안 보낸 것 · 못 보낸 것 · 이미 보낸 것 다시)
  bool _pickable(Guide g) =>
      _approved.contains(g.reservationId) && g.needsSend && (g.waiting || g.sendStatus == '못 보냄' || g.isSent);

  void _togglePick(Guide g) => setState(() {
        if (!_picked.remove(_key(g))) _picked.add(_key(g));
      });

  /// 날짜 알약: 다른 날 안내문으로
  Future<void> _setDate(String date) async {
    setState(() {
      _date = date;
      _picked.clear();
      _memos = {};
      _guides = _loadDay(date);
    });
    _loadMemos();
  }

  Future<List<Guide>> _loadDay(String date) async {
    final plan = await _repo.getPlan(date);
    if (mounted) setState(() => _plan = plan);
    if (plan == null) return const [];
    return _repo.getGuides(date);
  }

  /// [안내문 보내기]: 고른 게 있으면 그것만, 없으면 안 보낸 것 전부. 한 번 더 묻고 보냄 → 결과 (못 보낸 것은 전화 안내)
  Future<void> _send(List<Guide> guides) async {
    final picked = [for (final g in guides) if (_picked.contains(_key(g)) && _pickable(g)) g];
    final list = picked.isNotEmpty ? picked : _waiting(guides);
    if (list.isEmpty || _sending) return;
    final again = list.where((g) => g.isSent).length;
    int count(String t) => list.where((g) => g.target == t).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(picked.isNotEmpty ? '고른 안내문 ${list.length}건을 보낼까요?' : '안내문 ${list.length}건을 보낼까요?'),
        content: Text(
          '어르신 ${count('senior')} · 보호자 ${count('guardian')} · 기사 ${count('driver')}\n'
          '${again > 0 ? '이미 보낸 $again건은 한 번 더 가요.\n' : ''}'
          '보낸 뒤에는 고칠 수 없어요.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.night, foregroundColor: AppColors.yellow),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('보내기'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _sending = true);
    try {
      final res = await _repo.sendGuides(
        _date,
        items: [for (final g in picked) (reservationId: g.reservationId, target: g.target)],
        resend: again > 0,
      );
      _picked.clear();
      if (!mounted) return;
      final names = _riders();
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(res.failed.isEmpty ? '${res.sent}건 보냈어요' : '${res.sent}건 보냈어요 · ${res.failed.length}건 못 보냄'),
          content: SingleChildScrollView(
            child: Text(
              res.failed.isEmpty
                  ? '어르신·보호자·기사 알림함에서 볼 수 있어요.'
                  : '못 보낸 안내는 전화로 알려 주세요.\n\n${[
                      for (final f in res.failed)
                        '· ${names[f['reservation_id']]?.name ?? f['reservation_id']} 어르신 '
                            '${Guide.targetLabels[f['target']] ?? f['target']}: ${f['detail']}',
                    ].join('\n')}',
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('확인'))],
        ),
      );
      _reload();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _guides = _repo.getGuides(widget.plan.date);
    _loadMemos();
  }

  Future<void> _loadMemos() async {
    try {
      final m = await _repo.getMemos(_date);
      if (mounted) setState(() => _memos = m);
    } catch (_) {
      // 메모를 못 불러와도 안내문은 보여줌
    }
  }

  /// 여러 줄 글 고치기 창. 저장 누르면 글, 취소면 null
  Future<String?> _textDialog({
    required String title,
    required String initial,
    required String hint,
    String? note,
    int lines = 8,
  }) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (note != null) ...[
                Text(note, style: const TextStyle(fontSize: 13, color: AppColors.sub)),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: ctrl,
                autofocus: true,
                minLines: 3,
                maxLines: lines,
                style: const TextStyle(fontSize: 14, height: 1.5),
                decoration: InputDecoration(hintText: hint),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('저장')),
        ],
      ),
    ); // 창 닫히는 동안에도 글 칸이 쓰므로 controller 는 바로 버리지 않음
  }

  Future<void> _editGuide(Guide g) async {
    final text = await _textDialog(
      title: '${g.targetLabel} 안내문 고치기',
      initial: g.message,
      hint: '안내문 내용',
      note: '고친 글로 보내져요. 처음 글은 따로 보관돼요.',
      lines: 12,
    );
    if (text == null || text.trim() == g.message.trim() || !mounted) return;
    try {
      await _repo.editGuide(g, text);
      if (!mounted) return;
      showNote(context, '안내문을 고쳤어요.');
      _reload();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
    }
  }

  Future<void> _editMemo(String reservationId, String name) async {
    final old = _memos[reservationId] ?? '';
    final text = await _textDialog(
      title: '$name 어르신 운영자 메모',
      initial: old,
      hint: '예) 보호자 통화 완료, 휠체어 필요',
      note: '운영자끼리만 보는 메모예요. 어르신·보호자에게는 안 보내져요. 비우고 저장하면 지워져요.',
      lines: 5,
    );
    if (text == null || text.trim() == old || !mounted) return;
    try {
      await _repo.setMemo(_date, reservationId, text);
      if (!mounted) return;
      showNote(context, text.trim().isEmpty ? '메모를 지웠어요.' : '메모를 저장했어요.');
      await _loadMemos();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
    }
  }

  void _showOriginal(Guide g) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${g.targetLabel} 안내문 처음 글'),
        content: SingleChildScrollView(
          child: SelectableText(g.originalMessage, style: const TextStyle(fontSize: 14, height: 1.55)),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('닫기'))],
      ),
    );
  }

  void _reload() {
    setState(() {
      _guides = _repo.getGuides(_date);
    });
  }

  String _errorText(Object e) {
    if (e is UserMessage) return e.message;
    if (e is ApiException) return e.message;
    return '서버에 연결할 수 없어요. 백엔드가 켜져 있는지 확인해 주세요.';
  }

  /// 운행 계획에서 예약 번호 → 이름·탑승 정보
  Map<String, _Rider> _riders() {
    final map = <String, _Rider>{};
    for (final leg in (_plan?.legs ?? const <Leg>[]).where((l) => l.isOutbound)) {
      for (final s in leg.stops) {
        for (final p in s.passengers) {
          map[p.reservationId] = _Rider(p.displayName, s.name, s.time, leg.vehicle);
        }
      }
    }
    return map;
  }

  Future<void> _make() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await _repo.makeGuides(_date);
      if (!mounted) return;
      showNote(context, '안내문을 만들었어요.');
      _reload();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _openTicket(String reservationId) async {
    showNote(context, '탑승권을 만들고 있어요…');
    try {
      final files = await _repo.ticketFilesFor(_date, reservationId);
      if (!mounted) return;
      final url = files.ticketUrl;
      if (url == null) {
        showNote(context, '탑승권 파일을 만들지 못했어요');
        return;
      }
      await openLink(context, url);
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Guide>>(
      future: _guides,
      builder: (context, snap) {
        final List<Widget> body;
        Widget? bottom;
        if (snap.connectionState != ConnectionState.done) {
          body = const [CenterMessage()];
        } else if (snap.hasError) {
          body = [CenterMessage(text: _errorText(snap.error!))];
        } else if (_plan == null) {
          body = [CenterMessage(text: '${formatShortDate(_date)} 운행 계획이 없어요')];
        } else {
          final guides = snap.data ?? const <Guide>[];
          body = _content(guides);
          if (guides.isNotEmpty) bottom = _sendButton(guides);
        }
        return AppPage(
          top: AppTopBar(
            title: '안내문',
            trailing: DatePill(date: _date, onPicked: (_sending || _working) ? null : _setDate),
          ),
          children: body,
          bottom: bottom,
        );
      },
    );
  }

  /// 아래 [안내문 보내기 (N건)] (night + 노란 글자) / 고른 게 있으면 [고른 안내문 보내기 (N건)] / 없으면 상태만
  Widget _sendButton(List<Guide> guides) {
    final picked = guides.where((g) => _picked.contains(_key(g)) && _pickable(g)).length;
    final n = picked > 0 ? picked : _waiting(guides).length;
    final ok = _approved;
    final sentAll = guides.where((g) => g.needsSend && ok.contains(g.reservationId)).every((g) => !g.waiting);
    return PillButton(
      label: _sending
          ? '보내는 중…'
          : picked > 0
              ? '고른 안내문 보내기 ($picked건)'
              : n > 0
                  ? '안내문 보내기 ($n건)'
                  : ok.isEmpty
                      ? '운행을 승인하면 보낼 수 있어요'
                      : sentAll
                          ? '승인한 운행 안내문은 모두 보냈어요'
                          : '보낼 안내문이 없어요',
      icon: n > 0 ? Icons.send : Icons.check_circle,
      iconColor: AppColors.yellow,
      background: AppColors.night,
      foreground: AppColors.yellow,
      onPressed: (n == 0 || _sending) ? null : () => _send(guides),
    );
  }

  List<Widget> _content(List<Guide> guides) {
    if (guides.isEmpty) {
      return [
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('아직 만들어진 안내문이 없어요',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(
                (_plan?.isApproved ?? false)
                    ? '아래 버튼으로 어르신·보호자·기사 안내문을 만들어요.'
                    : '승인하면 자동으로 만들어져요. 승인 전에 미리 보려면 지금 만들어도 돼요.',
                style: const TextStyle(fontSize: 14, color: AppColors.sub),
              ),
              const SizedBox(height: 12),
              PillButton(
                label: _working ? '만드는 중…' : '안내문 만들기',
                icon: Icons.edit_note,
                height: 52,
                fontSize: 17,
                onPressed: _working ? null : _make,
              ),
            ],
          ),
        ),
      ];
    }

    final riders = _riders();
    // 예약별로 묶기 (탑승 시각 순)
    final byRes = <String, Map<String, Guide>>{};
    for (final g in guides) {
      byRes.putIfAbsent(g.reservationId, () => {})[g.target] = g;
    }
    final ids = byRes.keys.toList()
      ..sort((a, b) => (riders[a]?.time ?? '99').compareTo(riders[b]?.time ?? '99'));

    final approved = _approved;
    final waiting = _waiting(guides).length;
    final sent = guides.where((g) => g.isSent).length;
    final failed = guides.where((g) => g.sendStatus == '못 보냄').length;
    final notApproved = ids.where((id) => !approved.contains(id)).length;

    return [
      // 요약 숫자 칸 (DESIGN_v2 P4)
      StatRow([
        StatBox(label: '대상', value: '${ids.length}명'),
        StatBox(label: '보낼 안내문', value: '$waiting건', highlight: waiting > 0),
        StatBox(label: '보낸 안내문', value: '$sent건'),
      ]),
      const SizedBox(height: 12),
      // 보내기 전 안내
      if (waiting > 0) ...[
        NoticeLine(
          widget.justApproved
              ? '승인했어요. 아직 안내문은 안 보냈어요. 고칠 곳이 있으면 [고치기]로 고친 뒤 보내 주세요.'
              : '아직 안 보낸 안내문이 있어요. 고칠 곳이 있으면 [고치기]로 고친 뒤 보내 주세요.',
          tone: Tone.warn,
        ),
        const SizedBox(height: 8),
      ],
      if (failed > 0) ...[
        NoticeLine('못 보낸 안내문 $failed건은 전화로 알려 주세요. 체크해서 다시 보낼 수도 있어요.', tone: Tone.danger),
        const SizedBox(height: 8),
      ],
      if (notApproved > 0) ...[
        NoticeLine('승인 전 운행 $notApproved명은 운행을 승인한 뒤 보낼 수 있어요.', tone: Tone.info),
        const SizedBox(height: 8),
      ],
      const Padding(
        padding: EdgeInsets.only(top: 2, bottom: 10),
        child: Text('안내문 오른쪽 칸을 체크하면 고른 것만 보내요. 이미 보낸 안내문도 다시 보낼 수 있어요.',
            style: TextStyle(fontSize: 13, height: 1.45, color: AppColors.sub)),
      ),
      // 대상 고르기
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChipButton(
            label: '전체',
            small: true,
            selected: _filter == 'all',
            onTap: () => setState(() => _filter = 'all'),
          ),
          for (final t in Guide.targets)
            ChoiceChipButton(
              label: Guide.targetLabels[t]!,
              small: true,
              selected: _filter == t,
              onTap: () => setState(() => _filter = t),
            ),
        ],
      ),
      const SizedBox(height: 14),
      for (final id in ids) ...[
        _GuideCard(
          rider: riders[id],
          approved: approved.contains(id),
          picked: _picked,
          pickable: _pickable,
          onPick: _togglePick,
          memo: _memos[id] ?? '',
          onMemo: () => _editMemo(id, riders[id]?.name ?? '이 예약'),
          onEdit: _editGuide,
          onOriginal: _showOriginal,
          guides: [
            for (final t in Guide.targets)
              if ((_filter == 'all' || _filter == t) && byRes[id]![t] != null)
                byRes[id]![t]!,
          ],
          onTicket: _repo.isServer ? () => _openTicket(id) : null,
        ),
        const SizedBox(height: 12),
      ],
    ];
  }
}

/// 한 사람의 안내문 묶음
class _GuideCard extends StatelessWidget {
  final _Rider? rider;
  final bool approved; // 승인된 운행 탑승자인지 (아니면 아직 못 보냄)
  final Set<String> picked; // 고른 안내문 "예약번호|대상"
  final bool Function(Guide) pickable;
  final void Function(Guide) onPick;
  final String memo; // 운영자 메모 (없으면 빈 칸)
  final VoidCallback onMemo;
  final void Function(Guide) onEdit;
  final void Function(Guide) onOriginal;
  final List<Guide> guides;
  final VoidCallback? onTicket;

  const _GuideCard({
    required this.rider,
    required this.approved,
    required this.picked,
    required this.pickable,
    required this.onPick,
    required this.memo,
    required this.onMemo,
    required this.onEdit,
    required this.onOriginal,
    required this.guides,
    required this.onTicket,
  });

  /// 보낸 상태 한 마디: 보냄 21:30 / 못 보냄 / 보내기 전 / 승인 전 / 바로 보임(변경안내)
  String _status(Guide g) {
    if (g.isSent) {
      final t = DateTime.tryParse(g.sentAt)?.toLocal();
      return t == null ? '보냄' : '보냄 ${t.month}/${t.day} ${formatClock('${t.hour}:${t.minute.toString().padLeft(2, '0')}')}';
    }
    if (g.sendStatus == '못 보냄') return '못 보냄';
    if (g.sendStatus.isNotEmpty) return g.sendStatus; // AI 매니저: 승인 대기·반려 등
    if (!g.needsSend) return '바로 보임';
    return approved ? '보내기 전' : '승인 전';
  }

  @override
  Widget build(BuildContext context) {
    final r = rider;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r == null ? '계획에 없는 예약' : '${r.name} 어르신',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              if (!approved) ...[
                const Tag.warn('승인 전'),
                const SizedBox(width: 6),
              ],
              if (r != null) Tag.info(vehicleLabel(r.vehicle)),
            ],
          ),
          if (r != null)
            Text(
              '${formatHm(r.time)} ${r.stop} 승차',
              style: const TextStyle(fontSize: 13, color: AppColors.sub),
            ),
          const SizedBox(height: 8),
          // 운영자 메모 (운영자끼리만)
          if (memo.isNotEmpty)
            InkWell(
              onTap: onMemo,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: AppColors.yellowTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.sticky_note_2_outlined, size: 18, color: AppColors.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('운영자 메모 · $memo',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.4)),
                    ),
                    const Icon(Icons.edit, size: 16, color: AppColors.amber),
                  ],
                ),
              ),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onMemo,
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.add, size: 18, color: AppColors.amber),
                label: const Text('운영자 메모',
                    style: TextStyle(color: AppColors.amber, fontWeight: FontWeight.w800)),
              ),
            ),
          for (final g in guides) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                // 역할 태그: 어르신 info · 보호자 done · 기사 warn
                switch (g.target) {
                  'senior' => Tag.info(g.targetLabel),
                  'guardian' => Tag.done(g.targetLabel),
                  _ => Tag.warn(g.targetLabel),
                },
                if (g.sendStatus == '못 보냄') ...[const SizedBox(width: 6), const Tag.danger('못 보냄')],
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    [
                      g.type,
                      if (g.byAi) 'AI 작성',
                      if (g.edited) '운영자가 고침',
                      if (g.sendStatus != '못 보냄') _status(g),
                    ].where((t) => t.isNotEmpty).join(' · '),
                    style: TextStyle(
                        fontSize: 12,
                        color: g.edited ? AppColors.navy : AppColors.sub,
                        fontWeight: g.edited ? FontWeight.w800 : FontWeight.w600),
                  ),
                ),
                // 고르기 (고른 것만 보내기 · 다시 보내기)
                if (pickable(g))
                  CheckBox30(
                    value: picked.contains('${g.reservationId}|${g.target}'),
                    onChanged: (_) => onPick(g),
                  ),
              ],
            ),
            if (g.sendStatus == '못 보냄' && g.sendDetail.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text('못 보낸 이유: ${g.sendDetail}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.red)),
            ],
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(14),
              ),
              child: SelectableText(
                g.message,
                style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.sub),
              ),
            ),
            if ((g.edited && g.originalMessage.isNotEmpty) || g.canEdit) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (g.edited && g.originalMessage.isNotEmpty)
                    _SmallPill(label: '처음 글', onTap: () => onOriginal(g)),
                  if (g.canEdit) ...[
                    const SizedBox(width: 6),
                    _SmallPill(label: '고치기', icon: Icons.edit, onTap: () => onEdit(g)),
                  ],
                ],
              ),
            ],
          ],
          if (onTicket != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onTicket,
                icon: const Icon(Icons.picture_as_pdf_outlined, color: AppColors.navy),
                label: const Text('탑승권 PDF',
                    style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 작은 알약 버튼 (높이 36, 글자 13): "처음 글", "고치기"
class _SmallPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  const _SmallPill({required this.label, required this.onTap, this.icon});

  @override
  Widget build(BuildContext context) {
    const shape = StadiumBorder(side: BorderSide(color: AppColors.line, width: 2));
    return Material(
      color: Colors.white,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 14, color: AppColors.navy), const SizedBox(width: 4)],
              Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy)),
            ],
          ),
        ),
      ),
    );
  }
}
