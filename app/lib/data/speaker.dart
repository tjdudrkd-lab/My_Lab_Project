import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';

import '../models/reservation.dart';
import '../models/trip.dart';
import '../utils/format.dart';

/// 소리로 읽어 주기 (휴대폰·브라우저에 들어 있는 한국어 목소리, 서버·인터넷 필요 없음)
/// 같은 버튼을 다시 누르면 멈춤.
class Speaker {
  Speaker._();

  static final FlutterTts _tts = FlutterTts();
  static bool _ready = false;
  static bool speaking = false;

  static Future<void> _init() async {
    if (_ready) return;
    await _tts.setLanguage('ko-KR');
    // 어르신이 알아듣기 쉽게 조금 천천히 (웹과 휴대폰은 속도 기준이 달라요)
    await _tts.setSpeechRate(kIsWeb ? 0.85 : 0.42);
    await _tts.setPitch(1.0);
    _tts.setCompletionHandler(() => speaking = false);
    _tts.setCancelHandler(() => speaking = false);
    _tts.setErrorHandler((_) => speaking = false);
    _ready = true;
  }

  /// 읽기 시작 / 읽는 중이면 멈춤. 읽어 줄 수 없는 기기면 false
  static Future<bool> toggle(String text) async {
    try {
      await _init();
      if (speaking) {
        await stop();
        return true;
      }
      speaking = true;
      await _tts.speak(text);
      return true;
    } catch (_) {
      speaking = false;
      return false;
    }
  }

  static Future<void> stop() async {
    speaking = false;
    try {
      await _tts.stop();
    } catch (_) {}
  }

  // ── 읽어 줄 문장 만들기 ──────────────────────────────

  /// "14:30" → "오후 2시 30분" (숫자 "2:30"을 그대로 읽으면 어색해서)
  static String spokenTime(String hm) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(hm.trim());
    if (m == null) return hm;
    final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
    final ampm = h < 12 ? '오전' : '오후';
    final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
    return min == 0 ? '$ampm $h12시' : '$ampm $h12시 $min분';
  }

  static String _prep(Reservation r) => [
        if (r.prep.isNotEmpty) '준비할 것. ${r.prep.join('. ')}.',
        if (r.needCompanion) '보호자와 함께 오세요.',
      ].join(' ');

  /// 판독 결과 화면 ("이렇게 읽었어요")
  static String forReading(Reservation r) => [
        '${r.hospital.isEmpty ? '병원' : r.hospital}, '
            '${r.date.isEmpty ? '' : formatDate(r.date)} '
            '${r.time.isEmpty ? '' : spokenTime(r.time)} 예약을 읽었어요.',
        _prep(r),
        if (r.needsCheck) '확인할 점이 있어서 직원이 한 번 더 확인해요.',
        '맞으면 네, 맞아요를 눌러 주세요.',
      ].where((s) => s.trim().isNotEmpty).join(' ');

  /// 어르신 첫 화면·탑승권: 오늘 할 일과 일정
  static String forTrip(Trip t) {
    final r = t.reservation;
    final lines = <String>[];
    if (!t.hasPickup) {
      lines.add('${formatDate(r.date)} ${spokenTime(r.time)} ${r.hospital} 예약이 있어요. '
          '차 타는 시간은 곧 알려 드려요.');
    } else {
      lines.add('${t.dayWord} 병원 가는 날이에요.');
      final car = t.vehicleId.isEmpty ? '셔틀' : vehicleLabel(t.vehicleId);
      lines.add('${spokenTime(t.pickupTime)}에 ${t.pickupPoint}에서 '
          '$car${josa(car, '을', '를')} 타세요.');
      if (t.pickupHint.isNotEmpty) lines.add('${t.pickupHint}.');
      lines.add('${spokenTime(r.time)}에 ${r.hospital}에서 진료를 받아요.');
      if (t.hasReturn) {
        lines.add('${spokenTime(t.returnTime)}에 ${t.returnPoint}에서 돌아오는 차를 타요.');
        if (t.homeTime.isNotEmpty) lines.add('집에는 ${spokenTime(t.homeTime)}에 도착할 예정이에요.');
      } else {
        lines.add('돌아오는 차 시간은 진료가 끝나면 알려 드려요.');
      }
    }
    final prep = _prep(r);
    if (prep.isNotEmpty) lines.add(prep);
    return lines.join(' ');
  }

  static const noTrip = '다가오는 병원 예약이 없어요. 아래 서류 찍기를 눌러 예약 문자나 안내지를 넣어 주세요.';
}
