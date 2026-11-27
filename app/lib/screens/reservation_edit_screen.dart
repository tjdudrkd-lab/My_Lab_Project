import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 판독 결과 고치기.
/// LLM이 읽어내는 칸을 하나씩 나눠서 사람이 직접 고침.
/// 저장하면 고친 예약을 돌려줌 (Navigator.pop으로).
class ReservationEditScreen extends StatefulWidget {
  final Reservation reservation;

  const ReservationEditScreen({super.key, required this.reservation});

  @override
  State<ReservationEditScreen> createState() => _ReservationEditScreenState();
}

class _ReservationEditScreenState extends State<ReservationEditScreen> {
  static const _docTypes = ['예약증', '검사 안내문', '안내문', '기타'];
  static const _prepSuggestions = [
    '전날 밤 9시부터 금식',
    '신분증',
    '먹고 있는 약 목록',
    '이전 검사 결과지',
  ];

  late final TextEditingController _name;
  late final TextEditingController _department;
  final _newPrep = TextEditingController();

  DateTime? _date;
  TimeOfDay? _time;
  late String _docType;
  late final List<String> _docOptions;
  late bool _companion;
  late final List<String> _prep;
  late double _stayHours;

  @override
  void initState() {
    super.initState();
    final r = widget.reservation;
    _name = TextEditingController(text: r.patientName);
    _department = TextEditingController(text: r.department);
    _date = DateTime.tryParse(r.date);
    _time = _parseTime(r.time);
    _docType = r.docType.isEmpty ? _docTypes.first : r.docType;
    _docOptions = [
      ..._docTypes,
      if (!_docTypes.contains(_docType)) _docType,
    ];
    _companion = r.needCompanion;
    _prep = [...r.prep];
    _stayHours = r.stayHours > 0 ? r.stayHours : 2.0;
  }

  @override
  void dispose() {
    _name.dispose();
    _department.dispose();
    _newPrep.dispose();
    super.dispose();
  }

  TimeOfDay? _parseTime(String hm) {
    final parts = hm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return TimeOfDay(hour: h, minute: m);
  }

  String _two(int n) => n.toString().padLeft(2, '0');
  String _ymd(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
  String _hm(TimeOfDay t) => '${_two(t.hour)}:${_two(t.minute)}';

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2),
      helpText: '진료 날짜',
      cancelText: '취소',
      confirmText: '확인',
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? const TimeOfDay(hour: 10, minute: 0),
      helpText: '진료 시각',
      cancelText: '취소',
      confirmText: '확인',
      // 오전/오후 영어 표시 대신 24시간으로
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _time = picked);
  }

  void _addPrep(String text) {
    final t = text.trim();
    if (t.isEmpty || _prep.contains(t)) return;
    setState(() => _prep.add(t));
    _newPrep.clear();
  }

  void _save() {
    final date = _date;
    final time = _time;
    if (date == null || time == null) {
      showNote(context, '진료 날짜와 시간을 넣어 주세요.');
      return;
    }
    final edited = Reservation(
      id: widget.reservation.id,
      userId: widget.reservation.userId,
      pickupStop: widget.reservation.pickupStop,
      sedation: widget.reservation.sedation,
      status: '확정',
      patientName: _name.text.trim(),
      hospital: widget.reservation.hospital,
      department: _department.text.trim(),
      date: _ymd(date),
      time: _hm(time),
      docType: _docType,
      prep: List<String>.from(_prep),
      needCompanion: _companion,
      stayHours: _stayHours,
      // AI 판독 신뢰도는 원래 값 그대로 두고, 사람이 확인한 건 status '확정'으로 표시 (D 방식)
      confidence: widget.reservation.confidence,
    );
    Navigator.pop(context, edited);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reservation;
    return AppPage(
      top: const AppTopBar(title: '내용 고치기'),
      children: [
        if (r.needsCheck) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.yellowTint,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '판독 신뢰도 ${(r.confidence * 100).round()}%예요. 원본 서류와 비교해서 고쳐 주세요.',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 12),
        ],

        _Section(
          title: '누가',
          child: _Input(controller: _name, hint: '예: 김순자'),
        ),
        _Section(
          title: '언제',
          child: Row(
            children: [
              Expanded(
                child: _PickTile(
                  icon: Icons.calendar_today_outlined,
                  label: '날짜',
                  value: _date == null ? '고르기' : formatShortDate(_ymd(_date!)),
                  onTap: _pickDate,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PickTile(
                  icon: Icons.schedule,
                  label: '시간',
                  value: _time == null ? '고르기' : formatClock(_hm(_time!)),
                  onTap: _pickTime,
                ),
              ),
            ],
          ),
        ),
        _Section(
          title: '어디서, 무슨 진료',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.local_hospital_outlined,
                      color: AppColors.navy, size: 20),
                  const SizedBox(width: 6),
                  Text(
                    r.hospital,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _Input(controller: _department, hint: '예: 소화기내과 수면내시경'),
            ],
          ),
        ),
        _Section(
          title: '서류 종류',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in _docOptions)
                ChoiceChipButton(
                  label: t,
                  selected: t == _docType,
                  onTap: () => setState(() => _docType = t),
                ),
            ],
          ),
        ),
        _Section(
          title: '보호자 동행',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChipButton(
                label: '꼭 함께 가야 해요',
                selected: _companion,
                onTap: () => setState(() => _companion = true),
              ),
              ChoiceChipButton(
                label: '혼자 가도 돼요',
                selected: !_companion,
                onTap: () => setState(() => _companion = false),
              ),
            ],
          ),
        ),
        _Section(
          title: '챙길 것',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final p in _prep)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                  decoration: BoxDecoration(
                    color: AppColors.redTint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          p,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.red,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: AppColors.red),
                        tooltip: '빼기',
                        onPressed: () => setState(() => _prep.remove(p)),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: _Input(
                      controller: _newPrep,
                      hint: '직접 적기',
                      onSubmitted: _addPrep,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 72,
                    child: PillButton(
                      label: '추가',
                      height: 50,
                      fontSize: 15,
                      onPressed: () => _addPrep(_newPrep.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in _prepSuggestions)
                    if (!_prep.contains(s))
                      ActionChip(
                        label: Text('+ $s'),
                        onPressed: () => _addPrep(s),
                      ),
                ],
              ),
            ],
          ),
        ),
        _Section(
          title: '병원에 있는 시간',
          hint: '돌아오는 차 회차를 정할 때 써요',
          child: Row(
            children: [
              IconButton.filledTonal(
                icon: const Icon(Icons.remove),
                onPressed: _stayHours > 0.5
                    ? () => setState(() => _stayHours -= 0.5)
                    : null,
              ),
              Expanded(
                child: Text(
                  '${formatHours(_stayHours)}쯤',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w900),
                ),
              ),
              IconButton.filledTonal(
                icon: const Icon(Icons.add),
                onPressed: _stayHours < 8
                    ? () => setState(() => _stayHours += 0.5)
                    : null,
              ),
            ],
          ),
        ),
      ],
      bottom: PillButton(
        label: '고친 내용 저장',
        icon: Icons.check,
        height: 62,
        fontSize: 19,
        onPressed: _save,
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget child;

  const _Section({required this.title, this.hint, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
            ),
            if (hint != null)
              Text(hint!,
                  style: const TextStyle(fontSize: 12, color: AppColors.sub)),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}

class _Input extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onSubmitted;

  const _Input({required this.controller, required this.hint, this.onSubmitted});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onSubmitted: onSubmitted,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: AppColors.background,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

/// 눌러서 날짜·시간 고르는 칸
class _PickTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  const _PickTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.yellowTint,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: AppColors.amber),
                  const SizedBox(width: 4),
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.amber)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
