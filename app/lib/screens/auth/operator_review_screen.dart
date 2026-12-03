import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app_colors.dart';
import '../../data/api.dart';
import '../../data/auth_repository.dart';
import '../../data/session.dart';
import '../../widgets/common.dart';
import 'auth_widgets.dart';

/// 운영자: 가입 심사 (서류 대면 확인 체크 → 승인/반려) + 초대 코드 만들기
class OperatorReviewScreen extends StatefulWidget {
  const OperatorReviewScreen({super.key});

  @override
  State<OperatorReviewScreen> createState() => _OperatorReviewScreenState();
}

class _OperatorReviewScreenState extends State<OperatorReviewScreen> {
  final _repo = AuthRepository();
  List<Map<String, dynamic>> _items = [];
  final Set<String> _checked = {}; // 서류 확인 체크한 신청
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await _repo.requests();
      if (!mounted) return;
      setState(() => _items = list);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, '서버에 연결할 수 없어요');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _approve(Map<String, dynamic> item) async {
    final id = item['request_id'] as String;
    try {
      await _repo.review(id, approve: true, docsChecked: _checked.contains(id));
      if (!mounted) return;
      showMessage(context, '${item['user']['name']} 님 승인했어요');
      _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _reject(Map<String, dynamic> item) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('반려 사유'),
        content: TextField(controller: reason, decoration: const InputDecoration(hintText: '예: 신분증 확인 필요')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.night, foregroundColor: AppColors.yellow),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('반려'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _repo.review(item['request_id'] as String, approve: false, reason: reason.text.trim());
      if (!mounted) return;
      showMessage(context, '반려했어요');
      _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _invite(String role) async {
    try {
      final inv = await _repo.createInvite(role);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${roleKo[role]} 초대 코드'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(inv['code'] as String,
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 2)),
              const SizedBox(height: 8),
              Text('소속: ${inv['org']}\n7일 동안 1번 쓸 수 있어요', textAlign: TextAlign.center),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Clipboard.setData(ClipboardData(text: inv['code'] as String)),
              child: const Text('복사'),
            ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('닫기')),
          ],
        ),
      );
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  String _detail(Map<String, dynamic> u) {
    final parts = <String>[
      if (u['age'] != null) '만 ${u['age']}세',
      if (u['phone'] != null) u['phone'] as String,
      if (u['pickup_stop_name'] != null) u['pickup_stop_name'] as String,
      if (u['relation'] != null) '관계: ${u['relation']}',
      if (u['org'] != null) '소속: ${u['org']}',
      if (u['vehicle'] != null) '${(u['vehicle'] as String).substring(1)}호차',
      if (u['proxy_signup'] == true) '가족 대리 신청',
    ];
    return parts.join(' · ');
  }

  Widget _card(Map<String, dynamic> item) {
    final u = Map<String, dynamic>.from(item['user'] as Map);
    final id = item['request_id'] as String;
    final role = item['role'] as String;
    final docs = {
      'elder': '신분증(나이·주소) 확인',
      'guardian': '가족관계증명서(또는 재직 확인서) 확인',
      'driver': '운전면허증 확인',
      'operator': '재직 확인',
    }[role]!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text('${u['name']}',
                      style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: AppColors.ink)),
                ),
                const SizedBox(width: 8),
                Tag(
                  text: item['type'] == 'add_role' ? '${roleKo[role]} 추가' : roleKo[role]!,
                  background: AppColors.navyTint,
                  foreground: AppColors.navy,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(_detail(u), style: const TextStyle(fontSize: 15, color: AppColors.sub, height: 1.5)),
            const SizedBox(height: 12),
            AuthCheck(
              text: docs,
              value: _checked.contains(id),
              onChanged: (v) => setState(() => v ? _checked.add(id) : _checked.remove(id)),
            ),
            Row(
              children: [
                Expanded(
                  child: WideButton(
                    label: '반려',
                    outlined: true,
                    color: AppColors.red,
                    height: 52,
                    onPressed: () => _reject(item),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: WideButton(
                    label: '승인',
                    height: 52,
                    onPressed: _checked.contains(id) ? () => _approve(item) : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: '가입 심사',
      children: [
        Row(
          children: [
            Expanded(
                child: WideButton(label: '기사 초대 코드', outlined: true, height: 52, onPressed: () => _invite('driver'))),
            const SizedBox(width: 10),
            Expanded(
                child: WideButton(
                    label: '운영자 초대 코드', outlined: true, height: 52, onPressed: () => _invite('operator'))),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Text('심사 대기 ${_items.length}건',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.ink)),
            const Spacer(),
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh, color: AppColors.navy, size: 20),
              label: const Text('새로고침',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.navy)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loading) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
        if (!_loading && _items.isEmpty) const AuthEmptyText('심사할 신청이 없어요'),
        for (final item in _items) _card(item),
      ],
    );
  }
}
