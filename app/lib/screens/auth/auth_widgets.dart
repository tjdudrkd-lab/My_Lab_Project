import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app_colors.dart';

/// 로그인·가입 화면들이 같이 쓰는 작은 부품

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message, style: const TextStyle(fontSize: 18))),
  );
}

/// 가운데 정렬 + 최대 폭 520 + 스크롤되는 기본 화면
class AuthPage extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final bool showBack;

  const AuthPage({super.key, this.title, required this.children, this.showBack = true});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: showBack
          ? AppBar(
              backgroundColor: AppColors.background,
              title: title == null ? null : Text(title!, style: const TextStyle(fontWeight: FontWeight.w700)),
            )
          : null,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: EdgeInsets.fromLTRB(24, showBack ? 8 : 48, 24, 32),
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

/// 제목이 위에 붙은 큰 입력칸
class LabeledField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? helper;
  final bool obscure;
  final TextInputType? keyboard;
  final ValueChanged<String>? onChanged;

  /// 숫자만 받는 칸이면 최대 자릿수 (휴대폰 11, 생년월일 8). - 는 입력 안 됨
  final int? digits;

  const LabeledField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.helper,
    this.obscure = false,
    this.keyboard,
    this.onChanged,
    this.digits,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink)),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            obscureText: obscure,
            keyboardType: digits != null ? TextInputType.number : keyboard,
            inputFormatters: digits != null
                ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(digits)]
                : null,
            onChanged: onChanged,
            style: const TextStyle(fontSize: 20),
            decoration: InputDecoration(
              hintText: hint,
              helperText: helper,
              helperStyle: const TextStyle(fontSize: 14),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }
}

/// 제목이 위에 붙은 고르기 칸
class LabeledDropdown extends StatelessWidget {
  final String label;
  final String? value;
  final String hint;
  final Map<String, String> options; // 값 → 보여줄 글자
  final ValueChanged<String?> onChanged;

  const LabeledDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.hint,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.black26),
            ),
            child: DropdownButton<String>(
              isExpanded: true,
              underline: const SizedBox.shrink(),
              value: value,
              hint: Text(hint, style: const TextStyle(fontSize: 18)),
              style: const TextStyle(fontSize: 19, color: AppColors.ink),
              items: options.entries
                  .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// 꽉 찬 큰 버튼 (진행 중이면 빙글빙글)
class WideButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool outlined;
  final Color color;

  const WideButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.outlined = false,
    this.color = AppColors.pine,
  });

  @override
  Widget build(BuildContext context) {
    final child = busy
        ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3))
        : Text(label, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700));
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    const size = Size.fromHeight(62);
    return outlined
        ? OutlinedButton(
            onPressed: busy ? null : onPressed,
            style: OutlinedButton.styleFrom(
                minimumSize: size, shape: shape, foregroundColor: color, side: BorderSide(color: color, width: 1.5)),
            child: child,
          )
        : FilledButton(
            onPressed: busy ? null : onPressed,
            style: FilledButton.styleFrom(minimumSize: size, shape: shape, backgroundColor: color),
            child: child,
          );
  }
}

/// 연한 색 안내 상자
class NoticeBox extends StatelessWidget {
  final String text;
  final Color color;

  const NoticeBox(this.text, {super.key, this.color = AppColors.noticeBg});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
      child: Text(text, style: const TextStyle(fontSize: 16, height: 1.5, color: AppColors.ink)),
    );
  }
}
