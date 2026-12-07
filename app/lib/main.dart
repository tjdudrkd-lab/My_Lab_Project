import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'data/api.dart';
import 'data/session.dart';
import 'data/text_size.dart';
import 'screens/auth/login_screen.dart';
import 'screens/start_screen.dart';
import 'widgets/ratio_scale.dart';

/// 어느 화면에서든 로그인 화면으로 보낼 때 씀 (로그인 만료)
final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await TextSize.load(); // 설정에서 고른 글자 크기
  // 쓰는 중에 서버가 "로그인 만료(401)"라고 하면: 저장된 로그인 지우고 로그인 화면으로
  Api.onLoginExpired = () async {
    if (!Session.loggedIn) return;
    await Session.clear();
    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen(notice: '로그인이 만료됐어요. 다시 로그인해 주세요.')),
      (_) => false,
    );
  };
  runApp(const HangeoleumApp());
}

class HangeoleumApp extends StatelessWidget {
  const HangeoleumApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: '한걸음',
      // 화면 비율 맞춤(RatioScale): 기준 폭 390 모양을 휴대폰 폭에 맞춰 0.9~1.2배로 통째로 늘리고 줄임
      // 글자 크기: 휴대폰 설정 × 앱 설정(톱니바퀴). 바꾸면 모든 화면이 바로 다시 그려짐
      builder: (context, child) => RatioScale(
        child: ValueListenableBuilder<int>(
          valueListenable: TextSize.level,
          builder: (context, _, __) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextSize.combine(mq.textScaler)),
              child: child ?? const SizedBox.shrink(),
            );
          },
        ),
      ),
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        // 주색을 정확히 네이비로, 카드·창에 보랏빛 덧칠(surfaceTint) 없이 흰색 그대로
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.navy,
          primary: AppColors.navy,
          onPrimary: Colors.white,
          secondary: AppColors.yellow,
          onSecondary: AppColors.ink,
          error: AppColors.red,
          surface: Colors.white,
          onSurface: AppColors.ink,
          surfaceTint: Colors.transparent,
        ),
        scaffoldBackgroundColor: AppColors.background,
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.night,
          contentTextStyle: const TextStyle(fontSize: 16, color: Colors.white, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        // 확인 창 (승인할까요?, 안내문 고치기 등): 흰 둥근 카드 + 굵은 제목
        // (DESIGN_v2 5장) 모서리 28, 제목 20 w900, 본문 15 sub
        dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          titleTextStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.ink),
          contentTextStyle: const TextStyle(fontSize: 15, height: 1.5, color: AppColors.sub),
        ),
        // 아래에서 올라오는 고르기 창 (사진/글자 고르기 등)
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        ),
        // 확인 쪽 버튼: navy 알약 높이 48 (되돌릴 수 없는 것은 화면에서 night 로)
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.navy,
            foregroundColor: Colors.white,
            minimumSize: const Size(88, 48),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            shape: const StadiumBorder(),
          ),
        ),
        // 취소 쪽: 글자 버튼 sub
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.sub,
            minimumSize: const Size(64, 48),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        // 입력칸 공통 (DESIGN_v2 4-1): 흰 바탕 + line 2px, 모서리 16
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          hintStyle: const TextStyle(color: AppColors.faint, fontWeight: FontWeight.w600),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: AppColors.line, width: 2),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: AppColors.line, width: 2),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: AppColors.navy, width: 2),
          ),
        ),
        checkboxTheme: CheckboxThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.navy),
        dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1.5),
      ),
      // 첫 화면: 저장된 로그인 확인 → 내 화면 또는 로그인 화면
      home: const StartScreen(),
    );
  }
}
