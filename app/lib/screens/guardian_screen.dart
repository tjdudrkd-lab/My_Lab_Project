import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/logout_button.dart';
import '../widgets/notification_bell.dart';
import '../widgets/push_card.dart';
import '../widgets/settings_button.dart';
import '../widgets/timeline.dart';
import 'guardian_map_screen.dart';
import 'ticket_screen.dart';

/// 5 보호자: 가족별 지금 상황 + 다녀오는 길
class GuardianScreen extends StatefulWidget {
  const GuardianScreen({super.key});

  @override
  State<GuardianScreen> createState() => _GuardianScreenState();
}

class _GuardianScreenState extends State<GuardianScreen> {
  final _repo = ReservationRepository();
  late final Future<List<Trip>> _trips;
  int _selected = 0;

  @override
  void initState() {
    super.initState();
    _trips = _repo.getFamilyTrips();
  }

  String _errorText(Object e) {
    if (e is UserMessage) return e.message;
    if (e is ApiException) return e.message;
    return '서버에 연결할 수 없어요. 백엔드가 켜져 있는지 확인해 주세요.';
  }

  /// 기사님께 전화: 서버(GET /drivers)에서 받은 그 차 기사 번호로. 없으면 운영센터 안내
  Future<void> _callDriver(Trip trip) async {
    if (trip.driverPhone.isEmpty) {
      showNote(context, '기사님 연락처가 아직 없어요. 운영센터 033-000-0000');
      return;
    }
    var ok = false;
    try {
      ok = await launchUrl(Uri(scheme: 'tel', path: trip.driverPhone));
    } catch (_) {
      // 전화 앱이 없는 기기(PC 등): 번호만 보여줌
    }
    if (!ok && mounted) {
      showNote(context, '${vehicleLabel(trip.vehicleId)} 기사님 ${trip.driverPhone}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Trip>>(
      future: _trips,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const AppPage(
            top: AppTopBar(title: '보호자', trailing: LogoutButton()),
            children: [CenterMessage()],
          );
        }
        if (snap.hasError) {
          return AppPage(
            top: const AppTopBar(title: '보호자', trailing: LogoutButton()),
            children: [CenterMessage(text: _errorText(snap.error!))],
          );
        }
        final trips = snap.data ?? const <Trip>[];
        if (trips.isEmpty) {
          // 지난 예약은 탑승권으로 안 보여 줌 → 새 예약 넣는 방법 안내
          return const AppPage(
            top: AppTopBar(title: '보호자', trailing: LogoutButton()),
            children: [
              SizedBox(height: 40),
              _EmptyTrip(),
              SizedBox(height: 16),
              PushCard(), // 일정이 없어도 미리 휴대폰 알림을 켜 둘 수 있게
            ],
          );
        }
        final trip = trips[_selected < trips.length ? _selected : 0];
        return AppPage(
          top: _topRow(trips),
          children: _body(trip),
          bottom: Row(
            children: [
              Expanded(
                child: PillButton(
                  label: '기사님께 전화',
                  icon: Icons.call,
                  background: AppColors.night,
                  foreground: AppColors.yellow,
                  height: 66,
                  fontSize: 17,
                  onPressed: () => _callDriver(trip),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PillButton(
                  label: '탑승권 보기',
                  background: Colors.white,
                  foreground: AppColors.ink,
                  borderColor: AppColors.line,
                  height: 66,
                  fontSize: 17,
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => TicketScreen(trip: trip)),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 맨 위: 뒤로 / 가족 고르기 / 알림 종 · 설정 · 로그아웃
  Widget _topRow(List<Trip> trips) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Row(
        children: [
          if (Navigator.of(context).canPop()) ...[
            CircleButton(
              icon: Icons.chevron_left,
              size: 40,
              outlined: true,
              onTap: () => Navigator.pop(context),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < trips.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChipButton(
                        label: trips[i].relation.isEmpty ? trips[i].elderName : trips[i].relation,
                        selected: i == _selected,
                        onTap: () => setState(() => _selected = i),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const NotificationBell(roles: ['guardian']),
          const SizedBox(width: 8),
          const SettingsButton(),
          const SizedBox(width: 8),
          const LogoutButton(compact: true),
        ],
      ),
    );
  }

  List<Widget> _body(Trip trip) {
    final r = trip.reservation;
    final events = trip.events;
    return [
      // 차 시간 확정 전이면 언제 정해지는지 (진료 시간은 아래 일정에 그대로)
      if (!trip.hasPickup && trip.note.isNotEmpty) ...[
        NoticeLine(trip.note, tone: Tone.warn, icon: Icons.schedule, fontSize: 14),
        const SizedBox(height: 12),
      ],
      // 지금 상황(파랑) + 집 도착(노랑): 글자 줄 수에 맞춘 높이 (제목과 큰 글자 사이 빈 칸 없게)
      LayoutBuilder(builder: (context, box) {
        final nowWidth = (box.maxWidth - 10) * 3 / 5 - 36;
        return SizedBox(
          height: _tileHeight(context, nowWidth, trip.nowStatus),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 3, child: _NowTile(trip: trip)),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: _HomeTile(trip: trip)),
            ],
          ),
        );
      }),
      const SizedBox(height: 12),
      PillButton(
        label: '지금 셔틀 위치 보기',
        icon: Icons.location_on,
        background: Colors.white,
        foreground: AppColors.navy,
        borderColor: AppColors.line,
        height: 60,
        fontSize: 17,
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => GuardianMapScreen(
                elderName: trip.elderName, relation: trip.relation, driverPhone: trip.driverPhone),
          ),
        ),
      ),
      const SizedBox(height: 12),
      // 휴대폰 알림이 꺼져 있을 때만 보이는 안내 (켜면 사라짐)
      const PushCard(),
      SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${formatShortDate(r.date)} 다녀오는 길',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.sub,
              ),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < events.length; i++)
              TimelineRow(
                dotColor: _dotColor(events[i]),
                dotStyle: _dotStyle(events[i]),
                lineAbove: i == 0 ? null : _lineColor(events[i]),
                lineBelow:
                    i == events.length - 1 ? null : _lineColor(events[i + 1]),
                dotTop: 2,
                dotSize: 18,
                bottomGap: i == events.length - 1 ? 0 : 16,
                child: _EventText(event: events[i]),
              ),
          ],
        ),
      ),
      if (r.prep.isNotEmpty || r.needCompanion || r.needsCheck) ...[
        const SizedBox(height: 12),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '챙겨 주세요',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppColors.sub,
                ),
              ),
              const SizedBox(height: 8),
              for (final p in r.prep) _Bullet(text: p, color: AppColors.red),
              if (r.needCompanion)
                const _Bullet(text: '보호자 동행이 필요해요', color: AppColors.navy),
              if (r.needsCheck)
                const _Bullet(
                    text: '예약 내용을 직원이 확인하고 있어요', color: AppColors.amber),
            ],
          ),
        ),
      ],
    ];
  }

  /// 두 칸 높이: 위아래 여백 + 제목 한 줄 + 사이 10 + 큰 글자 (한 줄 / 두 줄)
  double _tileHeight(BuildContext context, double width, String status) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      text: TextSpan(text: status, style: _FitStatus.style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final lines = painter.width <= width ? 1 : 2;
    painter.dispose();
    final s = scaler.scale(1).clamp(1.0, 1.35).toDouble();
    // 집 도착 칸(큰 숫자 + "도착 예정")은 최소 두 줄 높이
    return 36 + 21 * s + 10 + (lines == 1 ? 58 : 77) * s;
  }

  Color _dotColor(TripEvent e) => e.isNow
      ? AppColors.red
      : (e.isDone ? AppColors.navy : AppColors.faint);

  DotStyle _dotStyle(TripEvent e) => e.isNow
      ? DotStyle.ring
      : (e.isDone ? DotStyle.filled : DotStyle.hollow);

  /// 지났거나 지금인 단계까지는 파란 선, 그 뒤는 옅은 선
  Color _lineColor(TripEvent to) =>
      (to.isDone || to.isNow) ? AppColors.navy : AppColors.line;
}

/// 지금 상황 (파란 칸)
/// 다가오는 일정이 없을 때
class _EmptyTrip extends StatelessWidget {
  const _EmptyTrip();

  @override
  Widget build(BuildContext context) {
    return const SoftCard(
      child: Column(
        children: [
          IconDot(icon: Icons.event_available, tone: Tone.info, size: 56),
          SizedBox(height: 14),
          Text('다가오는 병원 일정이 없어요',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AppColors.ink)),
          SizedBox(height: 8),
          Text('어르신이 [병원 가는 날]에서 진료 예약 서류를 찍으면\n여기에 탑승권과 셔틀 시간이 나와요',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w600, color: AppColors.sub)),
        ],
      ),
    );
  }
}

class _NowTile extends StatelessWidget {
  final Trip trip;

  const _NowTile({required this.trip});

  @override
  Widget build(BuildContext context) {
    final who = trip.relation.isEmpty ? '${trip.elderName} 님' : trip.relation;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '지금 $who${josa(who, '은', '는')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Align(alignment: Alignment.topLeft, child: _FitStatus(text: trip.nowStatus)),
          ),
        ],
      ),
    );
  }
}

/// 지금 상황 큰 글자: 한 줄에 들어가면 한 줄, 안 들어가면 띄어쓰기에서 두 줄로 나눔.
/// 두 줄로도 넘치면 글자를 칸에 맞게 줄임 (어떤 상태 글자가 와도 칸 밖으로 안 나감)
class _FitStatus extends StatelessWidget {
  final String text;

  const _FitStatus({required this.text});

  static const style = TextStyle(
    fontSize: 32,
    fontWeight: FontWeight.w900,
    color: Colors.white,
    height: 1.2,
    letterSpacing: -1,
  );

  /// 두 줄로 나눌 때 두 줄 길이가 가장 비슷해지는 띄어쓰기에서 자름
  static String _twoLines(String t) {
    final words = t.split(' ');
    if (words.length < 2) return t;
    var best = 1, bestDiff = t.length;
    for (var i = 1; i < words.length; i++) {
      final diff = (words.take(i).join(' ').length - words.skip(i).join(' ').length).abs();
      if (diff < bestDiff) {
        best = i;
        bestDiff = diff;
      }
    }
    return '${words.take(best).join(' ')}\n${words.skip(best).join(' ')}';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context);
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scale,
        maxLines: 1,
      )..layout();
      final oneLine = painter.width <= box.maxWidth;
      painter.dispose();
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(oneLine ? text : _twoLines(text), style: style, maxLines: 2),
      );
    });
  }
}

/// 집 도착 예정 (노란 칸)
class _HomeTile extends StatelessWidget {
  final Trip trip;

  const _HomeTile({required this.trip});

  @override
  Widget build(BuildContext context) {
    // 큰 글자(14:30 / 진료 후) 한 줄 + 아래 작은 글자(도착 예정 / 알려드려요) 한 줄.
    // 큰 글자는 칸 폭에 꽉 차게 (넘치면 줄이고, 남으면 키움)
    final big = trip.hasReturn ? formatHm(trip.homeTime) : '진료 후';
    final small = trip.hasReturn ? '도착 예정' : '알려드려요';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      decoration: BoxDecoration(
        color: AppColors.yellow,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '집 도착',
            maxLines: 1,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: FittedBox(
              fit: BoxFit.contain,
              alignment: Alignment.topLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    big,
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      color: AppColors.ink,
                      height: 1.05,
                      letterSpacing: -1.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    small,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EventText extends StatelessWidget {
  final TripEvent event;

  const _EventText({required this.event});

  @override
  Widget build(BuildContext context) {
    final color = event.isNow
        ? AppColors.red
        : (event.isDone ? AppColors.ink : AppColors.sub);
    // 시각은 제목 줄과 같은 높이 가운데에 (장소 줄은 그 아래).
    // 시각 칸은 폭을 고정하고 숫자 끝(분)을 오른쪽에 맞춰서, 줄마다 ':' 위치가 같게 (세로로 가지런히)
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                event.title,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.3,
                  fontWeight: event.isNow ? FontWeight.w900 : FontWeight.w700,
                  color: color,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _TimeCell(time: event.time, now: event.isNow),
          ],
        ),
        if (event.place.isNotEmpty)
          Text(
            event.place,
            style: const TextStyle(fontSize: 13, color: AppColors.sub),
          ),
      ],
    );
  }
}

/// 다녀오는 길 시각 칸: "9:02", "10:01", "10:30~" 의 ':' 가 위아래로 한 줄에 오게.
/// 숫자는 같은 폭 글꼴로 오른쪽 맞춤, "~" 는 숫자 칸 밖 작은 칸에 따로 둠
class _TimeCell extends StatelessWidget {
  final String time;
  final bool now;

  const _TimeCell({required this.time, required this.now});

  @override
  Widget build(BuildContext context) {
    final raw = time.trim();
    final open = raw.endsWith('~'); // "10:30~" = 그 시각부터
    final hm = formatHm(open ? raw.substring(0, raw.length - 1) : raw);
    final style = TextStyle(
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: 15,
      height: 1.3,
      fontWeight: now ? FontWeight.w800 : FontWeight.w600,
      color: now ? AppColors.red : AppColors.sub,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 50, child: Text(hm, textAlign: TextAlign.right, style: style, softWrap: false, overflow: TextOverflow.visible)),
        SizedBox(width: 14, child: Text(open ? '~' : '', style: style)),
      ],
    );
  }
}

class _Bullet extends StatelessWidget {
  final String text;
  final Color color;

  const _Bullet({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
