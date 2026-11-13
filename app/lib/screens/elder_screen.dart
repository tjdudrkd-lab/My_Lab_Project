import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../models/reservation.dart';
import '../widgets/big_button.dart';
import 'elder_result_screen.dart';

class ElderScreen extends StatefulWidget {
  const ElderScreen({super.key});

  @override
  State<ElderScreen> createState() => _ElderScreenState();
}

class _ElderScreenState extends State<ElderScreen> {
  final _repo = ReservationRepository();
  final _picker = ImagePicker();
  final _textController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _say(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message, style: const TextStyle(fontSize: 18))),
    );
  }

  /// 카메라로 찍을지, 앨범에서 고를지 묻기
  Future<ImageSource?> _askSource() {
    return showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              leading: const Icon(Icons.photo_camera, size: 36),
              title: const Text('카메라로 찍기', style: TextStyle(fontSize: 22)),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              leading: const Icon(Icons.photo_library, size: 36),
              title: const Text('앨범에서 고르기', style: TextStyle(fontSize: 22)),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDocument() async {
    final source = await _askSource();
    if (source == null) return;
    final file = await _picker.pickImage(source: source, maxWidth: 2000);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    await _read(() => _repo.readDocument(bytes));
  }

  Future<void> _pickReceipt() async {
    final source = await _askSource();
    if (source == null) return;
    final file = await _picker.pickImage(source: source, maxWidth: 2000);
    if (file == null || !mounted) return;
    _say('영수증 사진을 받았어요. 처리 기능은 준비 중이에요.');
  }

  Future<void> _readTyped() async {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      _say('예약 내용을 입력해 주세요.');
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
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ElderResultScreen(reservation: reservation),
        ),
      );
    } catch (e) {
      if (mounted) _say('서류를 읽지 못했어요. 다시 찍어 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('어르신', style: TextStyle(fontSize: 24)),
      ),
      body: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const Text(
                    '무엇을 할까요?',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 20),
                  BigButton(
                    label: '병원 서류 찍기',
                    description: '예약증이나 안내문을 찍어 주세요',
                    icon: Icons.description,
                    color: AppColors.pine,
                    large: true,
                    onTap: _busy ? null : _pickDocument,
                  ),
                  const SizedBox(height: 16),
                  BigButton(
                    label: '영수증 찍기',
                    description: '병원비 영수증을 찍어 주세요',
                    icon: Icons.receipt_long,
                    color: AppColors.pineLight,
                    large: true,
                    onTap: _busy ? null : _pickReceipt,
                  ),
                  const SizedBox(height: 40),
                  _TestInputBox(
                    controller: _textController,
                    onSubmit: _busy ? null : _readTyped,
                  ),
                ],
              ),
            ),
          ),
          if (_busy)
            Container(
              color: const Color(0x88000000),
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 16),
                    Text(
                      '읽고 있어요',
                      style: TextStyle(color: Colors.white, fontSize: 24),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 사진 대신 글자로 예약 내용을 넣어보는 테스트용 칸 (나중에 지울 것)
class _TestInputBox extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onSubmit;

  const _TestInputBox({required this.controller, required this.onSubmit});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFB9C2BE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '글자로 입력 (테스트용)',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.slate,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            maxLines: 4,
            style: const TextStyle(fontSize: 16),
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText:
                  '예: 11월 20일 10시 30분 원주세브란스기독병원 소화기내과 수면내시경. 보호자 동반 필수. 전날 밤 9시 이후 금식',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: onSubmit,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('판독하기', style: TextStyle(fontSize: 18)),
            ),
          ),
        ],
      ),
    );
  }
}
