import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/stops.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/open_link.dart';

/// 운영자 '접수 목록' 탭 (D, 12/7 서영)
/// - 배차가 아직 확정되지 않은 접수만: 계획 전 / 계획은 있는데 그 운행이 승인 전 / 승인된 계획에서 빠짐
///   (승인된 운행에 탄 예약·취소·지난 진료는 안 보임)
/// - 위: 달력 (늘 보임). 날짜 칸에 그날 남은 접수 건수
/// - 날짜를 누르면 아래에 그날 접수 목록 (진료 시각순, 사진 버튼)
/// 서버 GET /reservations/pending
class ReceivedCalendarTab extends StatefulWidget {
  final VoidCallback onCheckTap; // '확인 필요' 줄을 누르면 확인 필요 탭으로

  const ReceivedCalendarTab({super.key, required this.onCheckTap});

  @override
  State<ReceivedCalendarTab> createState() => _ReceivedCalendarTabState();
}

typedef _Item = ({Reservation r, String stage});

class _ReceivedCalendarTabState extends State<ReceivedCalendarTab> {
  final _repo = ReservationRepository();
  late Future<List<_Item>> _items = _repo.getPendingReservations();
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String? _picked; // 고른 날짜 "2026-12-08"
  bool _autoPicked = false;

  void _reload() => setState(() => _items = _repo.getPendingReservations());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<_Item>>(
      future: _items,
      builder: (context, snap) {
        final loading = snap.connectionState != ConnectionState.done;
        final items = snap.data ?? const <_Item>[];
        final byDate = <String, List<_Item>>{};
        for (final it in items) {
          byDate.putIfAbsent(it.r.date, () => []).add(it);
        }
        // 처음 열 때: 접수가 남은 가장 가까운 날을 골라 둠 (없으면 오늘)
        if (!loading && !_autoPicked) {
          _autoPicked = true;
          final first = byDate.keys.where((d) => d.isNotEmpty).toList()..sort();
          _picked = first.isNotEmpty ? first.first : ymd(DateTime.now());
          final d = DateTime.tryParse(_picked!);
          if (d != null) _month = DateTime(d.year, d.month);
        }
        final picked = _picked ?? ymd(DateTime.now());
        final dayItems = byDate[picked] ?? const <_Item>[];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    loading
                        ? '불러오는 중'
                        : items.isEmpty
                            ? '배차를 기다리는 접수가 없어요'
                            : '배차를 기다리는 접수 ${items.length}건 · ${byDate.length}일',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.sub),
                  ),
                ),
                IconButton(
                  tooltip: '새로 고침',
                  icon: const Icon(Icons.refresh, color: AppColors.navy),
                  onPressed: _reload,
                ),
              ],
            ),
            // 달력: 늘 보임
            SoftCard(
              child: _MonthCalendar(
                month: _month,
                picked: picked,
                counts: {for (final e in byDate.entries) e.key: e.value.length},
                onMonth: (m) => setState(() => _month = m),
                onPick: (d) => setState(() => _picked = d),
              ),
            ),
            const SizedBox(height: 12),
            if (snap.hasError)
              const CenterMessage(text: '접수 목록을 불러오지 못했어요. 새로 고침을 눌러 주세요.')
            else if (!loading)
              SoftCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('${formatShortDate(picked)} 접수',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 8),
                        Tag.info('${dayItems.length}건'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (dayItems.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('이 날 배차를 기다리는 접수가 없어요',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.sub)),
                      ),
                    for (final it in dayItems) _PendingLine(item: it, onCheckTap: widget.onCheckTap),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 한 달 달력. 일요일부터. 접수가 남은 날은 노란 점 + 건수, 고른 날은 남색
class _MonthCalendar extends StatelessWidget {
  final DateTime month;
  final String picked;
  final Map<String, int> counts;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<String> onPick;

  const _MonthCalendar({
    required this.month,
    required this.picked,
    required this.counts,
    required this.onMonth,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = first.weekday % 7; // 일요일=0
    final today = ymd(DateTime.now());
    final cells = <Widget>[
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= days; d++)
        () {
          final date = ymd(DateTime(month.year, month.month, d));
          final n = counts[date] ?? 0;
          final sel = date == picked;
          final past = date.compareTo(today) < 0;
          final wd = DateTime(month.year, month.month, d).weekday;
          final color = sel
              ? Colors.white
              : past
                  ? AppColors.faint
                  : wd == DateTime.sunday
                      ? AppColors.red
                      : AppColors.ink;
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onPick(date),
            child: Container(
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: sel ? AppColors.navy : null,
                borderRadius: BorderRadius.circular(12),
                border: date == today && !sel ? Border.all(color: AppColors.navy) : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('$d', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: color)),
                  const SizedBox(height: 2),
                  n > 0
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppColors.yellow,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('$n',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: AppColors.navy)),
                        )
                      : const SizedBox(height: 14),
                ],
              ),
            ),
          );
        }(),
    ];
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '이전 달',
              icon: const Icon(Icons.chevron_left, color: AppColors.navy),
              onPressed: () => onMonth(DateTime(month.year, month.month - 1)),
            ),
            Expanded(
              child: Text('${month.year}년 ${month.month}월',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            ),
            IconButton(
              tooltip: '다음 달',
              icon: const Icon(Icons.chevron_right, color: AppColors.navy),
              onPressed: () => onMonth(DateTime(month.year, month.month + 1)),
            ),
          ],
        ),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Text('일월화수목금토'[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: i == 0 ? AppColors.red : AppColors.sub)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 0.95,
          children: cells,
        ),
      ],
    );
  }
}

/// 한 줄: 10:00  김영감 어르신 · 흥업면  [계획 전]/[승인 전]/[배차 빠짐] [확인 필요] [동행] (사진)
class _PendingLine extends StatelessWidget {
  final _Item item;
  final VoidCallback onCheckTap;

  const _PendingLine({required this.item, required this.onCheckTap});

  @override
  Widget build(BuildContext context) {
    final r = item.r;
    final check = r.status == '확인 필요';
    final who = r.patientName.isNotEmpty ? '${r.patientName} 어르신' : '이름 없음';
    final sub = [
      if (r.hospital.isNotEmpty) r.hospital,
      if (r.pickupStop.isNotEmpty) placeArea(stopName(r.pickupStop)),
    ].join(' · ');
    return InkWell(
      onTap: check ? onCheckTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 52,
              child: Text(r.time.isEmpty ? '--:--' : formatHm(r.time),
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: AppColors.navy,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(who,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(sub, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.sub)),
                  ],
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      if (item.stage == '배차 빠짐') const Tag.danger('배차 빠짐') else Tag.info(item.stage.isEmpty ? '배차 전' : item.stage),
                      if (check) const Tag.danger('확인 필요'),
                      if (r.needCompanion) const Tag.warn('동행'),
                      if (r.submittedBy == 'family') const Tag.info('어르신·보호자'),
                    ],
                  ),
                ],
              ),
            ),
            if (r.photoUrl.isNotEmpty)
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
