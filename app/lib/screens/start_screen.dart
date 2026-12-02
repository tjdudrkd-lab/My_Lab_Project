import 'dart:async';

import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/session.dart';
import '../widgets/logo.dart';
import 'auth/hub_screen.dart';
import 'auth/login_screen.dart';

/// 앱을 켜면 맨 처음 잠깐 보이는 화면.
/// 저장된 로그인이 살아 있으면 바로 내 화면(허브), 없거나 만료면 로그인 화면으로.
/// 무료 배포 서버는 잠들어 있으면 깨는 데 1분쯤 걸려서, 몇 초 지나면 안내 문구를 보여 줌.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  bool _slow = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _slow = true);
    });
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final result = await Session.restore();
    if (!mounted) return;
    _timer?.cancel();
    if (result == RestoreResult.restored) {
      goHome(context); // 승인된 역할이 있으면 내 화면 모음, 아니면 심사 중 화면
      return;
    }
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => LoginScreen(
        notice: result == RestoreResult.offline
            ? '서버에 연결하지 못했어요. 인터넷을 확인하고 잠시 뒤 다시 로그인해 주세요.'
            : null,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HangeoleumLogo(),
                const SizedBox(height: 28),
                const SizedBox(
                  width: 36,
                  height: 36,
                  child: CircularProgressIndicator(strokeWidth: 3.5, color: AppColors.navy),
                ),
                const SizedBox(height: 18),
                AnimatedOpacity(
                  opacity: _slow ? 1 : 0,
                  duration: const Duration(milliseconds: 300),
                  child: const Text(
                    '서버를 깨우는 중이에요\n처음엔 1분쯤 걸릴 수 있어요',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, height: 1.5, fontWeight: FontWeight.w600, color: AppColors.sub),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
