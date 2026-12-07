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

class _PushCardState extends State<PushCard> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Push.refresh();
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
            else
              Tag.warn(s == PushState.blocked ? '막힘' : '안 됨'),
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
          ],
        ),
      ),
    );
  }
}
