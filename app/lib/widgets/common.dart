import 'package:flutter/material.dart';
import '../app_colors.dart';
import 'keep_words_text.dart';

/// 휴대폰 폭으로 가운데 정렬. Chrome에서 볼 때도 앱처럼 보이게 함.
class PhoneFrame extends StatelessWidget {
  final Widget child;

  const PhoneFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}

/// 화면 공통 틀: 위 줄 + 스크롤 본문 + 아래 고정 버튼
class AppPage extends StatelessWidget {
  final Widget? top;
  final List<Widget> children;
  final Widget? bottom;
  final Color background;
  final EdgeInsetsGeometry padding;
  final List<Widget> backdrop; // 배경 장식 (Positioned)

  const AppPage({
    super.key,
    this.top,
    required this.children,
    this.bottom,
    this.background = AppColors.background,
    this.padding = const EdgeInsets.fromLTRB(20, 4, 20, 20),
    this.backdrop = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          ...backdrop,
          SafeArea(
            child: PhoneFrame(
              child: Column(
                children: [
                  if (top != null) top!,
                  Expanded(
                    child: ListView(padding: padding, children: children),
                  ),
                  if (bottom != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: bottom!,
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

/// 맨 위 줄 (DESIGN_v2 P1): 뒤로가기 원형 버튼 40 + 큰 제목 22 w900 + 오른쪽(날짜 알약·종·설정 등)
class AppTopBar extends StatelessWidget {
  final String title;
  final bool onDark;
  final bool centerTitle;
  final Widget? trailing;

  const AppTopBar({
    super.key,
    required this.title,
    this.onDark = false,
    this.centerTitle = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    Widget back;
    if (!canPop) {
      back = const SizedBox(width: 8);
    } else {
      back = Padding(
        padding: const EdgeInsets.only(right: 10),
        child: CircleButton(
          icon: Icons.chevron_left,
          size: 40,
          outlined: !onDark,
          color: onDark ? AppColors.navy : AppColors.ink,
          onTap: () => Navigator.pop(context),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: LayoutBuilder(builder: (context, box) => Row(
        children: [
          back,
          Expanded(
            // 글자 크기를 키워도 한 줄에 맞게 줄어듦
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: centerTitle ? Alignment.center : Alignment.centerLeft,
              child: Text(
                title,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                  color: onDark ? Colors.white : AppColors.ink,
                ),
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            // 좁은 휴대폰(320px)·큰 글자에서 오른쪽 버튼(날짜·알림·설정·로그아웃)이 넘치지 않게:
            // 줄 폭의 72%까지 쓰고, 그보다 길면 통째로 살짝 줄여서 보여 줌 (보통 휴대폰에서는 그대로)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.72),
              child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: trailing!),
            ),
          ] else if (centerTitle)
            const SizedBox(width: 50),
        ],
      )),
    );
  }
}

/// 동그란 아이콘 버튼 (뒤로가기, 알림 종 등)
class CircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color background;
  final Color color;
  final double size;
  final bool outlined;

  const CircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.background = Colors.white,
    this.color = AppColors.ink,
    this.size = 44,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: CircleBorder(
        side: outlined
            ? const BorderSide(color: AppColors.line, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, color: color, size: size * 0.55),
        ),
      ),
    );
  }
}

/// 크고 둥근 버튼 (DESIGN_v2 P10). stacked=true면 아이콘 위, 글자 아래.
/// 관리 화면 기본 높이 62·모서리 22·글자 17. 어르신 화면은 height 84, fontSize 23 으로 넘김 (모서리 26).
/// 색 규칙: yellow=시작·결정 / night+yellow=보내기·끝내기·연락 / navy=확인 / 흰+line=보조.
/// 누를 수 없을 때(onPressed=null)는 line 바탕 + sub 글자
class PillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color background;
  final Color foreground;
  final Color? iconColor;
  final Color? borderColor;
  final double height;
  final double fontSize;
  final bool stacked;

  const PillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.background = AppColors.navy,
    this.foreground = Colors.white,
    this.iconColor,
    this.borderColor,
    this.height = 62,
    this.fontSize = 17,
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) {
    final off = onPressed == null;
    final bg = off ? AppColors.line : background;
    final fg = off ? AppColors.sub : foreground;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(height >= 80 ? 26 : 22),
      side: borderColor == null || off
          ? BorderSide.none
          : BorderSide(color: borderColor!, width: 2),
    );
    final textStyle = TextStyle(
      color: fg,
      fontSize: fontSize,
      fontWeight: height >= 80 ? FontWeight.w900 : FontWeight.w800,
    );
    final iconWidget = icon == null
        ? null
        : Icon(icon, color: off ? fg : (iconColor ?? foreground), size: fontSize + 5);

    final Widget content = stacked
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (iconWidget != null) iconWidget,
              const SizedBox(height: 4),
              KeepWordsText(label, style: textStyle, textAlign: TextAlign.center),
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (iconWidget != null) ...[iconWidget, const SizedBox(width: 8)],
              Flexible(
                // 글자가 커져서 칸보다 길면 "…"로 자르지 않고 칸에 맞게 줄임 (설정 > 글자 크기)
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, style: textStyle, maxLines: 1),
                ),
              ),
            ],
          );

    return SizedBox(
      height: height,
      child: Material(
        color: bg,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onPressed,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// 흰 카드 (DESIGN_v2 P5): 흰 바탕 + line 2px, 모서리 24, 안 여백 18×16
class SoftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color? borderColor;

  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
    this.color = Colors.white,
    this.borderColor = AppColors.line,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(24),
        border: borderColor == null
            ? null
            : Border.all(color: borderColor!, width: 2),
      ),
      child: child,
    );
  }
}

/// 작은 알약 모양 표시 (DESIGN_v2 P8: 12 w800, 좌우 10 위아래 3)
/// 색 짝: Tag.info(연파랑/navy) · Tag.warn(연노랑/amber) · Tag.done(연초록/green) · Tag.danger(연빨강/red)
class Tag extends StatelessWidget {
  final String text;
  final Color background;
  final Color foreground;

  const Tag({
    super.key,
    required this.text,
    required this.background,
    required this.foreground,
  });

  /// 정보: "→ 병원 08:30", 어르신 역할
  const Tag.info(this.text, {super.key})
      : background = AppColors.navyTint,
        foreground = AppColors.navy;

  /// 주의: 승인 대기, 동행 필요, 신뢰도, 기사 역할
  const Tag.warn(this.text, {super.key})
      : background = AppColors.yellowTint,
        foreground = AppColors.amber;

  /// 완료·귀가: 보호자 역할, "병원 → 집", 승인됨
  const Tag.done(this.text, {super.key})
      : background = AppColors.greenTint,
        foreground = AppColors.green;

  /// 문제: 이용 제한 검토, 못 보냄
  const Tag.danger(this.text, {super.key})
      : background = AppColors.redTint,
        foreground = AppColors.red;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: foreground,
        ),
      ),
    );
  }
}

/// 알약 선택 (DESIGN_v2 P2): 선택 = night 바탕 + yellow 글자, 나머지 = 흰 바탕 + line 2px.
/// 높이 40, 글자 15 w800 (small=true 면 13: 운영자 탭)
class ChoiceChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool small;

  const ChoiceChipButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.small = false,
  });

  @override
  Widget build(BuildContext context) {
    final shape = StadiumBorder(
      side: selected
          ? const BorderSide(color: AppColors.night, width: 2)
          : const BorderSide(color: AppColors.line, width: 2),
    );
    return Material(
      color: selected ? AppColors.night : Colors.white,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: small ? 14 : 16, vertical: 8),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: small ? 13 : 15,
                  fontWeight: FontWeight.w800,
                  color: selected ? AppColors.yellow : AppColors.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 날짜 알약 "11/20(금) ▾" (DESIGN_v2 P1 오른쪽). 누르면 달력 → onPicked("2026-11-20")
class DatePill extends StatelessWidget {
  final String date; // "2026-11-20"
  final ValueChanged<String>? onPicked; // null 이면 보기만

  const DatePill({super.key, required this.date, this.onPicked});

  static const _days = ['월', '화', '수', '목', '금', '토', '일'];

  String get _label {
    final d = DateTime.tryParse(date);
    if (d == null) return date;
    return '${d.month}/${d.day}(${_days[d.weekday - 1]})';
  }

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final cur = DateTime.tryParse(date) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: '날짜 고르기',
    );
    if (picked == null) return;
    String two(int v) => v.toString().padLeft(2, '0');
    onPicked?.call('${picked.year}-${two(picked.month)}-${two(picked.day)}');
  }

  @override
  Widget build(BuildContext context) {
    const shape = StadiumBorder(side: BorderSide(color: AppColors.line, width: 2));
    return Material(
      color: Colors.white,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onPicked == null ? null : () => _pick(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink)),
              if (onPicked != null) const Icon(Icons.arrow_drop_down, size: 20, color: AppColors.ink),
            ],
          ),
        ),
      ),
    );
  }
}

/// 색 짝 (NoticeLine·IconDot 공통): info = 연파랑/navy, warn = 연노랑/amber, danger = 연빨강/red
enum Tone { info, warn, danger, done }

(Color, Color) toneColors(Tone t) => switch (t) {
      Tone.info => (AppColors.navyTint, AppColors.navy),
      Tone.warn => (AppColors.yellowTint, AppColors.amber),
      Tone.danger => (AppColors.redTint, AppColors.red),
      Tone.done => (AppColors.greenTint, AppColors.green),
    };

/// 동그란 아이콘 (DESIGN_v2 IconDot): 지름 44 + 아이콘 22
class IconDot extends StatelessWidget {
  final IconData icon;
  final Tone tone;
  final Color? background; // 직접 줄 때 (네이비 카드 위: navySoft)
  final Color? color;
  final double size;

  const IconDot({super.key, required this.icon, this.tone = Tone.info, this.background, this.color, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = toneColors(tone);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: background ?? bg, shape: BoxShape.circle),
      child: Icon(icon, size: size / 2, color: color ?? fg),
    );
  }
}

/// 가운데 안내 글 (불러오는 중 / 비어 있음)
class CenterMessage extends StatelessWidget {
  final String? text;

  const CenterMessage({super.key, this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 100),
      child: Center(
        child: text == null
            ? const CircularProgressIndicator()
            : KeepWordsText(text!,
                style: const TextStyle(fontSize: 17, color: AppColors.sub)),
      ),
    );
  }
}

/// 화면 아래쪽에 짧은 안내 띄우기
void showNote(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 알림 줄 (DESIGN_v2 P7): 연한 바탕 한 줄(여러 줄 가능), 모서리 14, 글자 13 w800.
/// warn=주의(노랑) · danger=문제(빨강) · info=정보(연파랑). title 이 있으면 두 줄(제목 14 + 설명 13)
class NoticeLine extends StatelessWidget {
  final String text;
  final Tone tone;
  final String? title;
  final IconData? icon;
  final double fontSize;
  final VoidCallback? onTap;

  const NoticeLine(this.text,
      {super.key, this.tone = Tone.warn, this.title, this.icon, this.fontSize = 13, this.onTap});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = toneColors(tone);
    final body = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: fontSize + 5, color: fg)),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  KeepWordsText(title!, style: TextStyle(fontSize: fontSize + 1, fontWeight: FontWeight.w800, color: fg)),
                  const SizedBox(height: 2),
                ],
                KeepWordsText(text,
                    style: TextStyle(
                        fontSize: fontSize,
                        height: 1.45,
                        fontWeight: title == null ? FontWeight.w800 : FontWeight.w600,
                        color: fg)),
              ],
            ),
          ),
          if (onTap != null) Icon(Icons.chevron_right, size: 20, color: fg),
        ],
      ),
    );
    if (onTap == null) return body;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(14), child: body);
  }
}

/// 체크 칸 (DESIGN_v2 P9): 보이는 칸 30×30 모서리 10, 누르는 곳 48×48.
/// 켬 = navy 바탕 + 흰 체크 / 끔 = faint 2px 테두리. onChanged 가 null 이면 보기만
class CheckBox30 extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const CheckBox30({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: value ? AppColors.navy : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: value ? null : Border.all(color: AppColors.faint, width: 2),
      ),
      child: value ? const Icon(Icons.check_rounded, size: 22, color: Colors.white, weight: 700) : null,
    );
    return SizedBox(
      width: 48,
      height: 48,
      child: onChanged == null
          ? Center(child: box)
          : InkResponse(
              onTap: () => onChanged!(!value),
              radius: 26,
              child: Center(child: box),
            ),
    );
  }
}

/// 상태 띠 (DESIGN_v2 P3): 운행 중 = navy 바탕·노란 점·흰 글자 / 운행 전 = 연노랑 바탕·faint 점·amber 글자
class StatusBanner extends StatelessWidget {
  final bool running;
  final String text;

  const StatusBanner({super.key, required this.running, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: running ? AppColors.navy : AppColors.yellowTint,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: running ? AppColors.yellow : AppColors.faint,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: KeepWordsText(text,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: running ? Colors.white : AppColors.amber)),
          ),
        ],
      ),
    );
  }
}

/// 나눔 탭 (DESIGN_v2 SegmentedTabs): 연파랑 바탕 안에 칸. 선택 = navy + yellow 글자
class SegmentedTabs extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  const SegmentedTabs({super.key, required this.labels, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.navyTint, borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Material(
                color: i == selected ? AppColors.navy : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onChanged(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Center(
                      child: Text(labels[i],
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: i == selected ? AppColors.yellow : AppColors.sub)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 작은 제목 (13 w800 sub): "승객을 누르면 탑승 확인", "지금 할 일" 등
class SectionLabel extends StatelessWidget {
  final String text;

  const SectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.sub)),
    );
  }
}
