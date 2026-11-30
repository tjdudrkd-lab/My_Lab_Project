import 'dart:async';

import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../widgets/common.dart';
import '../widgets/map_view/map_view.dart';
import '../widgets/open_link.dart';

/// 보호자: 어르신이 탄 셔틀이 지금 어디쯤인지 앱 안 지도로 보기.
/// 지도 그림은 서버 페이지(GET /map, 카카오 지도)가 그리고, 10초마다 위치를 새로 받음.
/// 위치는 어르신이 차에 '승차'한 동안만 보임 (서버가 확인).
class GuardianMapScreen extends StatefulWidget {
  final String elderName;
  final String relation; // "김순자 님" / "어머니"

  const GuardianMapScreen({super.key, required this.elderName, required this.relation});

  @override
  State<GuardianMapScreen> createState() => _GuardianMapScreenState();
}

class _GuardianMapScreenState extends State<GuardianMapScreen> {
  final _repo = ReservationRepository();
  Timer? _timer;
  Map<String, dynamic>? _now; // 서버 /locations/my-elder 에서 받은 이 어르신 상태

  late final String _url = _repo.isServer
      ? '${Api.baseUrl}/map#token=${Uri.encodeComponent(Api.token ?? '')}'
          '&name=${Uri.encodeComponent(widget.elderName)}'
      : '${Api.baseUrl}/map?demo=1'; // 체험 모드: 문막 → 병원으로 움직이는 가짜 차

  @override
  void initState() {
    super.initState();
    if (_repo.isServer) {
      _check();
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _check());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    try {
      final d = await _repo.getElderLocation(widget.elderName);
      if (mounted) setState(() => _now = d);
    } catch (_) {
      // 지도 페이지가 직접 안내하므로 여기서는 조용히 넘어감
    }
  }

  /// 카카오맵(앱/웹)으로 차 위치를 크게 보기
  void _openBig() {
    final d = _now;
    if (!_repo.isServer) {
      showNote(context, '체험 모드에서는 지도 화면 안에서만 볼 수 있어요');
      return;
    }
    if (d == null || d['riding'] != true) {
      showNote(context, (d?['message'] as String?) ?? '셔틀에 타고 계실 때 위치를 볼 수 있어요');
      return;
    }
    final lat = (d['lat'] as num).toDouble(), lng = (d['lng'] as num).toDouble();
    openLink(context, 'https://map.kakao.com/link/map/${Uri.encodeComponent('${widget.elderName} 님 셔틀')},$lat,$lng');
  }

  @override
  Widget build(BuildContext context) {
    final msg = _now?['message'] as String?;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: PhoneFrame(
          child: Column(
            children: [
              AppTopBar(title: '${widget.relation} 셔틀 위치'),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: ColoredBox(color: Colors.white, child: buildMapView(_url)),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                child: Column(
                  children: [
                    Text(
                      _repo.isServer
                          ? (msg ?? '위치는 차에 타고 계실 때만 보여요')
                          : '체험 모드예요. 실제 위치가 아니에요.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14, color: AppColors.sub),
                    ),
                    const SizedBox(height: 10),
                    PillButton(
                      label: '카카오맵으로 크게 보기',
                      icon: Icons.open_in_new,
                      background: Colors.white,
                      foreground: AppColors.ink,
                      borderColor: AppColors.line,
                      height: 60,
                      fontSize: 17,
                      onPressed: _openBig,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
