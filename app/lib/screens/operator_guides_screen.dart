import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../models/guide.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/open_link.dart';

/// 운영자: 그날 만들어진 안내문 확인 → 고치기 → [안내문 보내기] (어르신·보호자·기사별)
/// 운행을 승인하면 이 화면으로 옴. [보내기]를 누르기 전에는 어르신·보호자·기사 알림함에 안 감.
/// 승인한 운행 탑승자의 안내문만 보낼 수 있고, 보낸 안내문은 못 고침 (서버: backend/operator_tools.py)
/// AI 운영 매니저 계획은 매니저 승인 때 같이 보내짐
/// 사람마다 운영자 메모를 남길 수 있음 (운영자끼리만 봄)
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
  late Future<List<Guide>> _guides;
  String _filter = 'all'; // all / senior / guardian / driver
  bool _working = false;
  bool _sending = false;
  Map<String, String> _memos = {}; // 예약 번호 → 운영자 메모

  /// 승인된 운행에 탄 사람 (이 사람들 안내문만 보낼 수 있음)
  late final Set<String> _approved = {
    for (final l in widget.plan.legs.where(widget.plan.isLegApproved))
      for (final s in l.stops)
        for (final p in s.passengers) p.reservationId,
  };

  List<Guide> _waiting(List<Guide> guides) =>
      [for (final g in guides) if (g.waiting && _approved.contains(g.reservationId)) g];

  /// [안내문 보내기]: 한 번 더 묻고 보냄 → 결과 (못 보낸 것은 전화 안내)
  Future<void> _send(List<Guide> guides) async {
    final list = _waiting(guides);
    if (list.isEmpty || _sending) return;
    int count(String t) => list.where((g) => g.target == t).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('안내문 ${list.length}건을 보낼까요?'),
        content: Text(
          '어르신 ${count('senior')} · 보호자 ${count('guardian')} · 기사 ${count('driver')}\n'
          '보낸 뒤에는 고칠 수 없어요.',
          style: const TextStyle(fontSize: 15, height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('보내기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _sending = true);
    try {
      final res = await _repo.sendGuides(widget.plan.date);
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
                        '· ${names[f['reservation_id']]?.name ?? f['reservation_id']} '
                            '${Guide.targetLabels[f['target']] ?? f['target']}: ${f['detail']}',
                    ].join('\n')}',
              style: const TextStyle(fontSize: 14, height: 1.5),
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
      final m = await _repo.getMemos(widget.plan.date);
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
                decoration: InputDecoration(
                  hintText: hint,
                  border: const OutlineInputBorder(),
                ),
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
      title: '$name 운영자 메모',
      initial: old,
      hint: '예) 보호자 통화 완료, 휠체어 필요',
      note: '운영자끼리만 보는 메모예요. 어르신·보호자에게는 안 보내져요. 비우고 저장하면 지워져요.',
      lines: 5,
    );
    if (text == null || text.trim() == old || !mounted) return;
    try {
      await _repo.setMemo(widget.plan.date, reservationId, text);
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
      _guides = _repo.getGuides(widget.plan.date);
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
    for (final leg in widget.plan.legs.where((l) => l.isOutbound)) {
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
      await _repo.makeGuides(widget.plan.date);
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
      final files = await _repo.ticketFilesFor(widget.plan.date, reservationId);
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
        } else {
          final guides = snap.data ?? const <Guide>[];
          body = _content(guides);
          if (guides.isNotEmpty) bottom = _sendButton(guides);
        }
        return AppPage(
          top: AppTopBar(title: '${formatShortDate(widget.plan.date)} 안내문'),
          children: body,
          bottom: bottom,
        );
      },
    );
  }

  /// 아래 [안내문 보내기 (N건)] / 보낼 것 없으면 상태만
  Widget _sendButton(List<Guide> guides) {
    final n = _waiting(guides).length;
    final sentAll = guides.where((g) => g.needsSend && _approved.contains(g.reservationId)).every((g) => !g.waiting);
    return PillButton(
      label: _sending
          ? '보내는 중…'
          : n > 0
              ? '안내문 보내기 ($n건)'
              : _approved.isEmpty
                  ? '운행을 승인하면 보낼 수 있어요'
                  : sentAll
                      ? '승인한 운행 안내문은 모두 보냈어요'
                      : '보낼 안내문이 없어요',
      icon: n > 0 ? Icons.send : Icons.check_circle,
      height: 60,
      fontSize: 18,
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
                widget.plan.isApproved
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

    final waiting = _waiting(guides).length;
    final sent = guides.where((g) => g.isSent).length;
    final failed = guides.where((g) => g.sendStatus == '못 보냄').length;
    final notApproved = ids.where((id) => !_approved.contains(id)).length;

    return [
      if (widget.justApproved && waiting > 0) ...[
        const _Banner(
          text: '승인했어요. 아직 안내문은 안 보냈어요.\n'
              '고칠 곳이 있으면 [고치기]로 고친 뒤 아래 [안내문 보내기]를 눌러 주세요.',
        ),
        const SizedBox(height: 12),
      ],
      // 요약
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.navy,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${ids.length}명 · 안내문 ${guides.length}건',
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white),
            ),
            const SizedBox(height: 4),
            Text(
              [
                if (waiting > 0) '보낼 안내문 $waiting건' else if (sent > 0) '보낸 안내문 $sent건',
                if (waiting > 0 && sent > 0) '보냄 $sent건',
                if (failed > 0) '못 보냄 $failed건 (전화 안내)',
                if (notApproved > 0) '승인 전 운행 $notApproved명은 승인 뒤 보내요',
              ].join('\n'),
              style: const TextStyle(
                  fontSize: 14, height: 1.45, fontWeight: FontWeight.w700, color: Colors.white),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      // 대상 고르기
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChipButton(
            label: '전체',
            selected: _filter == 'all',
            onTap: () => setState(() => _filter = 'all'),
          ),
          for (final t in Guide.targets)
            ChoiceChipButton(
              label: Guide.targetLabels[t]!,
              selected: _filter == t,
              onTap: () => setState(() => _filter = t),
            ),
        ],
      ),
      const SizedBox(height: 14),
      for (final id in ids) ...[
        _GuideCard(
          rider: riders[id],
          approved: _approved.contains(id),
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
  final String memo; // 운영자 메모 (없으면 빈 칸)
  final VoidCallback onMemo;
  final void Function(Guide) onEdit;
  final void Function(Guide) onOriginal;
  final List<Guide> guides;
  final VoidCallback? onTicket;

  const _GuideCard({
    required this.rider,
    required this.approved,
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
                  r?.name ?? '계획에 없는 예약',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                ),
              ),
              if (!approved) ...[
                const Tag(text: '승인 전', background: AppColors.background, foreground: AppColors.sub),
                const SizedBox(width: 6),
              ],
              if (r != null)
                Tag(
                  text: vehicleLabel(r.vehicle),
                  background: AppColors.navy,
                  foreground: Colors.white,
                ),
            ],
          ),
          if (r != null)
            Text(
              '${formatHm(r.time)} ${r.stop} 승차',
              style: const TextStyle(fontSize: 14, color: AppColors.sub),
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
                Tag(
                  text: g.targetLabel,
                  background: g.target == 'senior'
                      ? AppColors.yellow
                      : g.target == 'guardian'
                          ? AppColors.navyTint
                          : AppColors.background,
                  foreground: AppColors.ink,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    [
                      g.type,
                      if (g.byAi) 'AI 작성',
                      if (g.edited) '운영자가 고침',
                      _status(g),
                    ].where((t) => t.isNotEmpty).join(' · '),
                    style: TextStyle(
                        fontSize: 12,
                        color: g.edited ? AppColors.navy : AppColors.sub,
                        fontWeight: g.edited ? FontWeight.w800 : FontWeight.w400),
                  ),
                ),
                if (g.edited && g.originalMessage.isNotEmpty)
                  TextButton(
                    onPressed: () => onOriginal(g),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    child: const Text('처음 글', style: TextStyle(fontSize: 12, color: AppColors.sub)),
                  ),
                if (g.canEdit)
                  TextButton.icon(
                    onPressed: () => onEdit(g),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.edit, size: 16, color: AppColors.navy),
                    label: const Text('고치기',
                        style: TextStyle(fontSize: 13, color: AppColors.navy, fontWeight: FontWeight.w800)),
                  ),
              ],
            ),
            if (g.sendStatus == '못 보냄' && g.sendDetail.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('못 보냄: ${g.sendDetail}',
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
                style: const TextStyle(fontSize: 14, height: 1.55),
              ),
            ),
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

/// 위쪽 노란 안내 한 줄
class _Banner extends StatelessWidget {
  final String text;

  const _Banner({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.yellowTint, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info, color: AppColors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 14, height: 1.45, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
