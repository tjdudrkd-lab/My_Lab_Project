import '../models/reservation.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import 'stops.dart';

/// 차 시간 확정: 진료 며칠 전부터 차 시간을 보여 주는지.
/// 이보다 먼 예약은 운행 계획이 있어도 '확정 전'으로 보여 줌 (진료 시간만 보임)
const confirmDaysBefore = 3;

/// 서버 운행 계획(B의 make_plan 결과) 안에서 내 예약을 찾아 Trip(어르신·보호자 화면용)을 만듦.
/// approved: 운영자가 이 운행(또는 계획 전체)을 승인했는지. 승인 전이면 차 시간을 안 보여 줌 (확정 전)
/// B의 rider_view가 깃허브에 올라오면 이 파일 대신 그 결과를 쓰면 됨.
///
/// - 가는 편: direction "가는편" 운행의 내 거점 시각·장소·차량
/// - 귀가: direction "오는편"에서 confirmed == true 일 때만 (B 규칙: 영수증 전엔 안내 안 함)
Trip tripFromPlan({
  required Reservation reservation,
  Map<String, dynamic>? plan,
  required String name,
  String relation = '',
  Map<String, dynamic> drivers = const {}, // 차량별 기사 연락처 (서버 GET /drivers)
  bool approved = true,
}) {
  final r = reservation;
  final days = daysUntil(r.date);
  // 확정 = 운행 계획 있음 + 운영자 승인 + 진료 3일 전 이내. 아니면 차 시간·차 번호를 비워 둠
  final confirmed = plan != null && approved && days <= confirmDaysBefore;
  var pickupTime = '';
  var pickupPoint = stopName(r.pickupStop);
  var vehicle = '';
  var arrive = '';
  var returnTime = '';
  var homeTime = '';
  var note = '';

  for (final t in confirmed ? _list(plan?['trips']) : const []) {
    final trip = _map(t);
    for (final s in _list(trip['stops'])) {
      final stop = _map(s);
      for (final rd in _list(stop['riders'])) {
        final rider = _map(rd);
        if (rider['reservation_id'] != r.id) continue;
        if (trip['direction'] == '가는편') {
          pickupTime = _str(stop['time']);
          pickupPoint = _str(stop['stop_name'], pickupPoint);
          vehicle = _str(trip['vehicle']);
          arrive = _str(trip['arrive_time']);
        } else if (rider['confirmed'] == true) {
          returnTime = _str(trip['depart_time']);
          homeTime = _str(stop['time']);
        }
      }
    }
  }
  for (final f in _list(plan?['fallback'])) {
    final m = _map(f);
    if (m['reservation_id'] == r.id) note = '셔틀 운행이 어려워 운영센터에서 따로 연락드려요';
  }
  if (plan != null && pickupTime.isEmpty && note.isEmpty) {
    for (final e in _list(plan['excluded'])) {
      final m = _map(e);
      if (m['reservation_id'] == r.id) note = '예약 내용을 직원이 확인한 뒤 차 시간을 알려 드려요';
    }
  }
  if (!confirmed && note.isEmpty && days >= 0) {
    note = days > confirmDaysBefore
        ? '아직 확정 전이에요. 차 타는 시간은 진료 $confirmDaysBefore일 전에 정해져요'
        : '아직 확정 전이에요. 운영센터에서 차 시간을 정하고 있어요';
  }

  final events = <TripEvent>[];
  final times = <String>[];
  void add(String title, String place, String time, String shown) {
    events.add(TripEvent(title: title, place: place, time: shown, state: 'next'));
    times.add(time);
  }

  if (pickupTime.isNotEmpty) add('차 타기', pickupPoint, pickupTime, pickupTime);
  if (arrive.isNotEmpty) add('병원 도착', '', arrive, arrive);
  add('진료', r.hospital, r.time, '${formatHm(r.time)}~');
  add('귀가 차 출발', '병원 정문 앞', returnTime, returnTime.isEmpty ? '진료 후' : returnTime);
  if (homeTime.isNotEmpty) add('집 도착', pickupPoint, homeTime, homeTime);

  final states = _states(r.date, times);
  final withStates = [
    for (var i = 0; i < events.length; i++)
      TripEvent(
        title: events[i].title,
        place: events[i].place,
        time: events[i].time,
        state: states[i],
      ),
  ];

  return Trip(
    elderName: name,
    relation: relation,
    vehicleId: vehicle,
    driverPhone: _str(_map(drivers[vehicle])['phone']),
    reservation: r,
    pickupPoint: pickupPoint,
    pickupTime: pickupTime,
    pickupHint: pickupTime.isEmpty ? '' : '출발 10분 전까지 나와 계세요',
    hospitalArriveTime: arrive,
    returnTime: returnTime,
    returnPoint: '병원 정문 앞',
    homeTime: homeTime,
    nowStatus: _nowStatus(r.date, withStates),
    events: withStates,
    dayWord: dayLabel(r.date),
    note: note,
  );
}

/// 각 단계가 지났는지(done) / 지금인지(now) / 아직인지(next)
List<String> _states(String date, List<String> times) {
  final now = DateTime.now();
  final today = ymd(now);
  if (date.compareTo(today) < 0) return List.filled(times.length, 'done');
  if (date.compareTo(today) > 0) return List.filled(times.length, 'next');
  var last = -1; // 마지막으로 지난 단계
  for (var i = 0; i < times.length; i++) {
    final at = dateTimeOf(date, times[i]);
    if (at != null && !at.isAfter(now)) last = i;
  }
  return [
    for (var i = 0; i < times.length; i++)
      i < last
          ? 'done'
          : i == last
              ? (last == times.length - 1 ? 'done' : 'now')
              : 'next',
  ];
}

String _nowStatus(String date, List<TripEvent> events) {
  final today = ymd(DateTime.now());
  if (date.compareTo(today) < 0) return '다녀오셨어요';
  if (date.compareTo(today) > 0) return '예약 대기 중';
  final now = events.where((e) => e.isNow).toList();
  if (now.isEmpty) {
    return events.every((e) => e.isDone) ? '집에 도착' : '차 기다리는 중';
  }
  switch (now.first.title) {
    case '차 타기':
      return '병원 가는 중';
    case '병원 도착':
      return '진료 기다리는 중';
    case '진료':
      return '진료 받는 중';
    case '귀가 차 출발':
      return '집에 오는 중';
    default:
      return now.first.title;
  }
}

List<dynamic> _list(dynamic v) => v is List ? v : const [];
Map<String, dynamic> _map(dynamic v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
String _str(dynamic v, [String fallback = '']) =>
    v is String && v.isNotEmpty ? v : fallback;
