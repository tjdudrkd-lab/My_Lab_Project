import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import '../data/stops.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/map_view/map_view.dart';

/// 운행 하나의 길안내 지도: 정류장 순서대로 번호 + 지나갈 길을 점선으로.
/// 지도 그림은 서버 페이지(GET /route-map, 카카오 지도, C guardian_map.py)가 그림.
/// 길은 B 가 받아 둔 실제 도로 좌표(route_paths.json), 없는 구간은 곧은 점선.
/// 주소에는 정류장 id·시각만 넣어서 개인정보 없음 (로그인 없이도 열림)
class RouteMapScreen extends StatelessWidget {
  final Leg leg;

  const RouteMapScreen({super.key, required this.leg});

  /// 지나가는 순서: 가는 편 = 정류장들 → 병원 / 귀가 편 = 병원 → 정류장들
  String get _url {
    final seq = <String>[];
    final times = <String>[];
    if (!leg.isOutbound) {
      seq.add(hospital.id);
      times.add(formatHm(leg.departTime));
    }
    for (final s in leg.stops) {
      seq.add(s.stopId);
      times.add(formatHm(s.time));
    }
    if (leg.isOutbound) {
      seq.add(hospital.id);
      times.add(formatHm(leg.arriveTime));
    }
    final title = '${vehicleLabel(leg.vehicle)} ${leg.isOutbound ? '가는 편' : '귀가 편'}';
    return '${Api.baseUrl}/route-map#seq=${seq.join(',')}'
        '&times=${times.join(',')}'
        '&title=${Uri.encodeComponent(title)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: PhoneFrame(
          child: Column(
            children: [
              AppTopBar(
                title: '${vehicleLabel(leg.vehicle)} ${leg.isOutbound ? '가는 편' : '귀가 편'} 길안내',
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: ColoredBox(color: Colors.white, child: buildMapView(_url)),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 16),
                child: Text(
                  '번호 순서대로 들러요. 점선은 지나갈 길이에요.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: AppColors.sub),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
