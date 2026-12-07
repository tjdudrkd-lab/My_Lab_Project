import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/push.dart';
import 'common.dart';

/// 휴대폰 알림 켜기 카드.
/// compact=false: 보호자 화면 (켜져 있거나 안 되는 브라우저면 안 보임)
/// compact=true : 설정 창 한 줄 (항상 보임, 켜짐이면 '켜짐' 표시)
class PushCard extends StatefulWidget {
  final bool compact;
  const PushCard({super.key, this.compact = false});

  @override
  State<PushCard> createState() => _PushCardState();
}

class _PushCardState extends State<PushCard> with WidgetsBindingObserver {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Push.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 휴대폰 설정에서 허용하고 돌아오면 상태 다시 보기
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) Push.refresh();
  }

  /// 막혔을 때: 허용으로 바꾸는 방법 안내 → [허용했어요] 누르면 다시 확인하고 바로 켜기
  Future<void> _showHelp() async {
    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('알림 허용하는 방법',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.ink)),
        content: const SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HelpStep(title: '크롬으로 열었을 때',
                  text: '주소창 왼쪽 아이콘(자물쇠 모양) 누르기 → 권한 → 알림 → "허용"'),
              _HelpStep(title: '홈 화면의 한걸음 아이콘으로 열었을 때',
                  text: '아이콘을 길게 누르기 → 앱 정보(ⓘ) → 알림 → 켜기'),
              _HelpStep(title: '삼성 인터넷으로 열었을 때',
                  text: '아래 메뉴(≡) → 설정 → 사이트 및 다운로드 → 알림에서 한걸음 "허용"'),
              _HelpStep(title: '아이폰 (홈 화면에 추가한 한걸음)',
                  text: '설정 앱 → 알림 → 한걸음 → 알림 허용 켜기'),
              _HelpStep(title: '컴퓨터 크롬',
                  text: '주소창 왼쪽 아이콘 누르기 → 알림 → "허용"', last: true),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('닫기')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('허용했어요'),
          ),
        ],
      ),
    );
    if (done != true || !mounted) return;
    final s = await Push.refresh();
    if (!mounted) return;
    if (s == PushState.off) {
      await _turnOn(); // 이제 허락돼 있으니 묻지 않고 바로 켜짐
    } else if (s == PushState.blocked) {
      showNote(context, '아직 막혀 있어요. 순서대로 "허용"으로 바꾼 뒤 다시 눌러 주세요. 안 되면 페이지를 새로고침해 주세요');
    }
  }

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    final err = await Push.enable();
    if (!mounted) return;
    setState(() => _busy = false);
    showNote(context, err ?? '휴대폰 알림을 켰어요');
  }

  Future<void> _turnOff() async {
    setState(() => _busy = true);
    await Push.disable();
    if (!mounted) return;
    setState(() => _busy = false);
    showNote(context, '휴대폰 알림을 껐어요. 앱 안 알림함에는 계속 와요');
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PushState>(
      valueListenable: Push.state,
      builder: (context, s, _) {
        if (widget.compact) return _row(s);
        if (s == PushState.on || s == PushState.unsupported) return const SizedBox.shrink();
        return _card(s);
      },
    );
  }

  /// 설정 창: "휴대폰 알림   [켜기]" / "켜짐 [끄기]"
  Widget _row(PushState s) {
    final on = s == PushState.on;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('휴대폰 알림',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
            const Spacer(),
            if (on) ...[
              Tag.done('켜짐'),
              const SizedBox(width: 8),
              SizedBox(
                width: 80,
                child: PillButton(
                  label: _busy ? '끄는 중' : '끄기',
                  height: 40,
                  fontSize: 15,
                  background: Colors.white,
                  foreground: AppColors.ink,
                  borderColor: AppColors.line,
                  onPressed: _busy ? null : _turnOff,
                ),
              ),
            ] else if (s == PushState.off)
              SizedBox(
                width: 96,
                child: PillButton(
                  label: _busy ? '켜는 중' : '켜기',
                  height: 40,
                  fontSize: 15,
                  onPressed: _busy ? null : _turnOn,
                ),
              )
            else if (s == PushState.blocked)
              SizedBox(
                width: 112,
                child: PillButton(
                  label: '허용 방법',
                  height: 40,
                  fontSize: 15,
                  background: AppColors.yellow,
                  foreground: AppColors.ink,
                  onPressed: _showHelp,
                ),
              )
            else
              const Tag.warn('안 됨'),
          ],
        ),
        const SizedBox(height: 6),
        Text(Push.describe(s),
            style: const TextStyle(fontSize: 14, height: 1.45, fontWeight: FontWeight.w600, color: AppColors.sub)),
      ],
    );
  }

  /// 보호자 화면: 알림 받기 안내 카드
  Widget _card(PushState s) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                IconDot(icon: Icons.notifications_active, tone: Tone.info),
                SizedBox(width: 10),
                Expanded(
                  child: Text('휴대폰으로 탑승·귀가 알림 받기',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.ink)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(Push.describe(s),
                style: const TextStyle(fontSize: 14, height: 1.45, fontWeight: FontWeight.w600, color: AppColors.sub)),
            if (s == PushState.off) ...[
              const SizedBox(height: 12),
              PillButton(
                label: _busy ? '켜는 중…' : '알림 받기',
                icon: Icons.notifications_active,
                height: 54,
                fontSize: 16,
                onPressed: _busy ? null : _turnOn,
              ),
            ],
            if (s == PushState.blocked) ...[
              const SizedBox(height: 12),
              PillButton(
                label: '허용하는 방법 보기',
                icon: Icons.help_outline,
                height: 54,
                fontSize: 16,
                background: AppColors.yellow,
                foreground: AppColors.ink,
                onPressed: _showHelp,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HelpStep extends StatelessWidget {
  final String title;
  final String text;
  final bool last;
  const _HelpStep({required this.title, required this.text, this.last = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.navy)),
          const SizedBox(height: 3),
          Text(text,
              style: const TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w600, color: AppColors.ink)),
        ],
      ),
    );
  }
}
