import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/api.dart';
import '../../data/session.dart';
import '../../widgets/keep_words_text.dart';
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
    // DESIGN_v2 4-1: 로고 · 큰 제목 · 입력칸 2개 · (빈 공간) · 맨 아래 [로그인] 84 + "처음 오셨나요? 회원가입"
    return AuthPage(
      showBack: false,
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WideButton(label: '로그인', busy: _busy, height: 84, onPressed: _login),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('처음 오셨나요?', style: TextStyle(fontSize: 15, color: AppColors.sub)),
              TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupTypeScreen())),
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), minimumSize: const Size(0, 40)),
                child: const Text('회원가입',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                        decoration: TextDecoration.underline,
                        decorationColor: AppColors.navy)),
              ),
            ],
          ),
        ],
      ),
      children: [
        const Row(children: [HangeoleumLogo(), Spacer(), SettingsButton()]),
        const SizedBox(height: 28),
        if (widget.notice != null) NoticeBox(widget.notice!),
        // 좁은 휴대폰·큰 글자에서 '날 / 도'처럼 낱말이 끊기지 않게 낱말 단위로 줄바꿈
        const KeepWordsText('병원 가는 날도', style: _heading),
        const KeepWordsText('든든하게', style: _headingNavy),
        const SizedBox(height: 28),
        LabeledField(label: '휴대폰 번호', controller: _phone, hint: '예: 01012345678 (- 없이 숫자만)', digits: 11),
        LabeledField(
          label: '비밀번호',
          controller: _password,
          hint: '어르신은 숫자 6자리',
          obscure: true,
        ),
      ],
    );
  }
}

const _heading = TextStyle(
  fontSize: 38,
  fontWeight: FontWeight.w900,
  color: AppColors.ink,
  height: 1.25,
  letterSpacing: -1.5,
);
const _headingNavy = TextStyle(
  fontSize: 38,
  fontWeight: FontWeight.w900,
  color: AppColors.navy,
  height: 1.25,
  letterSpacing: -1.5,
);
