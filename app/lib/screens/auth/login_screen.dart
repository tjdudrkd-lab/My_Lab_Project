import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/api.dart';
import '../../data/session.dart';
import '../role_select_screen.dart';
import 'auth_widgets.dart';
import 'hub_screen.dart';
import 'signup_type_screen.dart';

/// 앱 첫 화면: 휴대폰 번호 + 비밀번호
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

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
      if (mounted) showMessage(context, '서버에 연결할 수 없어요. 백엔드가 켜져 있는지 확인해 주세요');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      showBack: false,
      children: [
        const Text('한걸음',
            style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: AppColors.pine, letterSpacing: -1)),
        const Text('병원 가는 날, 셔틀이 마을까지 모시러 와요',
            style: TextStyle(fontSize: 17, color: AppColors.slate)),
        const SizedBox(height: 40),
        LabeledField(label: '휴대폰 번호', controller: _phone, hint: '01012345678', helper: '예: 01012345678 (- 없이 숫자만)', digits: 11),
        LabeledField(
          label: '비밀번호',
          controller: _password,
          hint: '어르신은 숫자 6자리',
          obscure: true,
        ),
        const SizedBox(height: 8),
        WideButton(label: '로그인', busy: _busy, onPressed: _login),
        const SizedBox(height: 40),
        const Divider(),
        const SizedBox(height: 16),
        const Text('처음 오셨나요?', textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: AppColors.slate)),
        const SizedBox(height: 12),
        WideButton(
          label: '회원가입',
          outlined: true,
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupTypeScreen())),
        ),
        const SizedBox(height: 24),
        // 시연용: 로그인 없이 가짜 데이터로 둘러보기
        TextButton(
          onPressed: () => Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const RoleSelectScreen()), (_) => false),
          child: const Text('로그인 없이 체험하기 (가짜 데이터)', style: TextStyle(fontSize: 15, color: AppColors.slate)),
        ),
      ],
    );
  }
}
