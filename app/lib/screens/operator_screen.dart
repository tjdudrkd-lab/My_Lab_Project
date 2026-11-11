import 'package:flutter/material.dart';

class OperatorScreen extends StatelessWidget {
  const OperatorScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('운영자')),
      body: const Center(
        child: Text(
          '운영자 화면은 곧 만들어요',
          style: TextStyle(fontSize: 22),
        ),
      ),
    );
  }
}
