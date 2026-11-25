import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/api.dart';
import '../../data/auth_repository.dart';
import 'auth_widgets.dart';

/// 보호자: 어르신 화면의 6자리 번호 입력 → 연결 요청
class GuardianLinkScreen extends StatefulWidget {
  const GuardianLinkScreen({super.key});

  @override
  State<GuardianLinkScreen> createState() => _GuardianLinkScreenState();
}

class _GuardianLinkScreenState extends State<GuardianLinkScreen> {
  final _repo = AuthRepository();
  final _code = TextEditingController();
  List<Map<String, dynamic>> _elders = [];
  List<Map<String, dynamic>> _waiting = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await _repo.links();
      if (!mounted) return;
      setState(() {
        _elders = res['elders'] ?? [];
        _waiting = res['waiting'] ?? [];
      });
    } catch (_) {
      if (mounted) showMessage(context, '서버에 연결할 수 없어요');
    }
  }

  Future<void> _send() async {
    final code = _code.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      showMessage(context, '숫자 6개를 입력해 주세요');
      return;
    }
    setState(() => _busy = true);
    try {
      final link = await _repo.requestLink(code);
      if (!mounted) return;
      _code.clear();
      showMessage(context, '${link['elder_name']} 님 휴대폰에 확인 화면이 떴어요. [예]를 누르시면 연결돼요');
      _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, '서버에 연결할 수 없어요');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: '어르신 연결하기',
      children: [
        const Text('어르신 앱의 [보호자 연결 번호] 화면에 나온\n숫자 6개를 입력해 주세요',
            style: TextStyle(fontSize: 18, height: 1.5, color: AppColors.slate)),
        const SizedBox(height: 20),
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: 12),
          decoration: InputDecoration(
            hintText: '000000',
            counterText: '',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 16),
        WideButton(label: '연결 요청 보내기', busy: _busy, onPressed: _send),
        const SizedBox(height: 16),
        const NoticeBox('번호를 보내면 어르신 휴대폰에 확인 화면이 떠요. 어르신이 [예]를 누르면 연결이 끝나요.\n'
            '어르신이 휴대폰을 쓰기 어려우시면 운영 담당자에게 연결을 부탁할 수도 있어요.'),
        if (_waiting.isNotEmpty) ...[
          const Text('어르신 수락 기다리는 중', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          for (final w in _waiting)
            Card(child: ListTile(title: Text('${w['elder_name']} 님', style: const TextStyle(fontSize: 19)))),
          const SizedBox(height: 12),
        ],
        const Text('연결된 어르신', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (_elders.isEmpty) const Text('아직 없어요', style: TextStyle(fontSize: 17, color: AppColors.slate)),
        for (final e in _elders)
          Card(
            child: ListTile(
              leading: const Icon(Icons.elderly, size: 32, color: AppColors.pine),
              title: Text('${e['elder_name']} 님', style: const TextStyle(fontSize: 19)),
            ),
          ),
        const SizedBox(height: 12),
        TextButton(onPressed: _load, child: const Text('새로고침', style: TextStyle(fontSize: 16))),
      ],
    );
  }
}
