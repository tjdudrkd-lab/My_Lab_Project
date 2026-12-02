import 'package:flutter/material.dart';
import '../app_colors.dart';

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

/// 맨 위 줄: 뒤로가기 + 제목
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
    } else if (onDark) {
      back = CircleButton(
        icon: Icons.chevron_left,
        color: AppColors.navy,
        onTap: () => Navigator.pop(context),
      );
    } else {
      back = IconButton(
        icon: const Icon(Icons.chevron_left, size: 32),
        color: AppColors.ink,
        onPressed: () => Navigator.pop(context),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          back,
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              textAlign: centerTitle ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: onDark ? Colors.white : AppColors.ink,
              ),
            ),
          ),
          if (trailing != null)
            trailing!
          else if (centerTitle)
            const SizedBox(width: 48),
        ],
      ),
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
            ? const BorderSide(color: AppColors.line, width: 1.5)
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

/// 크고 둥근 버튼. stacked=true면 아이콘 위, 글자 아래.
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
    this.height = 60,
    this.fontSize = 19,
    this.stacked = false,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: borderColor == null
          ? BorderSide.none
          : BorderSide(color: borderColor!, width: 1.5),
    );
    final textStyle = TextStyle(
      color: foreground,
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
    );
    final iconWidget = icon == null
        ? null
        : Icon(icon, color: iconColor ?? foreground, size: fontSize + 5);

    final Widget content = stacked
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (iconWidget != null) iconWidget,
              const SizedBox(height: 4),
              Text(label, style: textStyle),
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

    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: SizedBox(
        height: height,
        child: Material(
          color: background,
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
      ),
    );
  }
}

/// 흰 카드
class SoftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color? borderColor;

  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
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

/// 작은 알약 모양 표시 ("지금 할 일", "승인 전" 등)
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

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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

/// 두 개 중 하나 고르는 칩 (보호자 가족 선택, 운영자 탭)
class ChoiceChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const ChoiceChipButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shape = StadiumBorder(
      side: selected
          ? BorderSide.none
          : const BorderSide(color: AppColors.line, width: 1.5),
    );
    return Material(
      color: selected ? AppColors.night : Colors.white,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: selected ? AppColors.yellow : AppColors.ink,
            ),
          ),
        ),
      ),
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
            : Text(text!,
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
