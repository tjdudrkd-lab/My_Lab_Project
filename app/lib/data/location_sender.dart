import 'dart:async';

import 'package:geolocator/geolocator.dart';

import 'api.dart';
import 'reservation_repository.dart';

/// 기사 "운행 시작" ~ "운행 끝" 동안 정해진 간격으로 차 위치를 서버에 보냄.
/// 서버: POST /vehicles/{차량}/location  {lat, lng, time, trip_id}  (backend/location.py, C 작성)
/// 운행 끝: POST /vehicles/{차량}/location/end → 서버가 저장된 위치를 지움 (보호자 지도에서 사라짐)
/// 서버 코드: backend/location.py (C 작성)
class LocationSender {
  final String vehicleId;
  final Duration every;
  final bool sendToServer; // 체험(가짜 데이터) 모드면 위치만 잡고 보내지 않음
  final String Function() currentTripId; // 지금 하고 있는 운행 id (없으면 '')
  final void Function(String status) onStatus; // 화면에 보여줄 한 줄

  Timer? _timer;
  bool get running => _timer != null;

  LocationSender({
    required this.vehicleId,
    required this.currentTripId,
    required this.onStatus,
    this.sendToServer = true,
    this.every = const Duration(minutes: 1),
  });

  /// 위치 권한 확인 → 바로 한 번 보내고 → 정해진 간격마다 보냄
  Future<void> start() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const UserMessage('휴대폰 위치(GPS)가 꺼져 있어요. 켜고 다시 눌러 주세요.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw const UserMessage('위치 권한이 필요해요. 설정에서 한걸음 앱의 위치를 허용해 주세요.');
    }
    await _sendOnce();
    _timer = Timer.periodic(every, (_) => _sendOnce());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// 운행 끝: 보내기를 멈추고 서버에 남은 위치도 지움
  Future<void> end() async {
    stop();
    if (!sendToServer) return;
    try {
      await Api.post('/vehicles/${Uri.encodeComponent(vehicleId)}/location/end');
    } catch (_) {
      // 못 지워도 10분 지나면 서버가 오래된 위치로 보고 보호자에게 안 보여 줌
    }
  }

  Future<void> _sendOnce() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      final now = DateTime.now();
      final hm =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      if (!sendToServer) {
        onStatus('$hm 위치 확인 (체험 모드라 서버로 보내지 않아요)');
        return;
      }
      await Api.post('/vehicles/${Uri.encodeComponent(vehicleId)}/location', {
        'lat': p.latitude,
        'lng': p.longitude,
        'time': now.toIso8601String(),
        'trip_id': currentTripId(),
      });
      onStatus('$hm 위치 보냄');
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 405) {
        onStatus('서버에 위치 주소가 없어요. 서버를 최신 코드로 다시 켜 주세요.');
      } else {
        onStatus('위치를 보내지 못했어요: ${e.message}');
      }
    } catch (e) {
      onStatus('위치를 잡지 못했어요. 잠시 후 다시 시도해요.');
    }
  }
}
