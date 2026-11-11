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
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.pine),
        scaffoldBackgroundColor: AppColors.background,
      ),
      home: const RoleSelectScreen(),
    );
  }
}
