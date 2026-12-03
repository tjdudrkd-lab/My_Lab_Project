import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import 'common.dart';

/// AI 운영 매니저 (DESIGN_v2 P6 네이비 카드). 운영자 화면 맨 위에 늘 보임.
/// 한 줄로 부탁 ("내일 운행 계획 만들어줘") → 서버가 배차·안내문을 만들어 승인 대기로 올림 → 결과 창.
/// onDone(날짜): 매니저가 계획을 만든 날짜 (화면이 그 날짜로 바꿔 다시 불러옴)
class ManagerCard extends StatefulWidget {
  final void Function(String? date) onDone;

  const ManagerCard({super.key, required this.onDone});

  @override
  State<ManagerCard> createState() => _ManagerCardState();
}

class _ManagerCardState extends State<ManagerCard> {
  final _repo = ReservationRepository();
  final _text = TextEditingController(text: '내일 운행 계획 만들어줘');
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final request = _text.text.trim();
    if (request.isEmpty) {
      showNote(context, '부탁할 내용을 적어 주세요.');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await _repo.askManager(request);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('AI 운영 매니저'),
          content: SingleChildScrollView(
            child: Text(
              [
                r['summary'] as String? ?? '',
                for (final w in (r['warnings'] as List? ?? const [])) '· $w',
                if ((r['agent_message'] as String? ?? '').isNotEmpty) r['agent_message'] as String,
              ].where((t) => t.isNotEmpty).join('\n'),
            ),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('확인'))],
        ),
      );
      widget.onDone(r['date'] as String?);
    } catch (e) {
      if (mounted) {
        showNote(
            context,
            e is UserMessage
                ? e.message
                : e is ApiException
                    ? e.message
                    : '서버에 연결할 수 없어요.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(color: AppColors.navy, borderRadius: BorderRadius.circular(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_awesome, color: AppColors.yellow, size: 18),
              SizedBox(width: 6),
              Text('AI 운영 매니저',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.yellow)),
            ],
          ),
          const SizedBox(height: 4),
          const Text('부탁하면 배차와 안내문까지 만들어 승인 대기로 올려요',
              style: TextStyle(fontSize: 13, color: AppColors.paleBlue)),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            enabled: !_busy,
            onSubmitted: (_) => _ask(),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              enabledBorder:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.yellow, width: 2)),
              suffixIcon: _busy
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)),
                    )
                  : IconButton(
                      tooltip: 'AI에게 부탁하기',
                      onPressed: _ask,
                      icon: const Icon(Icons.send, color: AppColors.navy),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
