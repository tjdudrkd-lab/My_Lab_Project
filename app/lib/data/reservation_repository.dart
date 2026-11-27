import 'dart:typed_data';
import '../models/app_notification.dart';
import '../models/guide.dart';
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
    final trips = <Trip>[];
    for (final e in elders) {
      final name = e['elder_name'] as String? ?? '';
      final trip = await _serverTripOf(e['elder_id'] as String? ?? '', name,
          relation: '$name 님');
      if (trip != null) trips.add(trip);
    }
    return trips;
  }

  /// 보호자 알림 (최신순). 서버: 가족 예약마다 보호자용 안내문 (notifications, target=guardian)
  Future<List<AppNotification>> getNotifications() async {
    if (!isServer) {
      final list = fakeNotificationJson.map(AppNotification.fromJson).toList();
      list.sort((a, b) => b.time.compareTo(a.time));
      return list;
    }
    final list = <AppNotification>[];
    for (final trip in await getFamilyTrips()) {
      final rid = trip.reservation.id;
      if (rid.isEmpty) continue;
      final notes = await Api.get('/notifications',
          query: {'reservation_id': rid, 'target': 'guardian'}) as List;
      for (final e in notes) {
        final n = Map<String, dynamic>.from(e as Map);
        final changed = n['type'] == '변경안내';
        list.add(AppNotification(
          type: changed ? 'return' : 'schedule',
          title: changed ? '${trip.relation} 일정이 바뀌었어요' : '${trip.relation} 병원 일정 안내',
          body: n['message'] as String? ?? '',
          time: _localTime(n['created_at'] as String? ?? ''),
          read: !changed,
        ));
      }
    }
    list.sort((a, b) => b.time.compareTo(a.time));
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

  // ── 기사·운영자 ──────────────────────────────────────

  /// 화면에 처음 띄울 운행 날짜: 다가오는 예약 날짜 (없으면 가장 최근)
  Future<String> pickServiceDate() async {
    if (!isServer) return fakePlanJson['date'] as String;
    final r = _pickUpcoming(await _serverReservations());
    return r?.date ?? ymd(DateTime.now());
  }

  /// 기사 본인 차량 (가입 때 고른 차. 없으면 V1)
  String get myVehicleId =>
      isServer ? (Session.user?['vehicle'] as String? ?? 'V1') : 'V1';

  /// 운행 계획에 없는 이름 채우기: 기사용 안내문("07:38 부론면 … 김말순 → …")에서 이름을 읽음.
  /// D가 운행 계획에 이름을 넣어 주면 이 함수는 지워도 됨.
  Future<Map<String, String>> _riderNames(String date) async {
    final names = <String, String>{};
    final uid = Session.uid;
    if (uid != null && Session.name.isNotEmpty) names[uid] = Session.name;
    try {
      final list = await Api.get('/notifications',
          query: {'date': date, 'target': 'driver'}) as List;
      for (final e in list) {
        final n = Map<String, dynamic>.from(e as Map);
        final who = n['target_user_id'] as String? ?? '';
        final name = _nameFromDriverGuide(n['message'] as String? ?? '');
        if (who.isNotEmpty && name != null) names[who] = name;
      }
    } catch (_) {
      // 안내문이 아직 없어도 운행표는 보여줌 (이름 대신 "승객 ○○○○")
    }
    return names;
  }

  String? _nameFromDriverGuide(String message) {
    final head = message.split('→').first.trim().split(RegExp(r'\s+'));
    if (head.length < 2) return null;
    final name = head.last.replaceAll(RegExp(r'\(.*\)'), '');
    return RegExp(r'^[가-힣]{2,4}$').hasMatch(name) ? name : null;
  }

  /// 날짜별 운행 계획. 서버에 아직 없으면 null
  Future<Plan?> getPlan(String date) async {
    if (!isServer) return Plan.fromJson(fakePlanJson, names: fakeUserNames);
    final json = await _serverPlanJson(date);
    if (json == null) return null;
    return Plan.fromJson(json, names: await _riderNames(date));
  }

  /// 운영자: 그날 예약으로 운행 계획 만들기 (B make_plan) → 승인 대기
  Future<Plan> createPlan(String date) async {
    if (!isServer) return Plan.fromJson(fakePlanJson, names: fakeUserNames);
    final json = Map<String, dynamic>.from(await Api.post('/plans/$date') as Map);
    return Plan.fromJson(json, names: await _riderNames(date));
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
      await Future.delayed(const Duration(milliseconds: 600));
      return;
    }
    final op = Uri.encodeQueryComponent(Session.uid ?? 'operator');
    if (plan.byManager) {
      await Api.post('/manager/${plan.date}/approve?operator_id=$op');
    } else {
      await Api.post('/plans/${plan.date}/approve?operator_id=$op');
      // 안내문은 부를 때마다 새로 쌓이니까, 아직 없을 때만 만들기
      final existing =
          await Api.get('/notifications', query: {'date': plan.date}) as List;
      if (existing.isEmpty) await Api.post('/plans/${plan.date}/guides');
    }
  }

  /// 운영자: 그날 안내문 전체 (어르신·보호자·기사). 같은 사람·대상은 가장 최근 것만
  Future<List<Guide>> getGuides(String date) async {
    final List<Guide> all;
    if (isServer) {
      final list = await Api.get('/notifications', query: {'date': date}) as List;
      all = [
        for (final e in list) Guide.fromJson(Map<String, dynamic>.from(e as Map)),
      ];
    } else {
      all = _fakeGuides(Plan.fromJson(fakePlanJson, names: fakeUserNames));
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
                sent: plan.isApproved,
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

  /// 운영자: '확인 필요' 예약들
  Future<List<Reservation>> getCheckReservations() async {
    if (isServer) return _serverReservations(status: '확인 필요');
    final all = await getReservations();
    return all.where((r) => r.needsCheck).toList();
  }

  /// 운영자: 확인 필요 예약을 확정
  Future<void> confirmReservation(Reservation reservation) =>
      _setStatus(reservation, '확정');

  /// 운영자: 확인 필요 예약을 취소
  Future<void> cancelReservation(Reservation reservation) =>
      _setStatus(reservation, '취소');

  Future<void> _setStatus(Reservation r, String status) async {
    if (!isServer || r.id.isEmpty) {
      await Future.delayed(const Duration(milliseconds: 400));
      return;
    }
    await Api.post('/reservations/${r.id}/status',
        {'status': status, 'operator_id': Session.uid ?? 'operator'});
  }

  /// 운영자: 고친 예약 저장. 서버에 수정 주소가 아직 없음 (D에 요청)
  Future<void> updateReservation(Reservation reservation) async {
    if (isServer) {
      throw const UserMessage('예약 내용 수정은 서버 주소가 생기면 연결돼요. 지금은 확정·취소만 할 수 있어요.');
    }
    await Future.delayed(const Duration(milliseconds: 400));
  }
}
