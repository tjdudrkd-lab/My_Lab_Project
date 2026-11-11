import 'package:flutter/material.dart';

/// 아이콘 + 큰 제목 + 설명 한 줄짜리 큰 버튼.
/// large=true면 어르신용으로 더 크게 그림.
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

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(large ? 24 : 18);
    return Material(
      color: color,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: large ? 150 : 96),
          padding: EdgeInsets.all(large ? 24 : 18),
          child: Row(
            children: [
              Icon(icon, color: Colors.white, size: large ? 56 : 36),
              SizedBox(width: large ? 20 : 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: large ? 32 : 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: TextStyle(
                        color: const Color(0xE6FFFFFF),
                        fontSize: large ? 18 : 15,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
