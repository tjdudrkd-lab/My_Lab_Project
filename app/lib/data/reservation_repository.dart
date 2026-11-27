import 'dart:typed_data';
import '../models/app_notification.dart';
import '../models/plan.dart';
import '../models/reservation.dart';
import '../models/trip.dart';
import 'fake_data.dart';
import 'session.dart';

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

  // ── 어르신 ─────────────────────────────────────────

  /// 오늘 다녀올 일정. 나중에: 로그인한 어르신의 오늘 reservations + plans
  Future<Trip?> getElderToday() async {
    return Trip.fromJson(fakeTripJson.first);
  }

  /// 글자 입력 → 판독 결과. 나중에: D 백엔드로 보내서 A의 read_text() 결과 받기
  Future<Reservation> readText(String text) async {
    await Future.delayed(const Duration(seconds: 1));
    return _nextFake();
  }

  /// 서류 사진 → 판독 결과. 나중에: D 백엔드로 사진 업로드
  Future<Reservation> readDocument(Uint8List imageBytes) async {
    await Future.delayed(const Duration(seconds: 1));
    return _nextFake();
  }

  /// 판독 결과 "네, 맞아요". 나중에: D 백엔드로 예약 확정 보내기
  Future<void> confirmReading(Reservation reservation) async {
    await Future.delayed(const Duration(milliseconds: 400));
  }

  /// 확정한 예약의 탑승권. 나중에: plans에서 배정된 차량·승차 시각 읽기
  Future<Trip> getTicketFor(Reservation reservation) async {
    return Trip.fromJson(fakeTripJson.first).withReservation(reservation);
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
