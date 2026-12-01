import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app_colors.dart';
import '../../widgets/common.dart';

/// 로그인·가입 화면들이 같이 쓰는 작은 부품 (D 작성, 디자인은 앱 다른 화면과 같게 맞춤)
/// 모양: 휴대폰 폭 화면 · 왼쪽 위 < 뒤로가기 + 굵은 제목 · 흰 둥근 카드 · 네이비/노랑 버튼

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message, style: const TextStyle(fontSize: 16))));
}

/// 기본 화면: 앱 공통 틀(AppPage)과 같은 폭·배경·위 줄
class AuthPage extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final bool showBack;

  const AuthPage({super.key, this.title, required this.children, this.showBack = true});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      top: showBack ? AppTopBar(title: title ?? '') : null,
      padding: EdgeInsets.fromLTRB(20, showBack ? 4 : 28, 20, 32),
      children: children,
    );
  }
}

/// 굵은 작은 제목 ("연결된 보호자" 등)
class AuthSectionTitle extends StatelessWidget {
  final String text;

  const AuthSectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
    );
  }
}

/// 흰 카드 한 줄 (연결된 사람 목록 등): 동그란 아이콘 + 글자 + 오른쪽 표시
class AuthListTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? sub;
  final Widget? trailing;

  const AuthListTile({super.key, required this.icon, required this.title, this.sub, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(color: AppColors.navyTint, shape: BoxShape.circle),
              child: Icon(icon, color: AppColors.navy, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
                  if (sub != null)
                    Text(sub!, style: const TextStyle(fontSize: 14, color: AppColors.sub)),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// 비어 있을 때 회색 한 줄
class AuthEmptyText extends StatelessWidget {
  final String text;

  const AuthEmptyText(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(text, style: const TextStyle(fontSize: 16, color: AppColors.sub)),
    );
  }
}

/// 입력칸 공통 모양: 흰 바탕 · 둥근 모서리 · 연한 테두리 · 누르면 네이비 테두리
InputDecoration authInputDecoration({String? hint, String? helper}) {
  OutlineInputBorder border(Color c, double w) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: AppColors.faint, fontWeight: FontWeight.w500),
    helperText: helper,
    helperStyle: const TextStyle(fontSize: 14, color: AppColors.sub),
    helperMaxLines: 2,
    counterText: '',
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
    border: border(AppColors.line, 1.5),
    enabledBorder: border(AppColors.line, 1.5),
    focusedBorder: border(AppColors.navy, 2),
  );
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

  /// 칸 오른쪽 끝에 붙는 버튼 (예: 비밀번호 보기 눈 아이콘)
  final Widget? suffix;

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
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            obscureText: obscure,
            keyboardType: digits != null ? TextInputType.number : keyboard,
            inputFormatters: digits != null
                ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(digits)]
                : null,
            onChanged: onChanged,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: AppColors.ink),
            decoration: authInputDecoration(hint: hint, helper: helper).copyWith(suffixIcon: suffix),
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
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: value == null ? AppColors.line : AppColors.navy, width: value == null ? 1.5 : 2),
            ),
            child: DropdownButton<String>(
              isExpanded: true,
              underline: const SizedBox.shrink(),
              icon: const Icon(Icons.keyboard_arrow_down, color: AppColors.navy, size: 28),
              borderRadius: BorderRadius.circular(18),
              dropdownColor: Colors.white,
              value: value,
              hint: Text(hint, style: const TextStyle(fontSize: 18, color: AppColors.faint, fontWeight: FontWeight.w500)),
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: AppColors.ink),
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

/// 동의·선택 체크 (흰 카드 안 큰 체크 상자)
class AuthCheck extends StatelessWidget {
  final String text;
  final bool value;
  final ValueChanged<bool> onChanged;

  const AuthCheck({super.key, required this.text, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: value ? AppColors.navy : AppColors.line, width: value ? 2 : 1.5),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: value ? AppColors.navyTint : Colors.white,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                Icon(value ? Icons.check_box : Icons.check_box_outline_blank,
                    color: value ? AppColors.navy : AppColors.faint, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(text,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink, height: 1.4)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 꽉 찬 큰 버튼 (진행 중이면 빙글빙글). 모양은 앱의 PillButton 과 같음
/// outlined=true: 흰 바탕 + 연한 테두리 + color 글자
class WideButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool outlined;
  final Color color;
  final double height;

  const WideButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.outlined = false,
    this.color = AppColors.navy,
    this.height = 60,
  });

  @override
  Widget build(BuildContext context) {
    final fg = outlined ? color : Colors.white;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: outlined ? const BorderSide(color: AppColors.line, width: 1.5) : BorderSide.none,
    );
    final enabled = onPressed != null && !busy;
    return Opacity(
      opacity: onPressed == null ? 0.5 : 1,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Material(
          color: outlined ? Colors.white : color,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: enabled ? onPressed : null,
            child: Center(
              child: busy
                  ? SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: fg))
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: TextStyle(fontSize: height < 56 ? 17 : 19, fontWeight: FontWeight.w800, color: fg)),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 연한 노란 안내 상자 (i 아이콘)
class NoticeBox extends StatelessWidget {
  final String text;
  final Color color;

  const NoticeBox(this.text, {super.key, this.color = AppColors.yellowTint});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(18)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.amber, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: const TextStyle(fontSize: 15, height: 1.55, fontWeight: FontWeight.w600, color: AppColors.ink)),
          ),
        ],
      ),
    );
  }
}
