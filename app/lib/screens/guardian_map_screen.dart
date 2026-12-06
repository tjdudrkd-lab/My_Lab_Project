import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/map_view/map_view.dart';
import '../widgets/open_link.dart';

/// 보호자: 어르신이 탄 셔틀이 지금 어디쯤인지 앱 안 지도로 보기.
/// 지도 그림은 서버 페이지(GET /map, 카카오 지도)가 그리고, 10초마다 위치를 새로 받음.
/// 위치는 어르신이 차에 '승차'한 동안만 보임 (서버가 확인).
/// 디자인: DESIGN_v2 4-5 (위 네이비 카드 "집 도착까지 약 15분" · 지도 · 맨 아래 [기사님께 전화])
class GuardianMapScreen extends StatefulWidget {
  final String elderName;
  final String relation; // "김순자 님" / "어머니"
  final String driverPhone; // 기사님 번호 (없으면 운영센터 안내)

  const GuardianMapScreen(
      {super.key, required this.elderName, required this.relation, this.driverPhone = ''});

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

  Future<void> _call() async {
    if (widget.driverPhone.isEmpty) {
      showNote(context, '기사님 연락처가 아직 없어요. 운영센터 033-000-0000');
      return;
    }
    var ok = false;
    try {
      ok = await launchUrl(Uri(scheme: 'tel', path: widget.driverPhone));
    } catch (_) {}
    if (!ok && mounted) showNote(context, '기사님 ${widget.driverPhone}');
  }

  /// 위 네이비 카드: 왼쪽 "집 도착까지 / 약 15분", 오른쪽 "1호차 / 귀가 중"
  Widget _summary() {
    final d = _now;
    final riding = d?['riding'] == true;
    final back = d?['leg'] == '오는편';
    final min = (d?['eta_minutes'] as num?)?.toInt();
    final eta = (d?['eta'] as String?) ?? '';
    final big = !riding
        ? '탑승 전'
        : min != null
            ? '약 $min분'
            : eta.isNotEmpty
                ? '${formatHm(eta)} 예정'
                : '이동 중';
    final car = (d?['vehicle'] as String?) ?? '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      decoration: BoxDecoration(color: AppColors.navy, borderRadius: BorderRadius.circular(24)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(back ? '집 도착까지' : '병원 도착까지',
                    style: const TextStyle(fontSize: 14, color: AppColors.paleBlue)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(big,
                      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: AppColors.yellow)),
                ),
              ],
            ),
          ),
          if (riding && car.isNotEmpty)
            Text('${vehicleLabel(car)}\n${back ? '귀가 중' : '병원 가는 중'}',
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
        ],
      ),
    );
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
              AppTopBar(title: '${widget.relation.isEmpty ? '${widget.elderName} 님' : widget.relation} 셔틀 위치'),
              if (_repo.isServer)
                Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 12), child: _summary()),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: AppColors.line, width: 2),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ColoredBox(color: Colors.white, child: buildMapView(_url)),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _repo.isServer
                                ? (msg ?? '위치는 차에 타고 계실 때만 보여요')
                                : '체험 모드예요. 실제 위치가 아니에요.',
                            style: const TextStyle(fontSize: 13, color: AppColors.sub),
                          ),
                        ),
                        TextButton(
                          onPressed: _openBig,
                          child: const Text('카카오맵으로 크게 보기',
                              style: TextStyle(
                                  fontSize: 13, color: AppColors.navy, decoration: TextDecoration.underline)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    PillButton(
                      label: '기사님께 전화',
                      icon: Icons.call,
                      iconColor: AppColors.yellow,
                      background: AppColors.night,
                      foreground: Colors.white,
                      onPressed: _call,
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
