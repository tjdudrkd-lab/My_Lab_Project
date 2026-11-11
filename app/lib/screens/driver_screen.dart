import 'package:flutter/material.dart';

class DriverScreen extends StatelessWidget {
  const DriverScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('기사')),
      body: const Center(
        child: Text(
          '기사 화면은 곧 만들어요',
          style: TextStyle(fontSize: 22),
        ),
      ),
    );
  }
}
