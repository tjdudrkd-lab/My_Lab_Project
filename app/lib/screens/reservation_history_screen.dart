import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/trip_builder.dart' show confirmDaysBefore;
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 병원 예약 기록 (어르신·보호자 첫 화면 [병원 예약 기록])
/// 다가오는 예약(예정·노랑) 먼저, 그 아래 지난 기록(완료·파랑 / 취소·회색).
/// 탑승권 그림이 아니라 진료 날짜와 예약 요약만. 진료과는 안 보여 줌 (민감정보).
/// 보호자: 연결된 어르신이 여럿이면 위에 탭으로 나눔
/// 예정 예약 상자 아래: [예약 수정] [예약 취소]
///   취소 → 배차돼 있으면 서버가 그 사람만 빼고 다시 배차 (다른 분 시각 그대로)
///   수정 → 날짜·시간을 바꾸면 '확인 필요'로 접수 → 운영센터가 보고 확정
///   진료 D-3 이내(운행이 확정되는 구간)는 앱에서 못 고침 → 운영센터 전화 안내 (운영자가 고침)
class ReservationHistoryScreen extends StatefulWidget {
  final bool forGuardian;
  const ReservationHistoryScreen({super.key, required this.forGuardian});

  @override
  State<ReservationHistoryScreen> createState() => _ReservationHistoryScreenState();
}

class _ReservationHistoryScreenState extends State<ReservationHistoryScreen> {
  final _repo = ReservationRepository();
  late Future<List<({String name, List<Reservation> items})>> _groups;
  int _tab = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _groups = _repo.getReservationHistory(forGuardian: widget.forGuardian);
  }

  void _reload() =>
      setState(() => _groups = _repo.getReservationHistory(forGuardian: widget.forGuardian));

  String _when(Reservation r) => '${formatShortDate(r.date)}${r.time.isEmpty ? '' : ' ${formatHm(r.time)}'}';

  Future<void> _run(Future<void> Function() job, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (!mounted) return;
      showNote(context, done);
      _reload();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(Reservation r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('예약을 취소할까요?'),
        content: Text('${_when(r)} 병원 예약을 취소해요.\n셔틀 자리도 같이 취소돼요.',
            style: const TextStyle(fontSize: 16, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('아니요')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('예약 취소'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => _repo.cancelReservationAny(r), '예약을 취소했어요');
  }

  static const centerPhone = '033-000-0000';

  /// D-3 이내: 앱에서 못 고침 → 운영센터 전화
  Future<void> _callCenter(Reservation r) async {
    final call = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('전화로 고쳐 주세요'),
        content: Text(
            '진료 $confirmDaysBefore일 전부터는 셔틀 배차가 확정돼서 앱에서 고칠 수 없어요.\n'
            '운영센터 $centerPhone 으로 전화 주시면 직원이 고쳐 드려요.',
            style: const TextStyle(fontSize: 16, height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('닫기')),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.call),
            label: const Text('전화하기'),
          ),
        ],
      ),
    );
    if (call != true) return;
    var ok = false;
    try {
      ok = await launchUrl(Uri(scheme: 'tel', path: centerPhone));
    } catch (_) {}
    if (!ok && mounted) showNote(context, '운영센터 $centerPhone');
  }

  Future<void> _change(Reservation r) async {
    if (daysUntil(r.date) <= confirmDaysBefore) {
      await _callCenter(r);
      return;
    }
    final picked = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _ChangeDialog(reservation: r),
    );
    if (picked == null) return;
    final (date, time) = picked;
    await _run(
      () => _repo.changeReservation(r,
          date: date == r.date ? null : date, time: time == r.time ? null : time),
      '고친 예약을 운영센터에서 확인한 뒤 확정해요',
    );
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
      for (final r in upcoming)
        _Row(
          r: r,
          kind: _Kind.planned,
          onEdit: _busy ? null : () => _change(r),
          editByPhone: daysUntil(r.date) <= confirmDaysBefore,
          onCancel: _busy ? null : () => _cancel(r),
        ),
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
  final VoidCallback? onEdit;
  final VoidCallback? onCancel;
  final bool editByPhone; // D-3 이내: 수정은 전화로
  const _Row({required this.r, required this.kind, this.onEdit, this.onCancel, this.editByPhone = false});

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
            // 예정 예약: 상자 아래 [예약 수정] [예약 취소]
            if (kind == _Kind.planned) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: editByPhone ? '수정은 전화로' : '예약 수정',
                      icon: editByPhone ? Icons.call_outlined : Icons.edit_calendar_outlined,
                      height: 46,
                      fontSize: 15,
                      background: Colors.white,
                      foreground: AppColors.navy,
                      borderColor: AppColors.line,
                      onPressed: onEdit,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PillButton(
                      label: '예약 취소',
                      icon: Icons.event_busy_outlined,
                      height: 46,
                      fontSize: 15,
                      background: Colors.white,
                      foreground: AppColors.red,
                      iconColor: AppColors.red,
                      borderColor: AppColors.line,
                      onPressed: onCancel,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 예약 수정: 진료 날짜·시간 바꾸기 → (날짜, 시간). 바꾸면 운영센터 확인 후 확정
class _ChangeDialog extends StatefulWidget {
  final Reservation reservation;
  const _ChangeDialog({required this.reservation});

  @override
  State<_ChangeDialog> createState() => _ChangeDialogState();
}

class _ChangeDialogState extends State<_ChangeDialog> {
  late String _date = widget.reservation.date;
  late String _time = widget.reservation.time;

  String _two(int n) => n.toString().padLeft(2, '0');

  Future<void> _pickDate() async {
    final now = DateTime.now();
    // D-3 이내 날짜로는 못 옮김 (운행이 확정되는 구간) → 고를 수 있는 첫날은 D-4
    final first = DateTime(now.year, now.month, now.day + confirmDaysBefore + 1);
    final cur = DateTime.tryParse(_date);
    final picked = await showDatePicker(
      context: context,
      initialDate: cur != null && !cur.isBefore(first) ? cur : first,
      firstDate: first,
      lastDate: DateTime(now.year + 1, now.month, now.day),
      helpText: '진료 날짜',
      cancelText: '취소',
      confirmText: '확인',
    );
    if (picked != null) setState(() => _date = ymd(picked));
  }

  Future<void> _pickTime() async {
    final p = _time.split(':');
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
          hour: int.tryParse(p.first) ?? 10, minute: p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0),
      helpText: '진료 시각',
      cancelText: '취소',
      confirmText: '확인',
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _time = '${_two(picked.hour)}:${_two(picked.minute)}');
  }

  Widget _field(String label, String value, VoidCallback onTap) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
              border: Border.all(color: AppColors.line), borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.sub)),
              const Spacer(),
              Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.ink)),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right, color: AppColors.sub),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = widget.reservation;
    final changed = _date != r.date || _time != r.time;
    return AlertDialog(
      title: const Text('예약 수정'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field('진료 날짜', formatShortDate(_date), _pickDate),
          const SizedBox(height: 10),
          _field('진료 시각', _time.isEmpty ? '고르기' : formatHm(_time), _pickTime),
          const SizedBox(height: 12),
          const NoticeLine(
              '고치면 운영센터에서 서류와 비교해 확인한 뒤 확정해요. 그동안 셔틀 자리는 비워 둬요.\n'
              '진료 $confirmDaysBefore일 전부터는 앱에서 고칠 수 없어요.',
              tone: Tone.info),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('닫기')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
          onPressed: changed ? () => Navigator.pop(context, (_date, _time)) : null,
          child: const Text('고치기'),
        ),
      ],
    );
  }
}

