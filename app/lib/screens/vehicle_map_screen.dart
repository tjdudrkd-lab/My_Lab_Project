import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/map_view/map_view.dart';

/// 운영자: 기사님 차 한 대의 실시간 위치 (보호자 셔틀 지도와 같은 서버 페이지 /map, #vehicle=V1).
/// 서버: GET /locations/vehicles/{차량}/map (C guardian_map.py). 기사님이 [운행 시작]을 누른 동안만 보임.
/// 체험 모드는 문막 → 병원으로 움직이는 가짜 차
class VehicleMapScreen extends StatelessWidget {
  final String vehicle; // "V1"

  const VehicleMapScreen({super.key, required this.vehicle});

  @override
  Widget build(BuildContext context) {
    final url = ReservationRepository().isServer
        ? '${Api.baseUrl}/map#token=${Uri.encodeComponent(Api.token ?? '')}'
            '&vehicle=${Uri.encodeComponent(vehicle)}'
        : '${Api.baseUrl}/map?demo=1';
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: PhoneFrame(
          child: Column(
            children: [
              AppTopBar(title: '${vehicleLabel(vehicle)} 실시간 위치'),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(color: AppColors.line, width: 2),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: ColoredBox(color: Colors.white, child: buildMapView(url)),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 16),
                child: Text(
                  '기사님이 [운행 시작]을 누른 동안만 위치가 보여요',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.sub),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
