import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/stops.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/open_link.dart';

/// 운영자 '접수 목록' 탭: 들어온 예약을 날짜와 상관없이 쭉 모아 봄 (접수 시각 최신순, 접수한 날짜별로 묶음).
/// 한 줄: 접수 시각 · 어르신 이름 · 진료 날짜·시각 · 병원 · 타는 곳 · [올린 사람] [상태] [사진]
/// 위 칩: [다가오는 진료] (기본) / [지난 진료까지]
/// 서버 GET /reservations/log (D)
class ReceivedLogTab extends StatefulWidget {
  final VoidCallback onCheckTap; // '확인 필요' 줄을 누르면 확인 필요 탭으로

  const ReceivedLogTab({super.key, required this.onCheckTap});

  @override
  State<ReceivedLogTab> createState() => _ReceivedLogTabState();
}

class _ReceivedLogTabState extends State<ReceivedLogTab> {
  final _repo = ReservationRepository();
  bool _upcoming = true;
  late Future<List<Reservation>> _items = _repo.getReceivedLog(upcoming: _upcoming);

  void _reload({bool? upcoming}) => setState(() {
        if (upcoming != null) _upcoming = upcoming;
        _items = _repo.getReceivedLog(upcoming: _upcoming);
      });

  /// 접수 시각(UTC) → 이 기기 시각 (한국)
  static DateTime? _local(String iso) => iso.isEmpty ? null : DateTime.tryParse(iso)?.toLocal();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Reservation>>(
      future: _items,
      builder: (context, snap) {
        final head = Row(
          children: [
            ChoiceChipButton(label: '다가오는 진료', small: true, selected: _upcoming, onTap: () => _reload(upcoming: true)),
            const SizedBox(width: 8),
            ChoiceChipButton(label: '지난 진료까지', small: true, selected: !_upcoming, onTap: () => _reload(upcoming: false)),
            const Spacer(),
            IconButton(
              tooltip: '새로 고침',
              icon: const Icon(Icons.refresh, color: AppColors.navy),
              onPressed: () => _reload(),
            ),
          ],
        );
        if (snap.connectionState != ConnectionState.done) {
          return Column(children: [head, const CenterMessage()]);
        }
        if (snap.hasError) {
          return Column(children: [head, const CenterMessage(text: '접수 목록을 불러오지 못했어요. 새로 고침을 눌러 주세요.')]);
        }
        final items = snap.data ?? const <Reservation>[];
        if (items.isEmpty) {
          return Column(children: [head, const CenterMessage(text: '접수된 예약이 없어요')]);
        }
        final live = items.where((r) => !r.isCancelled).toList();
        final check = live.where((r) => r.status == '확인 필요').length;
        final family = live.where((r) => r.submittedBy == 'family').length;
        final cancelled = items.length - live.length;

        // 접수한 날짜별로 묶기 (이미 최신순)
        final groups = <String, List<Reservation>>{};
        for (final r in items) {
          final t = _local(r.createdAt);
          final key = t == null ? '' : ymd(t);
          groups.putIfAbsent(key, () => []).add(r);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            const SizedBox(height: 4),
            Text(
              [
                '전체 ${live.length}건',
                if (family > 0) '어르신·보호자가 올림 $family건',
                if (check > 0) '확인 필요 $check건',
                if (cancelled > 0) '취소 $cancelled건',
              ].join(' · '),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.sub),
            ),
            const SizedBox(height: 10),
            for (final g in groups.entries) ...[
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(g.key.isEmpty ? '접수 시각 없음' : '${formatShortDate(g.key)} 접수',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 8),
                        Tag.info('${g.value.length}건'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final r in g.value) _LogLine(r: r, at: _local(r.createdAt), onCheckTap: widget.onCheckTap),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }
}

class _LogLine extends StatelessWidget {
  final Reservation r;
  final DateTime? at;
  final VoidCallback onCheckTap;

  const _LogLine({required this.r, required this.at, required this.onCheckTap});

  @override
  Widget build(BuildContext context) {
    final off = r.isCancelled;
    final check = r.status == '확인 필요';
    final who = r.patientName.isNotEmpty ? '${r.patientName} 어르신' : '이름 없음';
    final visit = [
      r.date.isEmpty ? '날짜 못 읽음' : '${formatShortDate(r.date)} ${r.time.isEmpty ? '' : formatHm(r.time)}'.trim(),
      if (r.hospital.isNotEmpty) r.hospital,
      if (r.pickupStop.isNotEmpty) placeArea(stopName(r.pickupStop)),
    ].join(' · ');
    final hm = at == null ? '' : '${at!.hour.toString().padLeft(2, '0')}:${at!.minute.toString().padLeft(2, '0')}';
    final grey = off ? AppColors.sub : AppColors.ink;
    return InkWell(
      onTap: check && !off ? onCheckTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 50,
              child: Text(hm.isEmpty ? '--:--' : hm,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: off ? AppColors.sub : AppColors.navy,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(who,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: grey,
                        decoration: off ? TextDecoration.lineThrough : null,
                      )),
                  const SizedBox(height: 2),
                  Text('진료 $visit',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: off ? AppColors.sub : AppColors.sub)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      if (r.submittedBy == 'family') const Tag.info('어르신·보호자'),
                      if (r.needCompanion && !off) const Tag.warn('동행'),
                      if (off)
                        const Tag(text: '취소', background: Color(0xFFE9ECF1), foreground: AppColors.sub)
                      else if (check)
                        const Tag.danger('확인 필요')
                      else
                        const Tag.done('확정'),
                    ],
                  ),
                ],
              ),
            ),
            if (r.photoUrl.isNotEmpty && !off)
              IconButton(
                tooltip: '올린 사진 보기',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.photo_outlined, color: AppColors.navy),
                onPressed: () => openLink(context, '${Api.baseUrl}${r.photoUrl}'),
              ),
          ],
        ),
      ),
    );
  }
}
