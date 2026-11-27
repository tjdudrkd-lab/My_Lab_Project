import 'dart:typed_data';
import '../models/app_notification.dart';
import '../models/plan.dart';
import '../models/receipt_result.dart';
import '../models/reservation.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import 'api.dart';
import 'fake_data.dart';
import 'session.dart';
import 'trip_builder.dart';

/// 화면에 그대로 보여줄 안내 (서버 주소가 아직 없을 때 등)
class UserMessage implements Exception {
  final String message;
  const UserMessage(this.message);

  @override
  String toString() => message;
}

/// 화면은 데이터를 항상 여기서만 받아감.
/// 로그인했으면 D 백엔드(api.dart)로, 안 했으면 체험용 가짜 데이터로 동작.
class ReservationRepository {
  /// 로그인한 상태면 서버 데이터를 씀
  bool get isServer => Session.loggedIn;

  // 판독할 때마다 가짜 예약을 하나씩 돌려가며 보여줌 (여러 경우 확인용)
  static int _next = 0;

  Reservation _nextFake() {
    final json = fakeReservationJson[_next % fakeReservationJson.length];
    _next++;
    return Reservation.fromJson(json);
  }

  // ── 서버 공통 ───────────────────────────────────────

  /// 예약 목록 (서버 GET /reservations). 날짜·상태로 거르기
  Future<List<Reservation>> _serverReservations({String? date, String? status}) async {
    final list =
        await Api.get('/reservations', query: {'date': date, 'status': status}) as List;
    return list
        .map((e) => Reservation.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// 그날 운행 계획 원본 (서버 GET /plans/{date}). 아직 없으면 null
  Future<Map<String, dynamic>?> _serverPlanJson(String date) async {
    try {
      return Map<String, dynamic>.from(await Api.get('/plans/$date') as Map);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// 다가오는 예약 중 가장 가까운 것. 없으면 가장 최근 예약
  Reservation? _pickUpcoming(List<Reservation> list) {
    final active = list.where((r) => !r.isCancelled && r.date.isNotEmpty).toList()
      ..sort((a, b) => '${a.date} ${a.time}'.compareTo('${b.date} ${b.time}'));
    if (active.isEmpty) return null;
    final today = ymd(DateTime.now());
    for (final r in active) {
      if (r.date.compareTo(today) >= 0) return r;
    }
    return active.last;
  }

  /// 한 어르신의 다가오는 일정 (예약 + 운행 계획)
  Future<Trip?> _serverTripOf(String userId, String name, {String relation = ''}) async {
    final mine = (await _serverReservations()).where((r) => r.userId == userId).toList();
    final r = _pickUpcoming(mine);
    if (r == null) return null;
    final plan = await _serverPlanJson(r.date);
    return tripFromPlan(reservation: r, plan: plan, name: name, relation: relation);
  }

  // ── 어르신 ─────────────────────────────────────────

  /// 다가오는 병원 일정. 서버: 내 예약 + 그날 운행 계획
  Future<Trip?> getElderToday() async {
    if (!isServer) return Trip.fromJson(fakeTripJson.first);
    final uid = Session.uid;
    if (uid == null) return null;
    return _serverTripOf(uid, Session.name);
  }

  /// 글자 입력 → 판독 결과. 서버: A read_text() 판독 후 reservations에 저장까지 됨
  Future<Reservation> readText(String text) async {
    if (!isServer) {
      await Future.delayed(const Duration(seconds: 1));
      return _nextFake();
    }
    final res = await Api.post('/reservations/text', {
      'text': text,
      'user_id': Session.uid,
      'pickup_stop': Session.pickupStop ?? 'S1',
    });
    return Reservation.fromJson(Map<String, dynamic>.from(res as Map));
  }

  /// 서류 사진 → 판독 결과. 서버에 사진 판독(A read_document)이 아직 없음
  Future<Reservation> readDocument(Uint8List imageBytes) async {
    if (isServer) {
      throw const UserMessage('사진 판독은 아직 준비 중이에요. "글자로 입력"을 써 주세요.');
    }
    await Future.delayed(const Duration(seconds: 1));
    return _nextFake();
  }

  /// 판독 결과 "네, 맞아요". 서버는 판독할 때 이미 저장했으니 할 일 없음
  Future<void> confirmReading(Reservation reservation) async {
    if (!isServer) await Future.delayed(const Duration(milliseconds: 400));
  }

  /// 판독 결과 "아니에요, 다시 찍을게요". 서버에 저장된 예약을 취소로 바꿈
  Future<void> cancelReading(Reservation reservation) async {
    if (!isServer || reservation.id.isEmpty) return;
    await Api.post('/reservations/${reservation.id}/status',
        {'status': '취소', 'operator_id': Session.uid ?? 'elder'});
  }

  /// 확정한 예약의 탑승권. 서버: 운행 계획에 아직 없으면 null
  Future<Trip?> getTicketFor(Reservation reservation) async {
    if (!isServer) {
      return Trip.fromJson(fakeTripJson.first).withReservation(reservation);
    }
    final plan = await _serverPlanJson(reservation.date);
    if (plan == null) return null;
    final trip = tripFromPlan(reservation: reservation, plan: plan, name: Session.name);
    return trip.hasPickup ? trip : null;
  }

  /// "진료 끝났어요": 영수증 글자 → 진료 확인 → 귀가 차 확정 → 다음 예약 자동 등록 (A after_visit)
  Future<ReceiptResult> sendReceipt(String text, {Reservation? reservation}) async {
    if (!isServer) {
      await Future.delayed(const Duration(seconds: 1));
      return const ReceiptResult(
        ok: true,
        returnDepart: '13:30',
        returnStatus: '확정',
        nextDate: '2026-12-03',
        nextTime: '10:30',
      );
    }
    final res = await Api.post('/receipts/text', {
      'text': text,
      'user_id': Session.uid,
      if (reservation != null && reservation.id.isNotEmpty) 'reservation_id': reservation.id,
    });
    return ReceiptResult.fromServer(Map<String, dynamic>.from(res as Map));
  }

  // ── 보호자 ─────────────────────────────────────────

  /// 가족별 가장 가까운 일정. 나중에: Firestore에서 내 가족의 reservations + plans
  Future<List<Trip>> getFamilyTrips() async {
    return fakeTripJson.map(Trip.fromJson).toList();
  }

  /// 알림 목록 (최신순). 나중에: Firestore notifications 컬렉션
  Future<List<AppNotification>> getNotifications() async {
    final list = fakeNotificationJson.map(AppNotification.fromJson).toList();
    list.sort((a, b) => b.time.compareTo(a.time));
    return list;
  }

  // ── 기사·운영자 ──────────────────────────────────────

  /// 예약 목록. 나중에: Firestore reservations 컬렉션 읽기
  Future<List<Reservation>> getReservations() async {
    return fakeReservationJson.map(Reservation.fromJson).toList();
  }

  /// 날짜별 운행 계획. 나중에: Firestore plans 컬렉션에서 해당 날짜 문서 읽기
  Future<Plan> getPlan(String date) async {
    return Plan.fromJson(fakePlanJson);
  }

  /// 신뢰도가 낮아 "확인 필요"인 예약들
  /// 나중에: Firestore reservations에서 status == "확인 필요"인 것만 읽기
  Future<List<Reservation>> getCheckReservations() async {
    final all = await getReservations();
    return all.where((r) => r.needsCheck).toList();
  }

  /// 운행 계획 승인. 나중에: plans 문서의 status를 approved로 바꾸고 알림 발송
  Future<void> approvePlan(String date) async {
    await Future.delayed(const Duration(milliseconds: 600));
  }

  /// 사람이 고친 예약 저장. 나중에: D 백엔드로 고친 내용 보내기 (reservations 문서 갱신)
  Future<void> updateReservation(Reservation reservation) async {
    await Future.delayed(const Duration(milliseconds: 400));
  }

  /// 확인 필요 예약을 확정. 나중에: reservations 문서 status 변경
  Future<void> confirmReservation(Reservation reservation) async {
    await Future.delayed(const Duration(milliseconds: 400));
  }
}
