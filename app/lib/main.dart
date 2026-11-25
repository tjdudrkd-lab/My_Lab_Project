import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'screens/auth/login_screen.dart';

void main() {
  runApp(const HangeoleumApp());
}

class HangeoleumApp extends StatelessWidget {
  const HangeoleumApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '한걸음',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.navy),
        scaffoldBackgroundColor: AppColors.background,
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.night,
          contentTextStyle: TextStyle(fontSize: 16, color: Colors.white),
        ),
      ),
      // 첫 화면: 로그인 (로그인 없이 보려면 로그인 화면 아래 '개발용: 로그인 없이 둘러보기')
      home: const LoginScreen(),
    );
  }
}
