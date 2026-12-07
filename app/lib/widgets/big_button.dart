import 'package:flutter/material.dart';
import '../app_colors.dart';
import 'keep_words_text.dart';

/// 아이콘 + 큰 제목 + 설명 한 줄짜리 큰 버튼 (가입 유형 고르기, 로그인 뒤 내 화면 모음).
/// 첫 화면(역할 고르기) 카드와 같은 모양:
/// - 진한 색(네이비): 흰 글자 + 장식 원 + 오른쪽 동그란 화살표. large=true면 크게 (어르신용)
/// - 노랑: 진한 글자 + 오른쪽 > 표시
/// - 흰색: 연한 테두리 + 네이비 동그라미 아이콘 + 오른쪽 > 표시
class BigButton extends StatelessWidget {
  final String label;
  final String description;
  final IconData icon;
  final Color color;
  final bool large;
  final VoidCallback? onTap;

  const BigButton({
    super.key,
    required this.label,
    required this.description,
    required this.icon,
    required this.color,
    required this.onTap,
    this.large = false,
  });

  bool get _dark => color.computeLuminance() < 0.4;
  bool get _white => color == Colors.white;

  Widget _circle(double size, Color c) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      );

  @override
  Widget build(BuildContext context) {
    final fg = _dark ? Colors.white : AppColors.ink;
    final radius = BorderRadius.circular(large ? 32 : 26);
    final shape = RoundedRectangleBorder(
      borderRadius: radius,
      side: _white ? const BorderSide(color: AppColors.line, width: 2) : BorderSide.none,
    );

    final iconBadge = Container(
      width: large ? 56 : 46,
      height: large ? 56 : 46,
      decoration: BoxDecoration(
        color: _dark
            ? Colors.white.withAlpha(36)
            : _white
                ? AppColors.navyTint
                : Colors.white.withAlpha(150),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: _dark ? Colors.white : AppColors.navy, size: large ? 30 : 26),
    );

    // 크게(large)는 색과 상관없이 동그란 화살표 (어르신·보호자 큰 카드가 같은 모양)
    final end = (_dark || large)
        ? Container(
            width: large ? 56 : 44,
            height: large ? 56 : 44,
            decoration: const BoxDecoration(color: AppColors.night, shape: BoxShape.circle),
            child: Icon(Icons.arrow_forward, color: AppColors.yellow, size: large ? 26 : 22),
          )
        : Icon(Icons.chevron_right, color: _white ? AppColors.navy : AppColors.ink, size: 28);

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        KeepWordsText(
          label,
          style: TextStyle(
            color: fg,
            fontSize: large ? 30 : 21,
            fontWeight: large ? FontWeight.w900 : FontWeight.w800,
            letterSpacing: large ? -1 : -0.3,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        KeepWordsText(
          description,
          style: TextStyle(
            color: _dark ? Colors.white.withAlpha(225) : (_white ? AppColors.sub : AppColors.ink),
            fontSize: large ? 16 : 14,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
      ],
    );

    final body = large
        // 크게: 위에 아이콘, 아래에 제목 + 동그란 화살표 (첫 화면 어르신 카드와 같은 배치)
        ? Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                iconBadge,
                const SizedBox(height: 28),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [Expanded(child: text), const SizedBox(width: 12), end],
                ),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
            child: Row(
              children: [iconBadge, const SizedBox(width: 14), Expanded(child: text), const SizedBox(width: 8), end],
            ),
          );

    return Material(
      color: color,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Stack(
          children: [
            if (_dark) ...[
              Positioned(right: -36, top: -36, child: _circle(large ? 170 : 110, AppColors.navySoft)),
              if (large) Positioned(right: 70, top: 78, child: _circle(56, AppColors.navySoft.withAlpha(200))),
            ] else if (large && !_white) ...[
              // 노랑 큰 카드: 흰 반투명 장식 원
              Positioned(right: -36, top: -36, child: _circle(170, Colors.white.withAlpha(90))),
              Positioned(right: 70, top: 78, child: _circle(56, Colors.white.withAlpha(70))),
            ],
            body,
          ],
        ),
      ),
    );
  }
}
