import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../data/api.dart';
import '../data/location_sender.dart';
import '../data/reservation_repository.dart';
import '../models/plan.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/leg_card.dart';
import '../widgets/logout_button.dart';
import '../widgets/manager_card.dart';
import '../widgets/notification_bell.dart';
import '../widgets/settings_button.dart';
import '../widgets/stat_box.dart';
import 'auth/operator_review_screen.dart';
import 'route_map_screen.dart';
import 'vehicle_map_screen.dart';

/// 기사: 운행 일정 (DESIGN_v2 4-6). 위: 날짜 알약 · 알림 · 로그아웃 (설정 없음)
/// 차 고르기 → 상태 띠(운행 전/중) → 숫자 칸 → 운행 카드(승객 오른쪽 체크 칸, 길안내) → 맨 아래 [운행 시작]/[운행 끝]
/// 다른 호차는 조회만 가능.
///
/// viewOnly=true: 운영자가 내 화면 모음에서 여는 보기 전용 (기사 화면과 다르게)
///  - 위: 알림 · 가입 심사 · 설정 · 로그아웃 (운영자 화면과 같음), 날짜 알약은 차 고르기 줄 앞
///  - AI 운영 매니저 카드, 탑승 여부(기사님이 체크한 것) 보기, 길안내 없음, [실시간 위치 보기]
class DriverScreen extends StatefulWidget {
  final bool viewOnly;

  const DriverScreen({super.key, this.viewOnly = false});

  @override
  State<DriverScreen> createState() => _DriverScreenState();
}

class _DriverScreenState extends State<DriverScreen> {
  final _repo = ReservationRepository();
  late final String _myVehicleId = widget.viewOnly ? '' : _repo.myVehicleId;
  late String _selectedId = _myVehicleId;
  late Future<Plan?> _plan;
  String _date = '';

  // 탑승 확인 (내 차만). "운행id|예약번호". 서버: trip_logs에 저장 + 보호자 탑승 알림
  final Set<String> _boarded = {};
  final Set<String> _saving = {}; // 서버에 보내는 중인 승객 (연속 누름 방지)

  // 운행 중 위치 보내기 (내 차만)
  Plan? _loadedPlan;
  LocationSender? _sender;
  bool _starting = false;
  String _locStatus = '';

  @override
  void initState() {
    super.initState();
    _plan = _load(null);
  }

  @override
  void dispose() {
    _sender?.stop();
    super.dispose();
  }

  /// 지금 하고 있는(없으면 다음) 내 차 운행 id. 위치와 함께 보내서 보호자 화면이 어느 운행인지 앎
  String _currentTripId() {
    final plan = _loadedPlan;
    if (plan == null) return '';
    final legs = plan.legs.where((l) => l.vehicle == _myVehicleId).toList();
    final now = DateTime.now();
    for (final l in legs) {
      final start = dateTimeOf(plan.date, l.departTime);
      final end = dateTimeOf(plan.date, l.arriveTime);
      if (start == null || end == null) continue;
      if (!now.isBefore(start.subtract(const Duration(minutes: 30))) &&
          !now.isAfter(end)) {
        return l.tripId;
      }
    }
    for (final l in legs) {
      final start = dateTimeOf(plan.date, l.departTime);
      if (start != null && start.isAfter(now)) return l.tripId;
    }
    return legs.isEmpty ? '' : legs.last.tripId;
  }

  Future<void> _startDrive() async {
    if (_starting || _sender != null) return;
    setState(() {
      _starting = true;
      _locStatus = '위치를 확인하고 있어요…';
    });
    final sender = LocationSender(
      vehicleId: _myVehicleId,
      date: _date,
      sendToServer: _repo.isServer,
      currentTripId: _currentTripId,
      onStatus: (text) {
        if (mounted) setState(() => _locStatus = text);
      },
    );
    try {
      await sender.start();
      if (mounted) {
        setState(() => _sender = sender);
      } else {
        sender.stop();
      }
    } catch (e) {
      sender.stop();
      if (mounted) {
        setState(() => _locStatus = '');
        showNote(context, e is UserMessage ? e.message : '위치를 켤 수 없어요.');
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _stopDrive() {
    _sender?.end();
    setState(() {
      _sender = null;
      _locStatus = '운행을 끝냈어요. 위치 보내기를 멈췄어요.';
    });
  }

  /// date 가 null 이면 운행이 있는 가까운 날짜 (오늘 또는 다음 운행일)
  Future<Plan?> _load(String? date) async {
    _date = date ?? await _repo.pickServiceDate();
    final plan = await _repo.getPlan(_date);
    _loadedPlan = plan;
    _boarded.clear();
    if (plan != null) {
      try {
        _boarded.addAll(await _repo.getBoarded(_date));
      } catch (_) {
        // 기록을 못 불러와도 운행표는 보여줌
      }
    }
    return plan;
  }

  /// 날짜 알약에서 다른 날을 고름 (운행 중이면 위치 보내기는 그대로 계속)
  void _setDate(String date) => setState(() => _plan = _load(date));

  /// 운영자 보기: 탑승 여부 새로 받기
  Future<void> _refreshBoarded() async {
    try {
      final b = await _repo.getBoarded(_date);
      if (mounted) {
        setState(() => _boarded
          ..clear()
          ..addAll(b));
      }
    } catch (e) {
      if (mounted) showNote(context, e is ApiException ? e.message : '탑승 기록을 불러오지 못했어요.');
    }
  }

  /// 누르면 바로 표시하고 서버에 저장 (운영자 알림에도 감). 실패하면 되돌리고 알려 줌
  Future<void> _toggle(String key) async {
    if (_saving.contains(key)) return;
    final on = !_boarded.contains(key);
    final parts = key.split('|');
    setState(() {
      on ? _boarded.add(key) : _boarded.remove(key);
      _saving.add(key);
    });
    try {
      await _repo.setBoarded(_date, parts[0], parts[1], on);
    } catch (e) {
      if (mounted) {
        setState(() => on ? _boarded.remove(key) : _boarded.add(key));
        showNote(context,
            e is ApiException ? e.message : '탑승 확인을 저장하지 못했어요. 다시 눌러 주세요.');
      }
    } finally {
      if (mounted) setState(() => _saving.remove(key));
    }
  }

  Widget _topBar() {
    if (widget.viewOnly) {
      return AppTopBar(
        title: '운행 일정',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          const NotificationBell(roles: ['operator']),
          if (_repo.isServer) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: '가입 심사',
              child: CircleButton(
                icon: Icons.how_to_reg,
                outlined: true,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const OperatorReviewScreen()),
                ),
              ),
            ),
          ],
          const SizedBox(width: 8),
          const SettingsButton(),
          const SizedBox(width: 8),
          const LogoutButton(compact: true),
        ]),
      );
    }
    return AppTopBar(
      title: '운행 일정',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (_date.isNotEmpty) ...[DatePill(date: _date, onPicked: _setDate), const SizedBox(width: 8)],
        const NotificationBell(roles: ['driver']),
        const SizedBox(width: 8),
        const LogoutButton(compact: true),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Plan?>(
      future: _plan,
      builder: (context, snap) {
        final List<Widget> body;
        Widget? bottom;
        if (snap.connectionState != ConnectionState.done) {
          body = const [CenterMessage()];
        } else if (snap.hasError) {
          final e = snap.error;
          body = [
            CenterMessage(text: e is ApiException ? e.message : '운행 일정을 불러오지 못했어요'),
          ];
        } else if (snap.data == null) {
          body = [
            if (widget.viewOnly) ..._operatorTop(const []),
            CenterMessage(
                text: widget.viewOnly
                    ? '${formatShortDate(_date)} 운행 계획이 아직 없어요\n[운행 계획 승인]에서 만들어 주세요'
                    : '${formatShortDate(_date)} 운행 계획이 아직 없어요\n운영자가 만들면 여기 보여요'),
          ];
        } else {
          body = _schedule(snap.data!);
          if (!widget.viewOnly && _selectedId == _myVehicleId && _myVehicleId.isNotEmpty) {
            bottom = _driveButton();
          }
        }
        return AppPage(top: _topBar(), children: body, bottom: bottom);
      },
    );
  }

  /// 맨 아래: 운행 전 [운행 시작] (노랑) / 운행 중 [운행 끝] (night + 노란 글자)
  Widget _driveButton() {
    final running = _sender != null;
    return PillButton(
      label: running ? '운행 끝' : (_starting ? '위치 확인 중…' : '운행 시작'),
      icon: running ? Icons.stop_circle_outlined : Icons.play_arrow_rounded,
      background: running ? AppColors.night : AppColors.yellow,
      foreground: running ? AppColors.yellow : AppColors.ink,
      onPressed: _starting ? null : (running ? _stopDrive : _startDrive),
    );
  }

  /// 운영자 보기: 날짜 알약 + 차 고르기 줄 앞부분, AI 매니저
  List<Widget> _operatorTop(List<Vehicle> vehicles) => [
        ManagerCard(onDone: (d) => _setDate(d == null || d.isEmpty ? _date : d)),
        const SizedBox(height: 14),
        if (vehicles.isEmpty)
          Row(children: [DatePill(date: _date, onPicked: _setDate)]),
      ];

  List<Widget> _schedule(Plan plan) {
    final vehicles = plan.vehicles;
    if (vehicles.isEmpty) {
      return [
        if (widget.viewOnly) ..._operatorTop(const []),
        const CenterMessage(text: '이 날은 배차된 운행이 없어요'),
      ];
    }
    Vehicle? vehicle;
    for (final v in vehicles) {
      if (v.id == _selectedId) vehicle = v;
    }
    if (vehicle == null && widget.viewOnly) {
      vehicle = vehicles.first; // 보기 전용은 첫 차부터
      _selectedId = vehicle.id;
    }
    final isMine = !widget.viewOnly && _selectedId == _myVehicleId;
    final running = _sender != null;
    return [
      if (widget.viewOnly) ..._operatorTop(vehicles),
      // 차 고르기 (운영자 보기는 맨 앞에 날짜 알약)
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (widget.viewOnly) ...[
              DatePill(date: _date, onPicked: _setDate),
              const SizedBox(width: 8),
            ],
            for (final v in vehicles)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChipButton(
                  label: v.id == _myVehicleId ? '${vehicleLabel(v.id)} · 내 차' : vehicleLabel(v.id),
                  selected: v.id == _selectedId,
                  onTap: () => setState(() => _selectedId = v.id),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (vehicle == null)
        CenterMessage(text: '${vehicleLabel(_selectedId)}는 이 날 운행이 없어요')
      else ...[
        if (isMine) ...[
          StatusBanner(
            running: running,
            text: running ? '운행 중 · 보호자에게 차 위치가 보여요' : '운행 전 · 위치를 보내지 않아요',
          ),
          if (_locStatus.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Text(_locStatus, style: const TextStyle(fontSize: 13, color: AppColors.sub)),
            ),
          const SizedBox(height: 14),
        ],
        _stats(vehicle, isMine),
        if (widget.viewOnly) ...[
          const SizedBox(height: 12),
          PillButton(
            label: '${vehicleLabel(vehicle.id)} 실시간 위치 보기',
            icon: Icons.location_on_outlined,
            background: Colors.white,
            foreground: AppColors.navy,
            borderColor: AppColors.line,
            height: 52,
            fontSize: 15,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => VehicleMapScreen(vehicle: vehicle!.id)),
            ),
          ),
        ],
        if (vehicle.legs.any((l) => !plan.isLegApproved(l))) ...[
          const SizedBox(height: 12),
          NoticeLine(
            vehicle.legs.every((l) => !plan.isLegApproved(l))
                ? '운영자 승인 전이에요. 시간이 바뀔 수 있어요.'
                : '"승인 전" 표시된 운행은 시간이 바뀔 수 있어요.',
            tone: Tone.warn,
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            if (isMine)
              const Expanded(child: SectionLabel('승객을 누르면 탑승 확인'))
            else if (widget.viewOnly)
              const Expanded(child: SectionLabel('기사님이 탑승 확인하면 체크돼요'))
            else ...[
              const Tag.warn('보기 전용'),
              const Spacer(),
            ],
            if (widget.viewOnly && _repo.isServer)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextButton.icon(
                  onPressed: _refreshBoarded,
                  icon: const Icon(Icons.refresh, size: 18, color: AppColors.navy),
                  label: const Text('새로 고침', style: TextStyle(fontSize: 13, color: AppColors.navy)),
                ),
              ),
          ],
        ),
        if (!isMine && !widget.viewOnly) const SizedBox(height: 8),
        for (final leg in vehicle.legs) ...[
          LegCard(
            leg: leg,
            approved: plan.isLegApproved(leg),
            boarded: _boarded,
            onToggle: isMine ? _toggle : null,
            onRoute: widget.viewOnly
                ? null
                : () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => RouteMapScreen(leg: leg)),
                    ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    ];
  }

  /// 숫자 칸 4개: 운행 · 첫 출발 · 승객(탑승) · 동행 필요
  Widget _stats(Vehicle vehicle, bool isMine) {
    final total = vehicle.passengerCount;
    final checked = _boarded.where((k) => vehicle.legs.any((l) => k.startsWith('${l.tripId}|'))).length;
    return StatRow([
      StatBox(label: '운행', value: '${vehicle.legs.length}번'),
      StatBox(label: '첫 출발', value: formatHm(vehicle.firstDepart)),
      (isMine || widget.viewOnly)
          ? StatBox(label: '탑승 확인', value: '$checked/$total')
          : StatBox(label: '승객', value: '$total명'),
      StatBox(label: '동행 필요', value: '${vehicle.companionCount}명', highlight: vehicle.companionCount > 0),
    ]);
  }
}
