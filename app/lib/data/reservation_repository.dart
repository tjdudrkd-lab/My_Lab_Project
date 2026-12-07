import 'dart:typed_data';
import '../models/app_notification.dart';
import '../models/guide.dart';
import '../models/plan.dart';
import '../models/receipt_result.dart';
import '../models/reservation.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import 'api.dart';
import 'auth_repository.dart';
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

  /// 다가오는 예약(오늘 포함) 중 가장 가까운 것.
  /// 없으면 null → 화면에 "예약을 넣어 주세요" (지난 예약을 탑승권처럼 보여 주지 않음).
  /// allowPast=true (기사·운영자 첫 날짜 고르기)일 때만 가장 최근 예약
  Reservation? _pickUpcoming(List<Reservation> list, {bool allowPast = false}) {
    final active = list.where((r) => !r.isCancelled && r.date.isNotEmpty).toList()
      ..sort((a, b) => '${a.date} ${a.time}'.compareTo('${b.date} ${b.time}'));
    if (active.isEmpty) return null;
    final today = ymd(DateTime.now());
    for (final r in active) {
      if (r.date.compareTo(today) >= 0) return r;
    }
    return allowPast ? active.last : null;
  }

  /// 한 어르신의 다가오는 일정 (예약 + 운행 계획)
  /// drivers: 차량별 기사 연락처 (GET /drivers). 보호자 화면 "기사님께 전화"용
  Future<Trip?> _serverTripOf(String userId, String name,
      {String relation = '', Map<String, dynamic> drivers = const {}}) async {
    final mine = (await _serverReservations()).where((r) => r.userId == userId).toList();
    final r = _pickUpcoming(mine);
    if (r == null) return null;
    return _tripFor(r, name, relation: relation, drivers: drivers);
  }

  /// 예약 하나 → 탑승권(Trip). 차 시간은 '운영자 승인 + 첫 안내문을 보낸 뒤'에만 보여 줌 (그 전엔 확정 전)
  Future<Trip> _tripFor(Reservation r, String name,
      {String relation = '', Map<String, dynamic> drivers = const {}}) async {
    final plan = await _serverPlanJson(r.date);
    final released = await _approvedFor(r.date, plan, r.id) && await _guideSent(r.id);
    return tripFromPlan(
        reservation: r, plan: plan, name: name, relation: relation, drivers: drivers, approved: released);
  }

  /// 이 예약 안내문이 가족에게 간 적 있는지 (보낸 전날안내, 또는 바로 보이는 변경안내).
  /// 보낸 뒤부터 어르신·보호자 화면에 차 시간이 보임
  Future<bool> _guideSent(String reservationId) async {
    if (reservationId.isEmpty) return false;
    try {
      final list = await Api.get('/notifications', query: {'reservation_id': reservationId}) as List;
      return list.any((e) {
        final n = Map<String, dynamic>.from(e as Map);
        return n['type'] != '탑승알림' && shownToFamily(n);
      });
    } catch (_) {
      return false;
    }
  }

  /// 운영자가 승인했는지: 계획 전체 '승인됨' 또는 내 가는편 운행만 따로 승인됨
  Future<bool> _approvedFor(String date, Map<String, dynamic>? plan, String reservationId) async {
    if (plan == null) return false;
    if (plan['status'] == '승인됨') return true;
    String? tripId;
    for (final t in (plan['trips'] as List? ?? const [])) {
      final trip = Map<String, dynamic>.from(t as Map);
      if (trip['direction'] != '가는편') continue;
      for (final s in (trip['stops'] as List? ?? const [])) {
        final riders = (s as Map)['riders'] as List? ?? const [];
        if (riders.any((rd) => rd is Map && rd['reservation_id'] == reservationId)) {
          tripId = trip['trip_id'] as String?;
        }
      }
    }
    if (tripId == null) return false;
    return (await _approvedTrips(date)).contains(tripId);
  }

  /// 같은 어르신의 다가오는 탑승권 전부 (탑승권 화면에서 옆으로 넘기기). 가까운 날 먼저.
  /// 체험 모드·못 받으면 지금 탑승권 하나만
  Future<List<Trip>> getUpcomingTripsLike(Trip trip) async {
    final userId = trip.reservation.userId;
    if (!isServer || userId.isEmpty) return [trip];
    final today = ymd(DateTime.now());
    final mine = (await _serverReservations())
        .where((r) => r.userId == userId && !r.isCancelled && r.date.compareTo(today) >= 0)
        .toList()
      ..sort((a, b) => '${a.date} ${a.time}'.compareTo('${b.date} ${b.time}'));
    if (mine.length <= 1) return [trip];
    final drivers = await _driverContacts();
    return [
      for (final r in mine) await _tripFor(r, trip.elderName, relation: trip.relation, drivers: drivers),
    ];
  }

  /// 차량별 기사 연락처 {V1: {name, phone}}. 못 받아도 일정은 보여줌
  Future<Map<String, dynamic>> _driverContacts() async {
    try {
      return Map<String, dynamic>.from(await Api.get('/drivers') as Map);
    } catch (_) {
      return const {};
    }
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

  /// 서류 사진 → 판독 결과. 서버: 사진 → 글자(A ocr) → read_text → 저장 (POST /reservations/photo)
  /// 서버에 AI 키가 없으면 422 + "글자로 입력을 써 주세요" 문구가 옴 → 화면에 그대로 보여 줌
  Future<Reservation> readDocument(Uint8List imageBytes) async {
    if (!isServer) {
      await Future.delayed(const Duration(seconds: 1));
      return _nextFake();
    }
    final res = await Api.upload('/reservations/photo', bytes: imageBytes, fields: {
      'user_id': Session.uid,
      'pickup_stop': Session.pickupStop ?? 'S1',
    });
    return Reservation.fromJson(Map<String, dynamic>.from(res as Map));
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
    final trip = await _tripFor(reservation, Session.name);
    return trip.hasPickup ? trip : null;
  }

  /// "진료 끝났어요" 누른 시각 "14:05" (영수증에서 수납 시각을 못 읽을 때 서버가 씀)
  String _nowHm() {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }

  /// "진료 끝났어요": 영수증 사진 → 글자(A ocr) → 진료 확인 → 귀가 차 확정 → 다음 예약 (POST /receipts/photo)
  Future<ReceiptResult> sendReceiptPhoto(Uint8List imageBytes,
      {Reservation? reservation}) async {
    if (!isServer) return sendReceipt('', reservation: reservation);
    final res = await Api.upload('/receipts/photo', bytes: imageBytes, fields: {
      'user_id': Session.uid,
      'reservation_id':
          reservation != null && reservation.id.isNotEmpty ? reservation.id : null,
      'done_time': _nowHm(),
    });
    return ReceiptResult.fromServer(Map<String, dynamic>.from(res as Map));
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
    // 영수증에서 수납 시각을 못 읽으면 서버가 이 시각(= "진료 끝났어요" 누른 때)을 씀
    final now = DateTime.now();
    final res = await Api.post('/receipts/text', {
      'text': text,
      'user_id': Session.uid,
      'done_time':
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}',
      if (reservation != null && reservation.id.isNotEmpty) 'reservation_id': reservation.id,
    });
    return ReceiptResult.fromServer(Map<String, dynamic>.from(res as Map));
  }

  // ── 병원 예약 기록 (어르신·보호자) ─────────────────────

  /// 어르신별 예약 기록: 다가오는 것 + 지난 것 + 취소 (정렬은 화면에서).
  /// forGuardian=false → 내 것 1묶음 / true → 연결된 어르신마다 1묶음 (보호자 화면 탭)
  Future<List<({String name, List<Reservation> items})>> getReservationHistory(
      {required bool forGuardian}) async {
    if (!isServer) {
      final all = fakeReservationJson.map(Reservation.fromJson).toList();
      final names = forGuardian ? {for (final r in all) r.patientName}.toList() : ['김순자'];
      return [for (final n in names) (name: n, items: all.where((r) => r.patientName == n).toList())];
    }
    final all = (await _serverReservations()).where((r) => r.date.isNotEmpty).toList();
    if (!forGuardian) {
      final uid = Session.uid;
      return [(name: Session.name, items: all.where((r) => r.userId == uid).toList())];
    }
    final links = await Api.get('/auth/links') as Map;
    final elders = [
      for (final e in (links['elders'] as List? ?? const []))
        Map<String, dynamic>.from(e as Map),
    ];
    if (elders.isEmpty) {
      throw const UserMessage('연결된 어르신이 없어요.\n"어르신 연결하기"에서 어르신 번호 6자리를 넣어 주세요.');
    }
    return [
      for (final e in elders)
        (
          name: e['elder_name'] as String? ?? '',
          items: all.where((r) => r.userId == (e['elder_id'] as String? ?? '')).toList(),
        ),
    ];
  }

  // ── 보호자 ─────────────────────────────────────────

  /// 연결된 가족별 다가오는 일정. 서버: /auth/links 의 어르신 → 예약 + 운행 계획
  Future<List<Trip>> getFamilyTrips() async {
    if (!isServer) return fakeTripJson.map(Trip.fromJson).toList();
    final links = await Api.get('/auth/links') as Map;
    final elders = [
      for (final e in (links['elders'] as List? ?? const []))
        Map<String, dynamic>.from(e as Map),
    ];
    if (elders.isEmpty) {
      throw const UserMessage('연결된 어르신이 없어요.\n"어르신 연결하기"에서 어르신 번호 6자리를 넣어 주세요.');
    }
    final drivers = await _driverContacts();
    final trips = <Trip>[];
    for (final e in elders) {
      final name = e['elder_name'] as String? ?? '';
      final trip = await _serverTripOf(e['elder_id'] as String? ?? '', name,
          relation: '$name 님', drivers: drivers);
      if (trip != null) trips.add(trip);
    }
    return trips;
  }

  /// 보호자: 연결된 어르신이 탄 셔틀의 지금 위치 (서버 GET /locations/my-elder/map, C guardian_map.py)
  /// 차에 '승차'한 동안만 riding=true 와 lat/lng 가 옴. 체험 모드는 null
  Future<Map<String, dynamic>?> getElderLocation(String elderName) async {
    if (!isServer) return null;
    final res = await Api.get('/locations/my-elder/map') as Map;
    final list = [
      for (final e in (res['elders'] as List? ?? const [])) Map<String, dynamic>.from(e as Map),
    ];
    if (list.isEmpty) return null;
    return list.firstWhere((e) => e['elder_name'] == elderName,
        orElse: () => list.firstWhere((e) => e['riding'] == true, orElse: () => list.first));
  }

  /// 보호자 알림 (최신순). 서버: 가족 예약마다 보호자용 안내문 (notifications, target=guardian)
  Future<List<AppNotification>> getNotifications() async {
    if (!isServer) {
      final list = fakeNotificationJson.map(AppNotification.fromJson).toList();
      list.sort((a, b) => b.time.compareTo(a.time));
      return list;
    }
    // 연결된 어르신 전체 안내 (지난 일정 것도 남김). 예약 → 어르신 이름
    final links = await Api.get('/auth/links') as Map;
    final elderName = <String, String>{
      for (final e in (links['elders'] as List? ?? const []))
        (e as Map)['elder_id'] as String? ?? '': e['elder_name'] as String? ?? '',
    };
    if (elderName.isEmpty) {
      throw const UserMessage('연결된 어르신이 없어요.\n"어르신 연결하기"에서 어르신 번호 6자리를 넣어 주세요.');
    }
    final owner = {for (final r in await _serverReservations()) r.id: r.userId};
    final notes = await Api.get('/notifications', query: {'target': 'guardian'}) as List;
    final list = <AppNotification>[];
    for (final e in notes) {
      final n = Map<String, dynamic>.from(e as Map);
      if (!shownToFamily(n)) continue;
      final name = elderName[owner[n['reservation_id']] ?? ''] ?? '';
      final who = name.isEmpty ? '어르신' : '$name 님';
      final changed = n['type'] == '변경안내';
      final boarding = n['type'] == '탑승알림'; // 기사가 탑승 확인을 누르면 서버가 만듦
      final day = formatShortDate(n['date'] as String? ?? '');
      list.add(AppNotification(
        type: boarding ? 'boarding' : (changed ? 'return' : 'schedule'),
        title: boarding
            ? '$who 차를 타셨어요'
            : (changed ? '$who $day 일정이 바뀌었어요' : '$who $day 병원 일정 안내'),
        body: n['message'] as String? ?? '',
        time: _noteTime(n),
        read: false,
      ));
    }
    list.sort((a, b) => b.time.compareTo(a.time));
    return list.take(keepNotifications).toList();
  }

  /// 알림함에 남겨 두는 개수 (어르신·보호자: 지난 일정 알림도 최근 이만큼 보관)
  static const keepNotifications = 50;

  /// 어르신·보호자·기사 알림함에 보이는 안내문인지.
  /// 전날안내는 운영자가 [보내기]를 눌러야 보임 (send_status "보냄", C operator_tools.py).
  /// 변경안내·탑승알림은 바로 보임. AI 매니저 안내문(승인 대기·반려·실패)은 보낸 것만.
  static bool shownToFamily(Map<String, dynamic> n) {
    final st = (n['send_status'] as String?) ?? '';
    if (st == '보냄' || n['sent'] == true) return true;
    if (st.isNotEmpty) return false;
    return (n['type'] ?? '전날안내') != '전날안내';
  }

  /// 알림 시각: 보낸 시각, 없으면 만든 시각
  String _noteTime(Map<String, dynamic> n) =>
      _localTime((n['sent_at'] as String?) ?? (n['created_at'] as String? ?? ''));

  /// 어르신 알림함: 나에게 온 안내문 (보낸 전날안내 + 변경안내)
  Future<List<AppNotification>> getElderInbox() async {
    if (!isServer) {
      return fakeElderNotificationJson.map(AppNotification.fromJson).toList()
        ..sort((a, b) => b.time.compareTo(a.time));
    }
    final notes = await Api.get('/notifications', query: {'target': 'senior'}) as List;
    final list = <AppNotification>[];
    for (final e in notes) {
      final n = Map<String, dynamic>.from(e as Map);
      if (!shownToFamily(n)) continue;
      final changed = n['type'] == '변경안내';
      list.add(AppNotification(
        type: changed ? 'return' : 'schedule',
        title: changed
            ? '${formatShortDate(n['date'] as String? ?? '')} 일정이 바뀌었어요'
            : '${formatShortDate(n['date'] as String? ?? '')} 병원 가는 날 안내',
        body: n['message'] as String? ?? '',
        time: _noteTime(n),
        read: false,
      ));
    }
    list.sort((a, b) => b.time.compareTo(a.time));
    return list.take(keepNotifications).toList();
  }

  /// 기사 알림함: 내 차 승객 안내 (운영자가 보낸 것). 전날안내는 하루치를 한 건으로 묶음
  Future<List<AppNotification>> getDriverInbox() async {
    if (!isServer) {
      return fakeDriverNotificationJson.map(AppNotification.fromJson).toList();
    }
    final date = await pickServiceDate();
    final plan = await getPlan(date);
    if (plan == null) return const [];
    final mine = {
      for (final l in plan.legs.where((l) => l.vehicle == myVehicleId))
        for (final s in l.stops)
          for (final p in s.passengers) p.reservationId,
    };
    final notes = await Api.get('/notifications', query: {'target': 'driver', 'date': date}) as List;
    final first = <Map<String, dynamic>>[];
    final list = <AppNotification>[];
    for (final e in notes) {
      final n = Map<String, dynamic>.from(e as Map);
      if (!mine.contains(n['reservation_id']) || !shownToFamily(n)) continue;
      if (n['type'] == '변경안내') {
        list.add(AppNotification(
          type: 'return',
          title: '운행이 바뀌었어요',
          body: n['message'] as String? ?? '',
          time: _noteTime(n),
          read: false,
        ));
      } else {
        first.add(n);
      }
    }
    if (first.isNotEmpty) {
      final lines = [for (final n in first) n['message'] as String? ?? '']..sort();
      final times = [for (final n in first) _noteTime(n)]..sort();
      list.add(AppNotification(
        type: 'drive',
        title: '${formatShortDate(date)} ${vehicleLabel(myVehicleId)} 승객 ${first.length}명',
        body: lines.join('\n'),
        time: times.last,
        read: false,
      ));
    }
    list.sort((a, b) => b.time.compareTo(a.time));
    return list;
  }

  /// 운영자 알림: 오늘 기사님이 탑승 확인한 승객 ("1호차 · 김영감 어르신 탔어요"). 최근 것부터 30건
  Future<List<AppNotification>> getOperatorBoardings() async {
    if (!isServer) return const [];
    final date = ymd(DateTime.now());
    final logs = await Api.get('/trip-logs', query: {'date': date}) as List;
    if (logs.isEmpty) return const [];
    final plan = await getPlan(date);
    final names = <String, String>{
      if (plan != null)
        for (final l in plan.legs)
          for (final s in l.stops)
            for (final p in s.passengers) p.reservationId: p.name,
    };
    final list = <AppNotification>[];
    for (final e in logs) {
      final n = Map<String, dynamic>.from(e as Map);
      final event = n['event'] as String? ?? '';
      if (event != '승차' && event != '하차') continue;
      final name = names[n['reservation_id']] ?? '';
      final who = name.isEmpty ? '승객' : '$name 어르신';
      list.add(AppNotification(
        type: 'boarding',
        title: '${vehicleLabel(n['vehicle'] as String? ?? '')} · $who ${event == '승차' ? '탔어요' : '내렸어요'}',
        body: [
          n['place'] as String? ?? '',
          n['leg'] == '오는편' ? '귀가 편' : '가는 편',
        ].where((t) => t.isNotEmpty).join(' · '),
        time: _localTime(n['time'] as String? ?? ''),
        read: false,
      ));
    }
    list.sort((a, b) => b.time.compareTo(a.time));
    return list.take(30).toList();
  }

  /// 운영자 할 일: 안 보낸 안내문 · 확인 필요 예약 · 가입 심사 · 이용 제한 검토.
  /// 처리하면 목록에서 사라짐. 하나를 못 불러와도 나머지는 보여 줌
  Future<List<AppNotification>> getOperatorTodos() async {
    final now = _localTime(DateTime.now().toUtc().toIso8601String());
    final list = <AppNotification>[];
    AppNotification todo(String title, String body, String link) =>
        AppNotification(type: 'todo', title: title, body: body, time: now, read: false, link: link);

    try {
      for (final u in await getUnsentGuides()) {
        list.add(todo(
          '안내문을 아직 안 보냈어요',
          '${formatShortDate(u.date)} 승인한 운행 · ${u.people}명 (${u.count}건)\n눌러서 확인하고 [안내문 보내기]를 눌러 주세요.',
          'guides:${u.date}',
        ));
      }
    } catch (_) {}
    try {
      final checks = await getCheckReservations();
      if (checks.isNotEmpty) {
        list.add(todo('확인이 필요한 예약 ${checks.length}건', '판독이 애매한 예약이에요. 확정하거나 고쳐 주세요.', 'checks'));
      }
    } catch (_) {}
    if (isServer) {
      try {
        final fresh = await getNewReservations();
        if (fresh.isNotEmpty) {
          list.add(todo('새로 접수된 예약 ${fresh.length}건', '어르신·보호자가 올린 예약이에요. 사진과 읽은 내용을 확인해 주세요.', 'new'));
        }
      } catch (_) {}
      try {
        final waiting = await AuthRepository().requests();
        if (waiting.isNotEmpty) {
          list.add(todo('가입 신청 ${waiting.length}건', '서류를 확인하고 승인해 주세요.', 'review'));
        }
      } catch (_) {}
      try {
        final flags = await getReceiptFlags();
        if (flags.isNotEmpty) {
          list.add(todo('이용 제한 검토 ${flags.length}명', '영수증이 여러 번 맞지 않았어요. 사정을 확인해 주세요.', 'flags'));
        }
      } catch (_) {}
    }
    return list;
  }

  /// "2026-11-27T12:08:10+00:00" → 내 시간대 "2026-11-27 21:08"
  String _localTime(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return iso;
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return '${ymd(t)} $hm';
  }

  // ── 탑승권 파일 (A: PDF·음성) ───────────────────────────

  /// 탑승권 PDF·음성 파일 만들기 → 열 수 있는 전체 주소. 음성은 서버에 edge-tts가 없으면 null
  Future<({String? ticketUrl, String? voiceUrl})> makeTicketFiles(Trip trip) =>
      ticketFilesFor(trip.reservation.date, trip.reservation.id);

  /// 날짜·예약 번호로 탑승권 파일 만들기 (운영자 안내문 화면에서도 씀)
  Future<({String? ticketUrl, String? voiceUrl})> ticketFilesFor(
      String date, String reservationId) async {
    if (!isServer || reservationId.isEmpty) {
      throw const UserMessage('탑승권 파일은 로그인해서 서버에 연결하면 볼 수 있어요.');
    }
    final res = Map<String, dynamic>.from(
        await Api.post('/plans/$date/tickets/$reservationId') as Map);
    String? full(dynamic path) =>
        path is String && path.isNotEmpty ? '${Api.baseUrl}$path' : null;
    return (ticketUrl: full(res['ticket_url']), voiceUrl: full(res['voice_url']));
  }

  /// 다음 예약 요청 카드 (병원 접수창구에 보여 주는 카드, A card.py)
  /// 서버 POST /reservations/{예약}/next-visit-card → 24시간 열리는 주소 (PDF, 없으면 HTML)
  Future<String> nextVisitCard(Trip trip) async {
    final id = trip.reservation.id;
    if (!isServer || id.isEmpty) {
      throw const UserMessage('다음 예약 카드는 로그인해서 서버에 연결하면 볼 수 있어요.');
    }
    final res = Map<String, dynamic>.from(
        await Api.post('/reservations/${Uri.encodeComponent(id)}/next-visit-card') as Map);
    final path = res['card_url'];
    if (path is! String || path.isEmpty) {
      throw const UserMessage('다음 예약 카드를 만들지 못했어요. 잠시 뒤 다시 눌러 주세요.');
    }
    return '${Api.baseUrl}$path';
  }

  // ── 운영자: 남용 방지 ③ (A abuse.py) ────────────────────

  /// '이용 제한 검토' 표시된 어르신 목록 (서버 GET /receipt-flags)
  /// 영수증의 병원·날짜가 예약과 60일 안에 3번 안 맞으면 표시됨. 앱 이용을 자동으로 막지는 않음
  Future<List<Map<String, dynamic>>> getReceiptFlags() async {
    if (!isServer) return const [];
    final res = await Api.get('/receipt-flags') as List;
    return [for (final r in res) Map<String, dynamic>.from(r as Map)];
  }

  /// 운영자가 사정을 확인하고 표시 풀기 (서버 POST /users/{uid}/receipt-check/clear)
  Future<void> clearReceiptFlag(String userId, String note) async {
    await Api.post('/users/${Uri.encodeComponent(userId)}/receipt-check/clear', {'note': note.trim()});
  }

  // ── 기사·운영자 ──────────────────────────────────────

  /// 화면에 처음 띄울 운행 날짜: 다가오는 예약 날짜 (없으면 가장 최근)
  Future<String> pickServiceDate() async {
    if (!isServer) return fakePlanJson['date'] as String;
    final r = _pickUpcoming(await _serverReservations(), allowPast: true);
    return r?.date ?? ymd(DateTime.now());
  }

  /// 기사 본인 차량 (가입 때 고른 차. 없으면 V1)
  String get myVehicleId =>
      isServer ? (Session.user?['vehicle'] as String? ?? 'V1') : 'V1';

  /// 날짜별 운행 계획. 서버에 아직 없으면 null. 승객 이름은 서버가 riders[].name 으로 넣어 줌
  Future<Plan?> getPlan(String date) async {
    if (!isServer) {
      final plan = Plan.fromJson(fakePlanJson, names: fakeUserNames);
      final done = _fakeApproved[plan.date];
      return done == null ? plan : plan.withApprovedTrips(done);
    }
    final json = await _serverPlanJson(date);
    if (json == null) return null;
    final plan = Plan.fromJson(json);
    return plan.withApprovedTrips(await _approvedTrips(date));
  }

  /// 운행별 승인 현황. 못 받으면(서버가 옛 버전 등) 빈 칸 = 계획 전체 상태만 봄
  Future<Set<String>> _approvedTrips(String date) async {
    try {
      final res = await Api.get('/plans/$date/approvals') as Map;
      return {for (final t in (res['approved_trips'] as List? ?? const [])) t.toString()};
    } catch (_) {
      return {};
    }
  }

  // 체험(가짜 데이터) 모드에서 앱이 켜져 있는 동안만 기억하는 값
  static final Map<String, Set<String>> _fakeApproved = {};
  static final Map<String, String> _fakeGuideEdits = {}; // "날짜|예약|대상" → 고친 글
  static final Map<String, String> _fakeMemos = {}; // "날짜|예약" → 메모
  static final Map<String, Set<String>> _fakeSent = {}; // 날짜 → 안내문 보낸 예약 번호

  /// 운영자: 그날 예약으로 운행 계획 만들기 (B make_plan) → 승인 대기
  Future<Plan> createPlan(String date) async {
    if (!isServer) return Plan.fromJson(fakePlanJson, names: fakeUserNames);
    await Api.post('/plans/$date');
    return (await getPlan(date))!; // 이름이 붙은 화면용 계획으로 다시 받기
  }

  /// 운영자: 진료 지연·추가 검사·결행 → 계획 다시 짜기 (B replan). 바뀐 사람은 변경 안내문이 새로 만들어짐.
  /// event 예) {"type": "진료지연", "minutes": 40, "reservation_ids": [...]}
  ///          {"type": "추가검사", "reservation_id": "r001", "test": "CT"}
  ///          {"type": "결행", "trip_id": "..."}
  /// 돌려주는 값: 화면에 보여줄 한 줄 ("진료 지연 40분 반영 (2명) · 안내문 2건")
  Future<String> applyEvent(String date, Map<String, dynamic> event) async {
    if (!isServer) {
      throw const UserMessage('계획 다시 짜기는 로그인해서 서버에 연결하면 쓸 수 있어요.');
    }
    final res = Map<String, dynamic>.from(
        await Api.post('/plans/$date/events', {'event': event}) as Map);
    final affected = (res['affected'] as List? ?? const []).length;
    return [
      res['message'] as String? ?? '계획을 다시 짰어요',
      if (affected > 0) '바뀐 사람 $affected명에게 변경 안내가 바로 보여요',
    ].join('\n');
  }

  // ── 기사 탑승 확인 (trip_logs) ──────────────────────────

  /// 그날 탑승 확인된 승객 {"운행id|예약번호"}
  Future<Set<String>> getBoarded(String date) async {
    if (!isServer) return {};
    final list = await Api.get('/trip-logs', query: {'date': date}) as List;
    return {
      for (final e in list)
        if ((e as Map)['event'] == '승차' || e['event'] == '하차')
          '${e['trip_id']}|${e['reservation_id']}',
    };
  }

  /// 탑승 확인 / 되돌리기. 서버: 기록 저장 + 보호자에게 "차 타셨어요" 알림
  Future<void> setBoarded(String date, String tripId, String reservationId, bool boarded) async {
    if (!isServer) return;
    await Api.post('/trip-logs', {
      'date': date,
      'trip_id': tripId,
      'reservation_id': reservationId,
      'event': boarded ? '승차' : '취소',
    });
  }

  /// 운영자: AI 운영 매니저에게 한 줄로 부탁 ("내일 운행 계획 만들어줘") → 승인 대기
  /// 돌려주는 값: {date, status, summary, warnings, agent_message ...}
  Future<Map<String, dynamic>> askManager(String request) async {
    if (!isServer) {
      throw const UserMessage('AI 운영 매니저는 로그인해서 서버에 연결하면 쓸 수 있어요.');
    }
    return Map<String, dynamic>.from(
        await Api.post('/manager', {'request': request}) as Map);
  }

  /// 운영자: 승인. AI 매니저 계획은 매니저 승인(안내문 발송까지),
  /// 직접 만든 계획은 승인 후 안내 문구 만들기
  Future<void> approvePlan(Plan plan) async {
    if (!isServer) {
      await approveTrips(plan, [for (final l in plan.legs) l.tripId]);
      return;
    }
    if (plan.byManager) {
      final op = Uri.encodeQueryComponent(Session.uid ?? 'operator');
      await Api.post('/manager/${plan.date}/approve?operator_id=$op');
    } else {
      // 남은 운행 모두 승인 = 계획 승인. 아직 안내문이 없는 탑승자만 안내문을 만듦 (고친 글은 그대로)
      await approveTrips(plan, [for (final l in plan.legs) l.tripId]);
    }
  }

  /// 운영자: 고른 운행만 승인 (서버 POST /plans/{날짜}/approve-trips, C operator_tools.py)
  /// 돌려주는 값: 승인된 운행 id 전체
  Future<Set<String>> approveTrips(Plan plan, List<String> tripIds) async {
    if (!isServer) {
      await Future.delayed(const Duration(milliseconds: 500));
      final done = _fakeApproved.putIfAbsent(plan.date, () => {})..addAll(tripIds);
      return {...done};
    }
    final res = await Api.post('/plans/${plan.date}/approve-trips', {'trip_ids': tripIds}) as Map;
    return {for (final t in (res['approved_trips'] as List? ?? const [])) t.toString()};
  }

  /// 운영자: 예약을 확정·고친 뒤 그 날짜 운행 계획 다시 만들기 (승인이 풀려서 다시 승인해야 함)
  /// 서버 POST /reservations/{id}/replan (C operator_tools.py) → (계획이 있었는지, 승인이 풀렸는지, 변경안내 받은 사람 수)
  Future<({bool replanned, bool reset, int changed})> replanFor(Reservation r) async {
    if (!isServer || r.id.isEmpty) return (replanned: false, reset: false, changed: 0);
    try {
      final res = await Api.post('/reservations/${r.id}/replan') as Map;
      final plans = (res['plans'] as List? ?? const []).map((e) => e as Map).toList();
      return (
        replanned: plans.isNotEmpty,
        reset: res['approval_reset'] == true,
        changed: plans.fold<int>(0, (n, p) => n + ((p['changed'] as List?)?.length ?? 0)),
      );
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 405) return (replanned: false, reset: false, changed: 0);
      rethrow;
    }
  }

  /// 운영자 알림 기록: 접수·수정·취소·탑승 (처리해도 안 사라짐). 서버 GET /operator/feed (C)
  /// 옛 서버면 오늘 탑승 기록만
  Future<List<AppNotification>> getOperatorFeed() async {
    if (!isServer) return const [];
    try {
      final list = await Api.get('/operator/feed') as List;
      const types = {'접수': 'schedule', '수정': 'return', '취소': 'check', '탑승': 'boarding'};
      return [
        for (final e in list)
          () {
            final m = Map<String, dynamic>.from(e as Map);
            return AppNotification(
              type: types[m['kind']] ?? 'schedule',
              title: m['title'] as String? ?? '',
              body: m['body'] as String? ?? '',
              time: _localTime(m['time'] as String? ?? ''),
              read: false,
            );
          }(),
      ];
    } on ApiException catch (e) {
      if (e.statusCode != 404 && e.statusCode != 405) rethrow;
      return getOperatorBoardings();
    }
  }

  /// 운영자: 승인 취소 (안내문 보내기 전 운행만). → (취소된 운행 수, 안내문을 보내서 그대로 둔 운행 수)
  /// 서버 POST /plans/{날짜}/unapprove-trips (C operator_tools.py)
  Future<({int undone, int kept})> unapproveTrips(Plan plan) async {
    if (!isServer) {
      await Future.delayed(const Duration(milliseconds: 400));
      final n = _fakeApproved.remove(plan.date)?.length ?? 0;
      return (undone: n, kept: 0);
    }
    final res = await Api.post('/plans/${plan.date}/unapprove-trips', {'trip_ids': <String>[]}) as Map;
    return (
      undone: (res['unapproved'] as List? ?? const []).length,
      kept: (res['kept'] as List? ?? const []).length,
    );
  }

  /// 예약 취소 (어르신·보호자·운영자). 배차된 예약이면 서버가 그 사람만 빼고 다시 배차 (다른 분 시각 그대로)
  /// 서버 POST /reservations/{id}/cancel (C operator_tools.py). 옛 서버면 상태만 '취소'
  Future<void> cancelReservationAny(Reservation r) async {
    if (!isServer || r.id.isEmpty) {
      await Future.delayed(const Duration(milliseconds: 300));
      return;
    }
    try {
      await Api.post('/reservations/${r.id}/cancel');
    } on ApiException catch (e) {
      if (e.statusCode != 404 && e.statusCode != 405) rethrow;
      await Api.post('/reservations/${r.id}/status', {'status': '취소', 'operator_id': Session.uid ?? 'elder'});
    }
  }

  /// 어르신·보호자: 예약 날짜·시간 고치기 → '확인 필요' (운영자가 서류와 비교해 확정)
  /// 서버 POST /reservations/{id}/change (C operator_tools.py)
  Future<void> changeReservation(Reservation r, {String? date, String? time}) async {
    if (!isServer || r.id.isEmpty) {
      await Future.delayed(const Duration(milliseconds: 300));
      return;
    }
    await Api.post('/reservations/${r.id}/change', {'date': date, 'time': time});
  }

  /// 운영자: 안내문 글 고치기 (보내기 전만). 서버가 처음 글을 따로 보관함
  Future<Guide> editGuide(Guide guide, String message) async {
    final text = message.trim();
    if (text.isEmpty) throw const UserMessage('안내문 내용이 비어 있어요.');
    if (!isServer) {
      await Future.delayed(const Duration(milliseconds: 300));
      _fakeGuideEdits['${guide.date}|${guide.reservationId}|${guide.target}'] = text;
      return guide.withMessage(text);
    }
    final res = await Api.post(
        '/guides/${guide.date}/${Uri.encodeComponent(guide.reservationId)}/${guide.target}/edit',
        {'message': text}) as Map;
    return Guide.fromJson(Map<String, dynamic>.from(res));
  }

  /// 운영자: 승인한 운행의 안 보낸 안내문 보내기 (서버 POST /guides/{날짜}/send, C operator_tools.py).
  /// 돌려주는 값: 보낸 건수, 못 보낸 것 [{reservation_id, target, detail}]
  /// items 를 주면 고른 안내문만 (예약 번호·대상), resend=true 면 이미 보낸 것도 한 번 더
  Future<({int sent, List<Map<String, dynamic>> failed})> sendGuides(String date,
      {List<({String reservationId, String target})> items = const [], bool resend = false}) async {
    if (!isServer) {
      await Future.delayed(const Duration(milliseconds: 500));
      final sent = _fakeSent.putIfAbsent(date, () => {});
      if (items.isNotEmpty) {
        sent.addAll(items.map((i) => i.reservationId)); // 체험 모드는 사람 단위로 표시
        return (sent: items.length, failed: const <Map<String, dynamic>>[]);
      }
      final plan = await getPlan(date);
      final riders = plan == null ? <String>{} : _approvedRiders(plan);
      final before = sent.length;
      sent.addAll(riders);
      return (sent: (sent.length - before) * 3, failed: const <Map<String, dynamic>>[]);
    }
    final res = Map<String, dynamic>.from(await Api.post('/guides/$date/send', {
      if (items.isNotEmpty)
        'items': [for (final i in items) {'reservation_id': i.reservationId, 'target': i.target}],
      if (resend) 'resend': true,
    }) as Map);
    return (
      sent: (res['sent'] as num?)?.toInt() ?? 0,
      failed: [for (final f in (res['failed'] as List? ?? const [])) Map<String, dynamic>.from(f as Map)],
    );
  }

  /// 운영자: 날짜마다 승인했는데 안 보낸 안내문 수 (오늘 이후)
  Future<List<({String date, int count, int people})>> getUnsentGuides() async {
    if (!isServer) {
      final plan = await getPlan(fakePlanJson['date'] as String);
      if (plan == null) return const [];
      final left = _approvedRiders(plan).difference(_fakeSent[plan.date] ?? {});
      return left.isEmpty ? const [] : [(date: plan.date, count: left.length * 3, people: left.length)];
    }
    final list = await Api.get('/guides/unsent') as List;
    return [
      for (final e in list)
        (
          date: (e as Map)['date'] as String? ?? '',
          count: (e['count'] as num?)?.toInt() ?? 0,
          people: (e['people'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  /// 승인된 운행에 탄 사람 (예약 번호)
  Set<String> _approvedRiders(Plan plan) => {
        for (final l in plan.legs.where(plan.isLegApproved))
          for (final s in l.stops)
            for (final p in s.passengers) p.reservationId,
      };

  /// 운영자 메모 (운영자끼리만 봄). 예약 번호 → 메모
  Future<Map<String, String>> getMemos(String date) async {
    if (!isServer) {
      return {
        for (final e in _fakeMemos.entries)
          if (e.key.startsWith('$date|')) e.key.substring(date.length + 1): e.value,
      };
    }
    final res = await Api.get('/guides/$date/memos') as Map;
    return {
      for (final e in res.entries) e.key.toString(): ((e.value as Map)['memo'] ?? '').toString(),
    };
  }

  /// 운영자 메모 저장. 빈 글이면 지움
  Future<void> setMemo(String date, String reservationId, String memo) async {
    if (!isServer) {
      await Future.delayed(const Duration(milliseconds: 300));
      if (memo.trim().isEmpty) {
        _fakeMemos.remove('$date|$reservationId');
      } else {
        _fakeMemos['$date|$reservationId'] = memo.trim();
      }
      return;
    }
    await Api.post('/guides/$date/${Uri.encodeComponent(reservationId)}/memo', {'memo': memo});
  }

  /// 운영자: 그날 안내문 전체 (어르신·보호자·기사). 같은 사람·대상은 가장 최근 것만
  Future<List<Guide>> getGuides(String date) async {
    final List<Guide> all;
    if (isServer) {
      final list = await Api.get('/notifications', query: {'date': date}) as List;
      all = [
        for (final e in list)
          // 탑승알림(기사 탑승 확인)은 안내문이 아니라서 뺌
          if ((e as Map)['type'] != '탑승알림') Guide.fromJson(Map<String, dynamic>.from(e)),
      ];
    } else {
      all = [
        for (final g in _fakeGuides(Plan.fromJson(fakePlanJson, names: fakeUserNames)))
          if (_fakeGuideEdits['${g.date}|${g.reservationId}|${g.target}'] case final text?)
            g.withMessage(text)
          else
            g,
      ];
    }
    final latest = <String, Guide>{};
    for (final g in all) {
      final key = '${g.reservationId}|${g.target}';
      final old = latest[key];
      if (old == null || g.createdAt.compareTo(old.createdAt) >= 0) latest[key] = g;
    }
    return latest.values.toList();
  }

  /// 운영자: 안내문 만들기 (A make_guide → notifications 저장)
  Future<void> makeGuides(String date) async {
    if (!isServer) {
      await Future.delayed(const Duration(milliseconds: 600));
      return;
    }
    await Api.post('/plans/$date/guides');
  }

  /// 가짜 데이터용 안내문 (A의 정해진 틀과 비슷하게)
  List<Guide> _fakeGuides(Plan plan) {
    final out = <Guide>[];
    for (final leg in plan.legs.where((l) => l.isOutbound)) {
      for (final stop in leg.stops) {
        for (final p in stop.passengers) {
          Guide g(String target, String message) => Guide(
                reservationId: p.reservationId,
                date: plan.date,
                targetUserId: p.userId,
                target: target,
                type: '전날안내',
                message: message,
                writtenBy: 'template',
                sent: _fakeSent[plan.date]?.contains(p.reservationId) ?? false, // 체험 모드: 앱 안에서만
                sendStatus: (_fakeSent[plan.date]?.contains(p.reservationId) ?? false) ? '보냄' : '',
                createdAt: '${plan.date}T00:00:00',
              );
          final name = p.displayName;
          out.add(g('senior',
              '$name 어르신, 내일 병원 가는 날이에요.\n내일 ${formatTime(stop.time)}에 ${stop.name}에서 차를 타세요.\n원주세브란스기독병원에 진료 받으러 가요.${p.needCompanion ? '\n이번에는 보호자와 함께 가셔야 해요.' : ''}\n궁금하면 033-000-0000번으로 전화하세요.'));
          out.add(g('guardian',
              '[외래 동행 안내] $name 님\n· 진료: ${formatShortDate(plan.date)} ${formatTime(p.appointmentTime)} 원주세브란스기독병원\n· 탑승: ${formatTime(stop.time)} ${stop.name}\n· 동행: ${p.needCompanion ? '필요합니다. 병원 동행 또는 귀가 시 마중이 가능한지 알려 주세요.' : '필요 없어요.'}\n· 문의: 033-000-0000'));
          out.add(g('driver',
              '${stop.time} ${stop.name} $name → 원주세브란스기독병원 ${p.appointmentTime}${p.note.isNotEmpty ? ' · ${p.note}' : ''}'));
        }
      }
    }
    return out;
  }

  /// 운영자: AI 매니저 계획 반려
  Future<void> rejectPlan(Plan plan, String reason) async {
    if (!isServer) return;
    final op = Uri.encodeQueryComponent(Session.uid ?? 'operator');
    final why = Uri.encodeQueryComponent(reason);
    await Api.post('/manager/${plan.date}/reject?reason=$why&operator_id=$op');
  }

  /// 예약 목록
  Future<List<Reservation>> getReservations() async {
    if (isServer) return _serverReservations();
    return fakeReservationJson.map(Reservation.fromJson).toList();
  }

  /// 운영자: 그날 접수된 예약 전부 (확정·확인 필요·취소) + 어르신 이름(patientName).
  /// 서버 GET /reservations/{날짜}/received (C operator_tools.py). 옛 서버면 이름 없이 그날 예약
  Future<List<Reservation>> getReceived(String date) async {
    if (!isServer) {
      return fakeReservationJson.map(Reservation.fromJson).where((r) => r.date == date).toList()
        ..sort((a, b) => a.time.compareTo(b.time));
    }
    try {
      final list = await Api.get('/reservations/$date/received') as List;
      return [
        for (final e in list)
          () {
            final m = Map<String, dynamic>.from(e as Map);
            m['patient_name'] = m['name'] ?? '';
            return Reservation.fromJson(m);
          }(),
      ];
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow;
      return (await _serverReservations(date: date))..sort((a, b) => a.time.compareTo(b.time));
    }
  }

  /// 운영자 접수 목록(달력): 배차가 아직 확정되지 않은 예약 (진료일 오늘 이후, 날짜·시각순)
  /// 서버 GET /reservations/pending (D). stage: '계획 전' / '승인 전' / '배차 빠짐'
  Future<List<({Reservation r, String stage})>> getPendingReservations() async {
    if (!isServer) {
      return [for (final r in fakeReservationJson.map(Reservation.fromJson)) (r: r, stage: '계획 전')];
    }
    final list = await Api.get('/reservations/pending') as List;
    return [
      for (final e in list)
        () {
          final m = Map<String, dynamic>.from(e as Map);
          m['patient_name'] = m['name'] ?? '';
          return (r: Reservation.fromJson(m), stage: (m['stage'] as String?) ?? '');
        }(),
    ];
  }

  /// 운영자: 어르신·보호자가 새로 올린 예약 중 아직 [확인했어요]를 안 누른 것 (이름·사진 주소 포함)
  Future<List<Reservation>> getNewReservations() async {
    if (!isServer) return const [];
    final list = await Api.get('/reservations/new') as List;
    return [
      for (final e in list)
        () {
          final m = Map<String, dynamic>.from(e as Map);
          m['patient_name'] = m['name'] ?? '';
          return Reservation.fromJson(m);
        }(),
    ];
  }

  /// 운영자: 새 접수 예약 [확인했어요] (예약 상태는 그대로)
  Future<void> markSeen(Reservation r) async {
    if (!isServer || r.id.isEmpty) return;
    await Api.post('/reservations/${r.id}/seen', const {});
  }

  /// 운영자: '확인 필요' 예약들
  Future<List<Reservation>> getCheckReservations() async {
    if (isServer) return _serverReservations(status: '확인 필요');
    final all = await getReservations();
    return all.where((r) => r.needsCheck).toList();
  }

  /// 운영자: 확인 필요 예약을 확정
  Future<void> confirmReservation(Reservation reservation) =>
      _setStatus(reservation, '확정');

  /// 운영자: 확인 필요 예약을 취소 (배차돼 있으면 그 사람만 빼고 다시 배차)
  Future<void> cancelReservation(Reservation reservation) => cancelReservationAny(reservation);

  Future<void> _setStatus(Reservation r, String status) async {
    if (!isServer || r.id.isEmpty) {
      await Future.delayed(const Duration(milliseconds: 400));
      return;
    }
    await Api.post('/reservations/${r.id}/status',
        {'status': status, 'operator_id': Session.uid ?? 'operator'});
  }

  /// 운영자: 고친 예약 저장 → 확정 (서버 POST /reservations/{id}/edit).
  /// 이름·진료과는 서버에 저장하지 않음 (이름은 users, 진료과는 민감정보)
  Future<void> updateReservation(Reservation reservation) async {
    if (!isServer || reservation.id.isEmpty) {
      await Future.delayed(const Duration(milliseconds: 400));
      return;
    }
    await Api.post('/reservations/${reservation.id}/edit', {
      'date': reservation.date,
      'time': reservation.time,
      'prep': reservation.prep,
      'need_companion': reservation.needCompanion,
      'stay_hours': reservation.stayHours,
      'doc_type': reservation.docType,
      'operator_id': Session.uid ?? 'operator',
    });
  }
}
