import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/speaker.dart';
import '../models/receipt_result.dart';
import '../models/reservation.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/logout_button.dart';
import '../widgets/notification_bell.dart';
import '../widgets/settings_button.dart';
import '../widgets/timeline.dart';
import 'elder_result_screen.dart';
import 'ticket_screen.dart';

/// 2 어르신 홈: 오늘 일정 타임라인 + 서류 찍기
class ElderScreen extends StatefulWidget {
  const ElderScreen({super.key});

  @override
  State<ElderScreen> createState() => _ElderScreenState();
}

class _ElderScreenState extends State<ElderScreen> {
  final _repo = ReservationRepository();
  final _picker = ImagePicker();
  final _textController = TextEditingController();
  final _receiptController = TextEditingController();
  late Future<Trip?> _trip;
  Trip? _current; // 지금 보고 있는 일정 (진료 끝 보낼 때 예약 번호용)
  bool _busy = false;
  String _busyText = '읽고 있어요';

  @override
  void initState() {
    super.initState();
    _trip = _repo.getElderToday();
  }

  @override
  void dispose() {
    Speaker.stop();
    _textController.dispose();
    _receiptController.dispose();
    super.dispose();
  }

  /// 일정 다시 불러오기 (예약 등록·진료 끝 이후)
  void _reload() {
    setState(() {
      _trip = _repo.getElderToday();
    });
  }

  /// 서버 오류는 서버가 준 문구 그대로, 연결 실패는 따로 안내
  String _errorText(Object e, String fallback) {
    if (e is UserMessage) return e.message;
    if (e is ApiException) return e.message;
    return _repo.isServer ? '서버에 연결할 수 없어요. 백엔드가 켜져 있는지 확인해 주세요.' : fallback;
  }

  // ── 서류 넣기 ───────────────────────────────────────

  Future<void> _openReadSheet() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(
                  '병원 서류를 어떻게 넣을까요?',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                ),
              ),
              _SheetItem(
                icon: Icons.photo_camera_outlined,
                label: '카메라로 찍기',
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
              _SheetItem(
                icon: Icons.photo_library_outlined,
                label: '앨범에서 고르기',
                onTap: () => Navigator.pop(ctx, 'gallery'),
              ),
              const Divider(height: 16, indent: 12, endIndent: 12),
              _SheetItem(
                icon: Icons.receipt_long_outlined,
                label: '진료 끝났어요 (영수증 찍기)',
                onTap: () => Navigator.pop(ctx, 'receipt'),
              ),
              _SheetItem(
                icon: Icons.task_alt,
                label: '진료 끝났어요 (영수증 글자로)',
                onTap: () => Navigator.pop(ctx, 'done'),
              ),
              _SheetItem(
                icon: Icons.keyboard_outlined,
                label: '글자로 입력 (테스트용)',
                onTap: () => Navigator.pop(ctx, 'text'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'camera':
        await _pickDocument(ImageSource.camera);
      case 'gallery':
        await _pickDocument(ImageSource.gallery);
      case 'receipt':
        await _pickReceipt();
      case 'text':
        await _typeText();
      case 'done':
        await _finishVisit();
    }
  }

  /// 사진 고르기. A 요청대로 긴 쪽 1600px 정도의 JPG로 줄여서 받음 (HEIC는 판독 안 됨)
  Future<Uint8List?> _pickPhoto(ImageSource source) async {
    final file = await _picker.pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85, // 줄이면서 JPG로 다시 저장됨 (아이폰 HEIC도 JPG로 바뀜)
    );
    if (file == null) return null;
    final name = file.name.toLowerCase();
    if (name.endsWith('.heic') || name.endsWith('.heif')) {
      if (mounted) {
        showNote(context, 'HEIC 사진은 읽을 수 없어요. 화면을 캡처해서 올리거나 카메라로 다시 찍어 주세요.');
      }
      return null;
    }
    return file.readAsBytes();
  }

  /// 카메라 / 앨범 고르기
  Future<ImageSource?> _askSource(String title) {
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                ),
              ),
              _SheetItem(
                icon: Icons.photo_camera_outlined,
                label: '카메라로 찍기',
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
              _SheetItem(
                icon: Icons.photo_library_outlined,
                label: '앨범에서 고르기',
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickDocument(ImageSource source) async {
    final bytes = await _pickPhoto(source);
    if (bytes == null) return;
    await _read(() => _repo.readDocument(bytes));
  }

  /// 진료 끝: 영수증 사진 → 귀가 차 시각 확정 + 다음 예약 자동 등록 (서버 /receipts/photo)
  Future<void> _pickReceipt() async {
    final source = await _askSource('영수증을 어떻게 넣을까요?');
    if (source == null || !mounted) return;
    final bytes = await _pickPhoto(source);
    if (bytes == null || !mounted) return;
    setState(() {
      _busy = true;
      _busyText = '영수증을 읽고 있어요';
    });
    try {
      final result =
          await _repo.sendReceiptPhoto(bytes, reservation: _current?.reservation);
      if (!mounted) return;
      await _showReceiptResult(result);
      _reload();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e, '영수증을 보내지 못했어요. 다시 해 주세요.'));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyText = '읽고 있어요';
        });
      }
    }
  }

  /// 타임라인의 "진료 끝났어요": 영수증 사진 또는 글자
  Future<void> _finishVisitMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(
                  '병원비 영수증을 보내 주세요',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                ),
              ),
              _SheetItem(
                icon: Icons.receipt_long_outlined,
                label: '영수증 사진 보내기',
                onTap: () => Navigator.pop(ctx, 'photo'),
              ),
              _SheetItem(
                icon: Icons.keyboard_outlined,
                label: '글자로 입력 (테스트용)',
                onTap: () => Navigator.pop(ctx, 'text'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'photo') {
      await _pickReceipt();
    } else {
      await _finishVisit();
    }
  }

  /// 진료 끝: 영수증 글자 → 귀가 차 시각 확정 + 다음 예약 자동 등록
  Future<void> _finishVisit() async {
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('진료 끝났어요'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('영수증 글자를 넣어 주세요 (테스트용)',
                style: TextStyle(fontSize: 14, color: AppColors.sub)),
            const SizedBox(height: 10),
            TextField(
              controller: _receiptController,
              maxLines: 5,
              autofocus: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText:
                    '예: 원주세브란스기독병원 진료비 영수증\n수납일시 2026-11-20 13:42\n다음 진료 예약: 2026-12-03 오전 10:30',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _receiptController.text.trim()),
            child: const Text('보내기'),
          ),
        ],
      ),
    );
    if (text == null || !mounted) return;
    if (text.isEmpty) {
      showNote(context, '영수증 내용을 넣어 주세요.');
      return;
    }
    setState(() {
      _busy = true;
      _busyText = '돌아오는 차를 찾고 있어요';
    });
    try {
      final result =
          await _repo.sendReceipt(text, reservation: _current?.reservation);
      if (!mounted) return;
      _receiptController.clear();
      await _showReceiptResult(result);
      _reload();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e, '보내지 못했어요. 다시 해 주세요.'));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyText = '읽고 있어요';
        });
      }
    }
  }

  Future<void> _showReceiptResult(ReceiptResult r) {
    final lines = <String>[];
    if (!r.ok) {
      lines.add('진료 기록을 찾지 못했어요. 운영센터에서 확인할게요.');
      // 테스트할 때 원인을 알 수 있게 서버가 준 이유를 같이 보여줌
      if (r.issues.isNotEmpty) lines.add('(확인할 점: ${r.issues.join(', ')})');
    } else if (r.returnStatus == '대체 수단 필요') {
      lines.add('오늘 셔틀 운행이 끝났어요. 운영센터에서 바로 연락드릴게요.');
    } else if (r.returnDepart.isNotEmpty) {
      lines.add('돌아오는 차는 ${formatTime(r.returnDepart)}에 병원 정문 앞에서 출발해요.');
    }
    if (r.nextDate.isNotEmpty) {
      lines.add('다음 병원 예약 ${formatShortDate(r.nextDate)} ${formatTime(r.nextTime)}도 넣어 두었어요.');
    }
    if (lines.isEmpty) lines.add('받았어요.');
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('수고하셨어요'),
        content: Text(lines.join('\n\n'),
            style: const TextStyle(fontSize: 18, height: 1.5)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('확인'),
          ),
        ],
      ),
    );
  }

  Future<void> _typeText() async {
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('글자로 입력 (테스트용)'),
        content: TextField(
          controller: _textController,
          maxLines: 4,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText:
                '예: 11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시부터 금식',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _textController.text.trim()),
            child: const Text('판독하기'),
          ),
        ],
      ),
    );
    if (text == null) return;
    if (text.isEmpty) {
      if (mounted) showNote(context, '예약 내용을 입력해 주세요.');
      return;
    }
    await _read(() => _repo.readText(text));
  }

  /// 판독하는 동안 "읽고 있어요"를 띄우고, 끝나면 결과 화면으로 이동
  Future<void> _read(Future<Reservation> Function() job) async {
    setState(() => _busy = true);
    try {
      final reservation = await job();
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ElderResultScreen(reservation: reservation),
        ),
      );
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showNote(context, _errorText(e, '서류를 읽지 못했어요. 다시 찍어 주세요.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── 화면 ──────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        FutureBuilder<Trip?>(
          future: _trip,
          builder: (context, snap) {
            final List<Widget> body;
            if (snap.connectionState != ConnectionState.done) {
              body = const [CenterMessage()];
            } else if (snap.hasError) {
              _current = null;
              body = [
                CenterMessage(
                    text: _errorText(snap.error!, '일정을 불러오지 못했어요')),
              ];
            } else if (snap.data == null) {
              _current = null;
              body = const [
                CenterMessage(text: '다가오는 병원 예약이 없어요\n아래 "서류 찍기"로 넣어 주세요'),
              ];
            } else {
              _current = snap.data;
              body = _today(snap.data!);
            }
            return AppPage(
              top: const AppTopBar(
                title: '',
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  NotificationBell(roles: ['elder']),
                  SizedBox(width: 8),
                  SettingsButton(),
                  SizedBox(width: 8),
                  LogoutButton(),
                ]),
              ),
              children: body,
              bottom: Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: '서류 찍기',
                      icon: Icons.photo_camera_outlined,
                      background: AppColors.night,
                      height: 84,
                      fontSize: 23,
                      onPressed: _busy ? null : _openReadSheet,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: PillButton(
                      label: '소리로 듣기',
                      icon: Icons.volume_up_outlined,
                      background: AppColors.yellow,
                      foreground: AppColors.ink,
                      height: 84,
                      fontSize: 16,
                      stacked: true,
                      onPressed: () async {
                        final c = _current;
                        final ok = await Speaker.toggle(c == null ? Speaker.noTrip : Speaker.forTrip(c));
                        if (!ok && context.mounted) showNote(context, '이 기기에서는 소리로 읽어 줄 수 없어요.');
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (_busy)
          Positioned.fill(
            child: Material(
              color: const Color(0x99000000),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: AppColors.yellow),
                    const SizedBox(height: 16),
                    Text(
                      _busyText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _today(Trip trip) {
    final r = trip.reservation;
    return [
      Text(
        '${trip.givenName} 님, ${trip.dayWord}',
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w500,
          color: AppColors.sub,
        ),
      ),
      const SizedBox(height: 4),
      const Text(
        '병원 가는 날이에요',
        style: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w900,
          color: AppColors.ink,
          letterSpacing: -1,
        ),
      ),
      if (trip.note.isNotEmpty) ...[
        const SizedBox(height: 14),
        _NoticeLine(text: trip.note),
      ],
      const SizedBox(height: 24),
      if (trip.hasPickup)
        TimelineRow(
        dotSize: 22,
        lineWidth: 5,
        timeFontSize: 19,
        timeWidth: 60,
          timeLabel: formatHm(trip.pickupTime),
          dotColor: AppColors.navy,
          lineBelow: AppColors.navy,
          child: _NowCard(
            // 줄을 억지로 나누지 않고 한 문장으로. 길면 띄어쓰기에서만 자연스럽게 넘어감
            title: keepWords(trip.pickupPoint.trim().isEmpty
                ? '정해진 곳에서 차를 타세요'
                : '${trip.pickupPoint.trim()}에서 차를 타세요'),
            sub: trip.pickupHint,
          ),
        )
      else
        TimelineRow(
        dotSize: 22,
        lineWidth: 5,
        timeFontSize: 19,
        timeWidth: 60,
          timeLabel: '',
          dotColor: AppColors.navy,
          lineBelow: AppColors.navy,
          child: _NowCard(
            title: keepWords('차 타는 시간은 곧 알려 드려요'),
            sub: '운행 계획이 나오면 ${trip.pickupPoint}에서 타는 시간을 알려 드려요',
          ),
        ),
      TimelineRow(
        dotSize: 22,
        lineWidth: 5,
        timeFontSize: 19,
        timeWidth: 60,
        timeLabel: formatHm(r.time),
        dotColor: AppColors.yellow,
        dotStyle: DotStyle.ring,
        lineAbove: AppColors.navy,
        lineBelow: AppColors.yellow,
        child: _StepText(
          title: '병원 진료',
          sub: r.needCompanion ? '보호자와 함께' : r.hospital,
        ),
      ),
      TimelineRow(
        dotSize: 22,
        lineWidth: 5,
        timeFontSize: 19,
        timeWidth: 60,
        timeLabel: trip.hasReturn ? formatHm(trip.returnTime) : '진료 후',
        dotColor: AppColors.navy,
        dotStyle: DotStyle.ring,
        lineAbove: AppColors.yellow,
        lineBelow: AppColors.navy,
        child: trip.hasReturn
            ? _StepText(title: '돌아오는 차 타기', sub: trip.returnPoint)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _StepText(
                    title: '진료 끝나면 알려 주세요',
                    sub: '영수증을 보내면 돌아오는 차 시간을 알려 드려요',
                  ),
                  if (trip.hasPickup) ...[
                    const SizedBox(height: 10),
                    PillButton(
                      label: '진료 끝났어요',
                      icon: Icons.task_alt,
                      background: AppColors.yellow,
                      foreground: AppColors.ink,
                      height: 52,
                      fontSize: 17,
                      onPressed: _busy ? null : _finishVisitMenu,
                    ),
                  ],
                ],
              ),
      ),
      TimelineRow(
        dotSize: 22,
        lineWidth: 5,
        timeFontSize: 19,
        timeWidth: 60,
        timeLabel: formatHm(trip.homeTime),
        dotColor: AppColors.night,
        lineAbove: AppColors.navy,
        bottomGap: 0,
        child: _StepText(title: '집에 도착', sub: trip.pickupPoint),
      ),
      if (trip.hasPickup) ...[
        const SizedBox(height: 28),
        PillButton(
          label: '내 탑승권 보기',
          icon: Icons.confirmation_number_outlined,
          background: Colors.white,
          foreground: AppColors.navy,
          borderColor: AppColors.navy,
          height: 64,
          fontSize: 19,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => TicketScreen(trip: trip)),
          ),
        ),
      ],
    ];
  }
}

/// 노란 한 줄 안내 (확인 중, 대체 수단 등)
class _NoticeLine extends StatelessWidget {
  final String text;

  const _NoticeLine({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.yellowTint,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info, color: AppColors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w700, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

/// 타임라인 첫 칸: 지금 할 일 (파란 카드)
class _NowCard extends StatelessWidget {
  final String title;
  final String sub;

  const _NowCard({required this.title, required this.sub});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Tag(
            text: '지금 할 일',
            background: AppColors.yellow,
            foreground: AppColors.ink,
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              height: 1.3,
            ),
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              sub,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StepText extends StatelessWidget {
  final String title;
  final String sub;

  const _StepText({required this.title, required this.sub});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(sub, style: const TextStyle(fontSize: 17, color: AppColors.sub)),
      ],
    );
  }
}

class _SheetItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SheetItem({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: Icon(icon, size: 30, color: AppColors.navy),
      title: Text(label,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
      onTap: onTap,
    );
  }
}
