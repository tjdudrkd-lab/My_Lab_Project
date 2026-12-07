import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app_colors.dart';
import '../../widgets/common.dart';
import '../../widgets/keep_words_text.dart';

/// 로그인·가입 화면들이 같이 쓰는 작은 부품 (D 작성, 디자인은 앱 다른 화면과 같게 맞춤)
/// 모양: 휴대폰 폭 화면 · 왼쪽 위 < 뒤로가기 + 굵은 제목 · 흰 둥근 카드 · 네이비/노랑 버튼

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message, style: const TextStyle(fontSize: 16))));
}

/// 기본 화면: 앱 공통 틀(AppPage)과 같은 폭·배경·위 줄. bottom 은 맨 아래 고정 버튼 (DESIGN_v2 P10)
class AuthPage extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  final bool showBack;
  final Widget? bottom;

  const AuthPage({super.key, this.title, required this.children, this.showBack = true, this.bottom});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      top: showBack ? AppTopBar(title: title ?? '') : null,
      padding: EdgeInsets.fromLTRB(20, showBack ? 4 : 28, 20, 24),
      bottom: bottom,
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

/// 입력칸 공통 모양 (DESIGN_v2 4-1): 흰 바탕 · 모서리 16 · line 2px · 누르면 네이비 테두리 · 높이 58
InputDecoration authInputDecoration({String? hint, String? helper}) {
  OutlineInputBorder border(Color c, double w) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: AppColors.faint, fontWeight: FontWeight.w500),
    helperText: helper,
    helperStyle: const TextStyle(fontSize: 14, color: AppColors.sub),
    helperMaxLines: 2,
    counterText: '',
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    border: border(AppColors.line, 2),
    enabledBorder: border(AppColors.line, 2),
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
          Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            obscureText: obscure,
            keyboardType: digits != null ? TextInputType.number : keyboard,
            inputFormatters: digits != null
                ? [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(digits)]
                : null,
            onChanged: onChanged,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink),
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
          Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: value == null ? AppColors.line : AppColors.navy, width: 2),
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

/// 동의·선택 체크 (흰 카드: 왼쪽 글자 · 오른쪽 체크 칸 30, 켜면 네이비 + 흰 체크)
class AuthCheck extends StatelessWidget {
  final String text;
  final bool value;
  final ValueChanged<bool> onChanged;

  const AuthCheck({super.key, required this.text, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: value ? AppColors.navy : AppColors.line, width: 2),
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
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(text,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink, height: 1.4)),
                ),
                const SizedBox(width: 8),
                CheckBox30(value: value, onChanged: onChanged),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 꽉 찬 큰 버튼 (진행 중이면 빙글빙글). 모양은 앱의 PillButton 과 같음 (모서리 22, 높이 62)
/// outlined=true: 흰 바탕 + 연한 테두리 + color 글자. 누를 수 없으면 line 바탕 + sub 글자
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
    this.height = 62,
  });

  @override
  Widget build(BuildContext context) {
    final off = onPressed == null;
    final fg = off ? AppColors.sub : (outlined ? color : (color == AppColors.yellow ? AppColors.ink : Colors.white));
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(height >= 80 ? 26 : 22),
      side: outlined && !off ? const BorderSide(color: AppColors.line, width: 2) : BorderSide.none,
    );
    final enabled = onPressed != null && !busy;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Material(
        color: off ? AppColors.line : (outlined ? Colors.white : color),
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
                        style: TextStyle(
                            fontSize: height >= 80 ? 23 : (height < 56 ? 16 : 17),
                            fontWeight: height >= 80 ? FontWeight.w900 : FontWeight.w800,
                            color: fg)),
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
            child: KeepWordsText(text,
                style: const TextStyle(fontSize: 15, height: 1.55, fontWeight: FontWeight.w600, color: AppColors.ink)),
          ),
        ],
      ),
    );
  }
}
