import 'dart:async';

import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/api.dart';
import '../../data/auth_repository.dart';
import 'auth_widgets.dart';

/// 어르신: 보호자 연결 번호 6자리 + 들어온 연결 요청 수락
class LinkCodeScreen extends StatefulWidget {
  const LinkCodeScreen({super.key});

  @override
  State<LinkCodeScreen> createState() => _LinkCodeScreenState();
}

class _LinkCodeScreenState extends State<LinkCodeScreen> {
  final _repo = AuthRepository();
  String? _code;
  DateTime? _expires;
  Timer? _timer;
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _guardians = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _newCode();
    _loadLinks();
    // 1초마다 남은 시간 갱신, 5초마다 연결 요청 확인
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {});
      if (t.tick % 5 == 0) _loadLinks();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _newCode() async {
    setState(() => _busy = true);
    try {
      final res = await _repo.createLinkCode();
      if (!mounted) return;
      setState(() {
        _code = res['code'] as String;
        _expires = DateTime.parse(res['expires_at'] as String).toLocal();
      });
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, '서버에 연결할 수 없어요');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadLinks() async {
    try {
      final res = await _repo.links();
      if (!mounted) return;
      setState(() {
        _requests = res['requests'] ?? [];
        _guardians = res['guardians'] ?? [];
      });
    } catch (_) {}
  }

  Future<void> _respond(Map<String, dynamic> link, bool accept) async {
    try {
      await _repo.respondLink(link['link_id'] as String, accept);
      if (!mounted) return;
      showMessage(context, accept ? '${link['guardian_name']} 님과 연결됐어요' : '연결하지 않았어요');
      _loadLinks();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  String get _left {
    if (_expires == null) return '';
    final s = _expires!.difference(DateTime.now()).inSeconds;
    if (s <= 0) return '시간이 지났어요. 새 번호를 받아 주세요';
    return '${s ~/ 60}분 ${s % 60}초 동안 쓸 수 있어요';
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: '보호자 연결',
      children: [
        // 보호자가 번호를 입력하면 확인 질문을 먼저 크게 보여 줌
        for (final r in _requests)
          Container(
            margin: const EdgeInsets.only(bottom: 20),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.pine, width: 2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${r['guardian_name']} 님을\n보호자로 연결할까요?',
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.35)),
                const SizedBox(height: 8),
                Text('관계: ${r['relation'] ?? '-'} · 010-****-${r['guardian_phone_tail']}',
                    style: const TextStyle(fontSize: 18, color: AppColors.slate)),
                const SizedBox(height: 8),
                const Text('연결하면 병원 가는 날, 준비할 것, 탑승·귀가 알림을 같이 볼 수 있어요',
                    style: TextStyle(fontSize: 16, height: 1.5)),
                const SizedBox(height: 16),
                WideButton(label: '예, 연결할게요', onPressed: () => _respond(r, true)),
                const SizedBox(height: 10),
                WideButton(
                    label: '아니요, 모르는 사람이에요',
                    outlined: true,
                    color: Colors.red.shade800,
                    onPressed: () => _respond(r, false)),
              ],
            ),
          ),
        const Text('가족에게 아래 숫자 6개를\n불러 주거나 보여 주세요',
            style: TextStyle(fontSize: 22, height: 1.4, color: AppColors.ink)),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.pine, width: 2),
          ),
          child: Column(
            children: [
              Text(
                _code == null ? '······' : _code!.split('').join(' '),
                style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w800, color: AppColors.pine, letterSpacing: 2),
              ),
              const SizedBox(height: 12),
              Text(_left, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        WideButton(label: '새 번호 받기', outlined: true, busy: _busy, onPressed: _newCode),
        const SizedBox(height: 24),
        const Text('연결된 보호자', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (_guardians.isEmpty) const Text('아직 없어요', style: TextStyle(fontSize: 17, color: AppColors.slate)),
        for (final g in _guardians)
          Card(
            child: ListTile(
              leading: const Icon(Icons.person, size: 32),
              title: Text('${g['guardian_name']} (${g['relation'] ?? '-'})', style: const TextStyle(fontSize: 19)),
            ),
          ),
      ],
    );
  }
}
