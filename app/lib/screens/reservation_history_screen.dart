import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 병원 예약 기록 (어르신·보호자 첫 화면 [병원 예약 기록])
/// 다가오는 예약(예정·노랑) 먼저, 그 아래 지난 기록(완료·파랑 / 취소·회색).
/// 탑승권 그림이 아니라 진료 날짜와 예약 요약만. 진료과는 안 보여 줌 (민감정보).
/// 보호자: 연결된 어르신이 여럿이면 위에 탭으로 나눔
class ReservationHistoryScreen extends StatefulWidget {
  final bool forGuardian;
  const ReservationHistoryScreen({super.key, required this.forGuardian});

  @override
  State<ReservationHistoryScreen> createState() => _ReservationHistoryScreenState();
}

class _ReservationHistoryScreenState extends State<ReservationHistoryScreen> {
  late final Future<List<({String name, List<Reservation> items})>> _groups;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _groups = ReservationRepository().getReservationHistory(forGuardian: widget.forGuardian);
  }

  String _errorText(Object e) {
    if (e is UserMessage) return e.message;
    if (e is ApiException) return e.message;
    return '기록을 불러오지 못했어요. 잠시 뒤 다시 열어 주세요.';
  }

  @override
  Widget build(BuildContext context) {
    const top = AppTopBar(title: '병원 예약 기록');
    return FutureBuilder(
      future: _groups,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const AppPage(top: top, children: [CenterMessage()]);
        }
        if (snap.hasError) {
          return AppPage(top: top, children: [CenterMessage(text: _errorText(snap.error!))]);
        }
        final groups = snap.data ?? const [];
        if (groups.isEmpty) {
          return const AppPage(top: top, children: [CenterMessage(text: '예약 기록이 없어요')]);
        }
        final tab = _tab < groups.length ? _tab : 0;
        final g = groups[tab];
        return AppPage(
          top: top,
          children: [
            if (groups.length > 1) ...[
              SegmentedTabs(
                labels: [for (final x in groups) '${x.name} 어르신'],
                selected: tab,
                onChanged: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: 16),
            ],
            ..._list(g.items),
          ],
        );
      },
    );
  }

  List<Widget> _list(List<Reservation> items) {
    final today = ymd(DateTime.now());
    String key(Reservation r) => '${r.date} ${r.time}';
    // 예정: 오늘 이후 + 취소 아님, 가까운 날 먼저
    final upcoming = items.where((r) => !r.isCancelled && r.date.compareTo(today) >= 0).toList()
      ..sort((a, b) => key(a).compareTo(key(b)));
    // 지난 기록: 나머지 (완료 + 취소), 최근 날 먼저
    final past = items.where((r) => !upcoming.contains(r)).toList()
      ..sort((a, b) => key(b).compareTo(key(a)));

    if (upcoming.isEmpty && past.isEmpty) {
      return const [
        SizedBox(height: 40),
        SoftCard(
          child: Column(
            children: [
              IconDot(icon: Icons.event_note_outlined, tone: Tone.info, size: 56),
              SizedBox(height: 14),
              Text('아직 병원 예약 기록이 없어요',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AppColors.ink)),
              SizedBox(height: 8),
              Text('[병원 가는 날]에서 진료 예약 서류를 찍으면\n여기에 날짜별로 쌓여요',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w600, color: AppColors.sub)),
            ],
          ),
        ),
      ];
    }
    return [
      SectionLabel('다가오는 예약 ${upcoming.length}건'),
      if (upcoming.isEmpty)
        const NoticeLine('다가오는 예약이 없어요. [병원 가는 날]에서 서류를 찍어 주세요', tone: Tone.info),
      for (final r in upcoming) _Row(r: r, kind: _Kind.planned),
      if (past.isNotEmpty) ...[
        const SizedBox(height: 18),
        SectionLabel('지난 기록 ${past.length}건'),
        for (final r in past) _Row(r: r, kind: r.isCancelled ? _Kind.cancelled : _Kind.done),
      ],
    ];
  }
}

enum _Kind { planned, done, cancelled }

/// 예약 한 줄: 날짜·시간 / 병원 / 서류 종류 · 동행 · 준비사항  + 오른쪽 상태 표시
class _Row extends StatelessWidget {
  final Reservation r;
  final _Kind kind;
  const _Row({required this.r, required this.kind});

  @override
  Widget build(BuildContext context) {
    final off = kind == _Kind.cancelled;
    final ink = off ? AppColors.sub : AppColors.ink;
    final summary = [
      if (r.docType.isNotEmpty) r.docType,
      if (r.needCompanion) '보호자 동행',
      ...r.prep,
    ].join(' · ');
    final tag = switch (kind) {
      _Kind.planned => const Tag.warn('예정'),
      _Kind.done => const Tag.info('완료'),
      _Kind.cancelled => const Tag(text: '취소', background: Color(0xFFE9ECF1), foreground: AppColors.sub),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        color: off ? AppColors.background : Colors.white,
        borderColor: kind == _Kind.planned ? AppColors.yellow : AppColors.line,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${formatShortDate(r.date)}${r.time.isEmpty ? '' : '  ${formatHm(r.time)}'}',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: ink,
                      decoration: off ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                tag,
              ],
            ),
            const SizedBox(height: 4),
            Text(r.hospital.isEmpty ? '원주세브란스기독병원' : r.hospital,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ink)),
            if (summary.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(summary,
                  style: const TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600, color: AppColors.sub)),
            ],
            if (kind == _Kind.planned && r.status == '확인 필요') ...[
              const SizedBox(height: 8),
              const NoticeLine('예약 내용을 직원이 확인하고 있어요', tone: Tone.warn),
            ],
          ],
        ),
      ),
    );
  }
}
