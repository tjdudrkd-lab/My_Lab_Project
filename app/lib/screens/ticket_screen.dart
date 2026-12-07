import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/reservation_repository.dart';
import '../data/speaker.dart';
import '../models/trip.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/open_link.dart';

/// 4 내 탑승권 (파란 배경)
/// 아래 버튼: 탑승권 PDF · 다음 예약 카드(병원 접수창구용) · 소리로 듣기
/// 소리는 기기 내장 목소리로 바로 읽고, 기기가 못 읽으면 A가 만든 서버 음성 파일을 엶
/// 다가오는 예약이 여러 개면 옆으로 밀거나 ‹ › 를 눌러 다른 날 탑승권을 봄.
/// 차 시간이 확정 전(운영자 승인 전 · 진료 3일 전보다 이른 때)이면 '확정 전' + 진료 시간만
class TicketScreen extends StatefulWidget {
  final Trip trip;

  const TicketScreen({super.key, required this.trip});

  @override
  State<TicketScreen> createState() => _TicketScreenState();
}

class _TicketScreenState extends State<TicketScreen> {
  late List<Trip> _trips = [widget.trip];
  int _index = 0;

  Trip get trip => _trips[_index];

  @override
  void initState() {
    super.initState();
    _loadOthers();
  }

  @override
  void dispose() {
    Speaker.stop();
    super.dispose();
  }

  /// 같은 분의 다른 날 탑승권도 받아 옴 (못 받으면 지금 것 하나만)
  Future<void> _loadOthers() async {
    try {
      final list = await ReservationRepository().getUpcomingTripsLike(widget.trip);
      if (!mounted || list.length <= 1) return;
      final i = list.indexWhere((t) => t.reservation.id == widget.trip.reservation.id);
      setState(() {
        _trips = list;
        _index = i < 0 ? 0 : i;
      });
    } catch (_) {}
  }

  void _move(int step) {
    final next = _index + step;
    if (next < 0 || next >= _trips.length) return;
    Speaker.stop();
    setState(() => _index = next);
  }

  /// A가 만든 탑승권 PDF·음성 파일 열기 (서버 /plans/{날짜}/tickets/{예약번호})
  Future<void> _openFile(BuildContext context, {required bool voice}) async {
    final repo = ReservationRepository();
    if (!voice && !trip.hasPickup) {
      showNote(context, '차 시간이 확정되면 탑승권 PDF를 만들 수 있어요.');
      return;
    }
    if (!repo.isServer) {
      showNote(context, voice ? '소리 안내는 로그인하면 들을 수 있어요.' : '탑승권 PDF는 로그인하면 볼 수 있어요.');
      return;
    }
    showNote(context, voice ? '음성 안내를 만들고 있어요…' : '탑승권을 만들고 있어요…');
    try {
      final files = await repo.makeTicketFiles(trip);
      if (!context.mounted) return;
      final url = voice ? files.voiceUrl : files.ticketUrl;
      if (url == null) {
        showNote(context,
            voice ? '음성 파일을 만들지 못했어요 (서버에 edge-tts 설치 필요)' : '탑승권 파일을 만들지 못했어요');
        return;
      }
      await openLink(context, url);
    } catch (e) {
      if (!context.mounted) return;
      showNote(
          context,
          e is UserMessage
              ? e.message
              : e is ApiException
                  ? e.message
                  : '서버에 연결할 수 없어요.');
    }
  }

  /// 다음 예약 요청 카드: 진료가 끝나고 접수창구에 보여 주면 다음 예약을 잡기 쉬움 (A card.py)
  Future<void> _openCard(BuildContext context) async {
    Speaker.stop();
    final repo = ReservationRepository();
    if (!repo.isServer) {
      showNote(context, '다음 예약 카드는 로그인하면 볼 수 있어요.');
      return;
    }
    showNote(context, '다음 예약 카드를 만들고 있어요…');
    try {
      final url = await repo.nextVisitCard(trip);
      if (!context.mounted) return;
      await openLink(context, url);
    } catch (e) {
      if (!context.mounted) return;
      showNote(
          context,
          e is UserMessage
              ? e.message
              : e is ApiException
                  ? e.message
                  : '서버에 연결할 수 없어요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = trip.reservation;
    final notices = [
      ...r.prep,
      if (r.needCompanion) '보호자와 함께 오세요',
    ];
    return AppPage(
      background: AppColors.navy,
      backdrop: [
        Positioned(
          left: -80,
          bottom: -80,
          child: Container(
            width: 300,
            height: 300,
            decoration: BoxDecoration(
              color: AppColors.navySoft,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ],
      top: const AppTopBar(title: '내 탑승권', onDark: true, centerTitle: true),
      children: [
        if (_trips.length > 1) ...[
          _Pager(
            index: _index,
            count: _trips.length,
            date: r.date,
            onPrev: _index > 0 ? () => _move(-1) : null,
            onNext: _index < _trips.length - 1 ? () => _move(1) : null,
          ),
          const SizedBox(height: 12),
        ],
        // 옆으로 밀어서 넘기기 (왼쪽으로 밀면 다음 날)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -150) _move(1);
            if (v > 150) _move(-1);
          },
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: _Ticket(key: ValueKey(_index), trip: trip),
          ),
        ),
        if (notices.isNotEmpty) ...[
          const SizedBox(height: 14),
          SoftCard(
            borderColor: null,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.yellow,
                    shape: BoxShape.circle,
                  ),
                  child: const Text(
                    '!',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    notices.join(',\n'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: PillButton(
                  label: '탑승권 PDF',
                  icon: Icons.picture_as_pdf_outlined,
                  background: Colors.white,
                  foreground: AppColors.navy,
                  height: 54,
                  fontSize: 16,
                  onPressed: () => _openFile(context, voice: false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PillButton(
                  label: '다음 예약 카드',
                  icon: Icons.event_repeat,
                  background: Colors.white,
                  foreground: AppColors.navy,
                  height: 54,
                  fontSize: 16,
                  onPressed: () => _openCard(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '다음 예약 카드는 진료가 끝나고 접수창구에 보여 주세요',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
          ),
          const SizedBox(height: 10),
          PillButton(
            label: '소리로 들려주세요',
            icon: Icons.volume_up_outlined,
            background: AppColors.night,
            foreground: AppColors.yellow,
            height: 80,
            fontSize: 23,
            onPressed: () async {
              final ok = await Speaker.toggle(Speaker.forTrip(trip));
              if (!ok && context.mounted) await _openFile(context, voice: true);
            },
          ),
        ],
      ),
    );
  }
}

/// 탑승권이 여러 장일 때: ‹ 12월 10일 (목) · D-3  1/3 ›
class _Pager extends StatelessWidget {
  final int index;
  final int count;
  final String date;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  const _Pager({required this.index, required this.count, required this.date, this.onPrev, this.onNext});

  Widget _arrow(IconData icon, VoidCallback? onTap) => Opacity(
        opacity: onTap == null ? 0.3 : 1,
        child: CircleButton(icon: icon, size: 44, background: Colors.white, color: AppColors.navy, onTap: onTap),
      );

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _arrow(Icons.chevron_left, onPrev),
        Expanded(
          child: Column(
            children: [
              Text('${formatShortDate(date)} · ${dDay(date)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Colors.white)),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < count; i++)
                    Container(
                      width: i == index ? 18 : 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: i == index ? AppColors.yellow : Colors.white54,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text('탑승권 ${index + 1} / $count · 옆으로 밀어서 넘겨요',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white70)),
            ],
          ),
        ),
        _arrow(Icons.chevron_right, onNext),
      ],
    );
  }
}

class _Ticket extends StatelessWidget {
  final Trip trip;

  const _Ticket({super.key, required this.trip});

  @override
  Widget build(BuildContext context) {
    final r = trip.reservation;
    const small = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w700,
      color: AppColors.ink,
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000A28),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: AppColors.yellow,
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('한걸음 셔틀', style: small),
                    Text(
                      !trip.hasPickup
                          ? '확정 전'
                          : trip.vehicleId.isEmpty
                              ? '배정 중'
                              : vehicleLabel(trip.vehicleId),
                      style: const TextStyle(
                          fontSize: 26, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
                const Spacer(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('타는 분', style: small),
                    Text(
                      '${trip.elderName} 님',
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatShortDate(r.date)} · ${dDay(r.date)} 타는 시간',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.sub,
                  ),
                ),
                if (trip.hasPickup)
                  Text(
                    formatHm(trip.pickupTime),
                    style: const TextStyle(
                      fontSize: 80,
                      fontWeight: FontWeight.w900,
                      color: AppColors.navy,
                      height: 1.1,
                      letterSpacing: -4,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  )
                else ...[
                  // 확정 전: 큰 숫자 대신 '확정 전' + 언제 정해지는지
                  const Padding(
                    padding: EdgeInsets.only(top: 6, bottom: 4),
                    child: Text('확정 전',
                        style: TextStyle(
                            fontSize: 52, fontWeight: FontWeight.w900, color: AppColors.amber, height: 1.1)),
                  ),
                  Text(
                    trip.note.isNotEmpty ? trip.note : '차 타는 시간은 곧 알려 드려요',
                    style: const TextStyle(fontSize: 16, height: 1.45, fontWeight: FontWeight.w700, color: AppColors.sub),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  trip.pickupPoint,
                  style: const TextStyle(
                      fontSize: 23, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
          const _Perforation(),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 22),
            child: Row(
              children: [
                Expanded(
                  child: _Fact(
                    label: '병원 도착',
                    value: trip.hospitalArriveTime.isEmpty ? '확정 전' : formatHm(trip.hospitalArriveTime),
                  ),
                ),
                Expanded(child: _Fact(label: '진료', value: formatHm(r.time))),
                Expanded(
                  child: _Fact(
                    label: '돌아오는 차',
                    value: trip.hasReturn
                        ? '${formatHm(trip.returnTime)} 예정'
                        : '진료 후',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 표를 뜯는 점선 + 양옆 반원 홈 (반원은 카드 모서리에서 잘려 보임)
class _Perforation extends StatelessWidget {
  const _Perforation();

  Widget _notch() => Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
          color: AppColors.navy,
          shape: BoxShape.circle,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            left: 22,
            right: 22,
            child: LayoutBuilder(
              builder: (context, c) {
                final count = (c.maxWidth / 10).floor();
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(
                    count,
                    (_) => Container(width: 5, height: 2, color: AppColors.line),
                  ),
                );
              },
            ),
          ),
          Positioned(left: -14, top: 0, child: _notch()),
          Positioned(right: -14, top: 0, child: _notch()),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  final String label;
  final String value;

  const _Fact({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: AppColors.sub,
          ),
        ),
        const SizedBox(height: 2),
        // "13:30 예정"이 칸보다 길면 한 줄 그대로 글자만 줄임
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
