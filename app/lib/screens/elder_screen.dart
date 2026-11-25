import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../models/reservation.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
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
  late final Future<Trip?> _trip;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _trip = _repo.getElderToday();
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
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
                label: '영수증 찍기',
                onTap: () => Navigator.pop(ctx, 'receipt'),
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
    }
  }

  Future<void> _pickDocument(ImageSource source) async {
    final file = await _picker.pickImage(source: source, maxWidth: 2000);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await _read(() => _repo.readDocument(bytes));
  }

  Future<void> _pickReceipt() async {
    final file =
        await _picker.pickImage(source: ImageSource.camera, maxWidth: 2000);
    if (file == null || !mounted) return;
    showNote(context, '영수증 사진을 받았어요. 처리 기능은 준비 중이에요.');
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
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ElderResultScreen(reservation: reservation),
        ),
      );
    } catch (e) {
      if (mounted) showNote(context, '서류를 읽지 못했어요. 다시 찍어 주세요.');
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
            } else if (snap.data == null) {
              body = const [CenterMessage(text: '오늘은 병원 가는 날이 아니에요')];
            } else {
              body = _today(snap.data!);
            }
            return AppPage(
              top: const AppTopBar(title: ''),
              children: body,
              bottom: Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: '서류 찍기',
                      icon: Icons.photo_camera_outlined,
                      background: AppColors.night,
                      height: 68,
                      fontSize: 20,
                      onPressed: _busy ? null : _openReadSheet,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 92,
                    child: PillButton(
                      label: '소리 듣기',
                      icon: Icons.volume_up_outlined,
                      background: AppColors.yellow,
                      foreground: AppColors.ink,
                      height: 68,
                      fontSize: 13,
                      stacked: true,
                      onPressed: () => showNote(context, '소리 안내는 준비 중이에요.'),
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
                  children: const [
                    CircularProgressIndicator(color: AppColors.yellow),
                    SizedBox(height: 16),
                    Text(
                      '읽고 있어요',
                      style: TextStyle(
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
        '${trip.givenName} 님, 오늘은',
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppColors.sub,
        ),
      ),
      const SizedBox(height: 4),
      const Text(
        '병원 가는 날이에요',
        style: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w900,
          color: AppColors.ink,
          letterSpacing: -0.5,
        ),
      ),
      const SizedBox(height: 24),
      TimelineRow(
        timeLabel: formatHm(trip.pickupTime),
        dotColor: AppColors.navy,
        lineBelow: AppColors.navy,
        child: _NowCard(
          title: '${shortPlace(trip.pickupPoint)} 앞에서\n차를 타세요',
          sub: trip.pickupHint,
        ),
      ),
      TimelineRow(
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
        timeLabel: formatHm(trip.returnTime),
        dotColor: AppColors.navy,
        dotStyle: DotStyle.ring,
        lineAbove: AppColors.yellow,
        lineBelow: AppColors.navy,
        child: _StepText(title: '돌아오는 차 타기', sub: trip.returnPoint),
      ),
      TimelineRow(
        timeLabel: formatHm(trip.homeTime),
        dotColor: AppColors.night,
        lineAbove: AppColors.navy,
        bottomGap: 0,
        child: _StepText(title: '집에 도착', sub: trip.pickupPoint),
      ),
      const SizedBox(height: 28),
      PillButton(
        label: '내 탑승권 보기',
        icon: Icons.confirmation_number_outlined,
        background: Colors.white,
        foreground: AppColors.navy,
        borderColor: AppColors.navy,
        height: 62,
        fontSize: 19,
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => TicketScreen(trip: trip)),
        ),
      ),
    ];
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
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(20),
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
              fontSize: 21,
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
                fontSize: 14,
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
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(sub, style: const TextStyle(fontSize: 14, color: AppColors.sub)),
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
