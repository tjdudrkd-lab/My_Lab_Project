import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../models/guide.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/open_link.dart';

/// 운영자: 그날 만들어진 안내문 확인 (어르신·보호자·기사별)
/// AI 운영 매니저 계획은 승인 전에 안내문이 이미 있어서, 승인 전에 여기서 검토함
/// 보내기 전 안내문은 글을 고칠 수 있고(처음 글은 서버가 보관), 사람마다 운영자 메모를 남길 수 있음
/// (메모는 운영자끼리만 봄. 서버: backend/operator_tools.py)
class OperatorGuidesScreen extends StatefulWidget {
  final Plan plan;

  const OperatorGuidesScreen({super.key, required this.plan});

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
  Map<String, String> _memos = {}; // 예약 번호 → 운영자 메모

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
        if (snap.connectionState != ConnectionState.done) {
          body = const [CenterMessage()];
        } else if (snap.hasError) {
          body = [CenterMessage(text: _errorText(snap.error!))];
        } else {
          body = _content(snap.data ?? const []);
        }
        return AppPage(
          top: AppTopBar(title: '${formatShortDate(widget.plan.date)} 안내문'),
          children: body,
        );
      },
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

    final aiCount = guides.where((g) => g.byAi).length;
    final changed = guides.where((g) => g.type == '변경안내').length;
    final edited = guides.where((g) => g.edited).length;

    return [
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
                aiCount > 0 ? 'AI 작성 $aiCount건' : '정해진 틀로 작성',
                if (changed > 0) '변경 안내 $changed건',
                if (edited > 0) '운영자가 고침 $edited건',
                widget.plan.isApproved ? '승인됨' : '승인 전 (아직 안 보냄)',
              ].join(' · '),
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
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
  final String memo; // 운영자 메모 (없으면 빈 칸)
  final VoidCallback onMemo;
  final void Function(Guide) onEdit;
  final void Function(Guide) onOriginal;
  final List<Guide> guides;
  final VoidCallback? onTicket;

  const _GuideCard({
    required this.rider,
    required this.memo,
    required this.onMemo,
    required this.onEdit,
    required this.onOriginal,
    required this.guides,
    required this.onTicket,
  });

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
                      g.byAi ? 'AI 작성' : '정해진 틀',
                      if (g.edited) '운영자가 고침',
                      if (!g.canEdit) '보냄',
                    ].join(' · '),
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
