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

  @override
  void initState() {
    super.initState();
    _guides = _repo.getGuides(widget.plan.date);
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
  final List<Guide> guides;
  final VoidCallback? onTicket;

  const _GuideCard({
    required this.rider,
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
                Text(
                  [g.type, g.byAi ? 'AI 작성' : '정해진 틀', if (g.sent) '보냄'].join(' · '),
                  style: const TextStyle(fontSize: 12, color: AppColors.sub),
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
