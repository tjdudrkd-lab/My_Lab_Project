import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'screens/role_select_screen.dart';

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
        dialogTheme: DialogThemeData(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          titleTextStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.ink),
          contentTextStyle: const TextStyle(fontSize: 16, height: 1.5, color: AppColors.sub),
        ),
        // 아래에서 올라오는 고르기 창 (사진/글자 고르기 등)
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.navy,
            foregroundColor: Colors.white,
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.navy,
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        checkboxTheme: CheckboxThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.navy),
        dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1.5),
      ),
      home: const RoleSelectScreen(),
    );
  }
}
