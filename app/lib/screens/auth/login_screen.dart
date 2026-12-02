import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/api.dart';
import '../../data/session.dart';
import '../../widgets/logo.dart';
import '../../widgets/settings_button.dart';
import 'auth_widgets.dart';
import 'hub_screen.dart';
import 'signup_type_screen.dart';

/// 앱 첫 화면: 휴대폰 번호 + 비밀번호
class LoginScreen extends StatefulWidget {
  /// 위에 띄울 안내 (예: 로그인 만료, 서버 연결 실패). 없으면 안 보임
  final String? notice;

  const LoginScreen({super.key, this.notice});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (_phone.text.trim().isEmpty || _password.text.isEmpty) {
      showMessage(context, '휴대폰 번호와 비밀번호를 입력해 주세요');
      return;
    }
    setState(() => _busy = true);
    try {
      await Session.login(_phone.text.trim(), _password.text);
      if (!mounted) return;
      goHome(context);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) {
        showMessage(context, '서버에 연결할 수 없어요. 서버가 깨어나는 중이면 1분 뒤 다시 눌러 주세요');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      showBack: false,
      children: [
        const Row(children: [HangeoleumLogo(), Spacer(), SettingsButton()]),
        const SizedBox(height: 32),
        if (widget.notice != null) NoticeBox(widget.notice!),
        // 첫 화면(역할 고르기)과 같은 큰 제목
        const Text.rich(
          TextSpan(
            style: TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.w900,
              color: AppColors.ink,
              height: 1.25,
              letterSpacing: -1.5,
            ),
            children: [
              TextSpan(text: '병원 가는 날도\n'),
              TextSpan(text: '든든하게', style: TextStyle(color: AppColors.navy)),
            ],
          ),
        ),
        const SizedBox(height: 36),
        LabeledField(label: '휴대폰 번호', controller: _phone, hint: '01012345678', helper: '예: 01012345678 (- 없이 숫자만)', digits: 11),
        LabeledField(
          label: '비밀번호',
          controller: _password,
          hint: '어르신은 숫자 6자리',
          obscure: true,
        ),
        const SizedBox(height: 6),
        WideButton(label: '로그인', busy: _busy, onPressed: _login),
        const SizedBox(height: 28),
        const Row(
          children: [
            Expanded(child: Divider(color: AppColors.line, thickness: 1.5)),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text('처음 오셨나요?',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.sub)),
            ),
            Expanded(child: Divider(color: AppColors.line, thickness: 1.5)),
          ],
        ),
        const SizedBox(height: 16),
        WideButton(
          label: '회원가입',
          outlined: true,
          color: AppColors.navy,
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupTypeScreen())),
        ),
      ],
    );
  }
}
