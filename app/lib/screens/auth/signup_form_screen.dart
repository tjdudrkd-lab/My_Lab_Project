import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/api.dart';
import '../../data/auth_repository.dart';
import '../../data/session.dart';
import 'auth_widgets.dart';
import 'hub_screen.dart';

/// 역할별 가입 신청서 (addRole=true 이면 로그인한 사람의 역할 추가 신청)
class SignupFormScreen extends StatefulWidget {
  final String role; // elder / guardian / driver / operator
  final bool addRole;

  const SignupFormScreen({super.key, required this.role, this.addRole = false});

  @override
  State<SignupFormScreen> createState() => _SignupFormScreenState();
}

class _SignupFormScreenState extends State<SignupFormScreen> {
  final _repo = AuthRepository();
  final _name = TextEditingController();
  final _birth = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  final _invite = TextEditingController();

  Map<String, String> _stops = {};
  String? _stop;
  String? _relation;
  String? _vehicle;
  bool _proxy = false;
  bool _agreePrivacy = false;
  bool _agreeRides = false;
  bool _agreeLocation = false; // 기사: 운행 중 차량 위치
  bool _busy = false;
  bool _showPassword = false; // 첫 비밀번호 칸 눈 아이콘: 입력한 글자 보기/가리기

  String get _role => widget.role;
  bool get _isElder => _role == 'elder';

  @override
  void initState() {
    super.initState();
    if (_isElder) _loadStops();
  }

  @override
  void dispose() {
    for (final c in [_name, _birth, _phone, _password, _password2, _invite]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadStops() async {
    try {
      final list = await _repo.stops();
      if (!mounted) return;
      setState(() => _stops = {for (final s in list) s['id'] as String: s['name'] as String});
    } catch (_) {
      if (mounted) showMessage(context, '탑승 장소 목록을 못 불러왔어요. 백엔드가 켜져 있는지 확인해 주세요');
    }
  }

  /// 생년월일 칸 아래 안내 (만 나이 계산)
  String? get _ageHelper {
    final age = ageFrom(_birth.text);
    if (age == null) return '예: 19520314 (- 없이 숫자 8자리)';
    if (_isElder) return age >= 65 ? '만 $age세 · 어르신으로 가입할 수 있어요' : '만 $age세 · 어르신 이용은 만 65세 이상부터예요';
    return '만 $age세';
  }

  String? _checkInput() {
    if (!widget.addRole) {
      if (_name.text.trim().isEmpty) return '이름을 입력해 주세요';
      if (ageFrom(_birth.text) == null) return '생년월일을 19520314 처럼 숫자 8자리로 입력해 주세요';
      if (_phone.text.trim().isEmpty) return '휴대폰 번호를 입력해 주세요';
      if (_password.text != _password2.text) return '비밀번호 두 칸이 서로 달라요';
      if (!_agreePrivacy) return '개인정보 수집·이용에 동의해 주세요';
    }
    if (_isElder && _stop == null) return '셔틀 타실 곳을 골라 주세요';
    if (_isElder && !_agreeRides) return '승하차 기록 수집에 동의해 주세요';
    if (_role == 'guardian' && _relation == null) return '어르신과의 관계를 골라 주세요';
    if ((_role == 'driver' || _role == 'operator') && _invite.text.trim().isEmpty) return '초대 코드를 입력해 주세요';
    if (_role == 'driver' && !_agreeLocation) return '운행 중 차량 위치 수집에 동의해 주세요';
    return null;
  }

  Map<String, dynamic> get _roleFields => {
        'pickup_stop': _stop,
        'relation': _relation,
        'invite_code': _invite.text.trim().isEmpty ? null : _invite.text.trim(),
        'vehicle': _vehicle,
        if (_role == 'driver') 'location_consent': _agreeLocation,
      };

  Future<void> _submit() async {
    final problem = _checkInput();
    if (problem != null) {
      showMessage(context, problem);
      return;
    }
    setState(() => _busy = true);
    try {
      Map<String, dynamic> res;
      if (widget.addRole) {
        res = await _repo.addRole({'role': _role, ..._roleFields});
        await Session.refresh();
      } else {
        res = await _repo.signup({
          'role': _role,
          'name': _name.text.trim(),
          'phone': _phone.text.trim(),
          'password': _password.text,
          'birth_date': _birth.text.trim(),
          'proxy': _proxy,
          ..._roleFields,
        });
        await Session.login(_phone.text.trim(), _password.text); // 가입하면 바로 로그인
      }
      if (!mounted) return;
      final notices = (res['notices'] as List?) ?? [];
      showMessage(context, notices.isNotEmpty ? notices.first.toString() : '신청됐어요. 운영 담당자가 확인하면 이용할 수 있어요');
      goHome(context);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, '서버에 연결할 수 없어요. 백엔드가 켜져 있는지 확인해 주세요');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _check(String text, bool value, ValueChanged<bool> onChanged) {
    return AuthCheck(text: text, value: value, onChanged: (v) => setState(() => onChanged(v)));
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.addRole ? (addRoleLabel[_role] ?? '${roleKo[_role]} 이용 신청') : '${roleKo[_role]} 가입';
    final docNotice = {
      'elder': '신분증(또는 주민등록등본)은 읍면사무소·복지관에서 담당자가 직접 확인해요. 사진으로 올리지 않아도 돼요.',
      'guardian': '가족관계증명서(요양보호사는 재직 확인서)는 복지관에서 담당자가 직접 확인해요.',
      'driver': '운전면허증은 운영 담당자가 직접 확인해요.',
      'operator': '운영자는 어르신 정보를 볼 수 있어서, 기존 운영자가 확인한 뒤 사용할 수 있어요.',
    }[_role]!;

    return AuthPage(
      title: title,
      children: [
        const Text('아래 칸을 채워 주세요',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.sub)),
        const SizedBox(height: 16),
        if (!widget.addRole) ...[
          LabeledField(label: '이름', controller: _name, hint: '홍길동'),
          LabeledField(
            label: '생년월일',
            controller: _birth,
            hint: '19520314',
            helper: _ageHelper,
            digits: 8,
            onChanged: (_) => setState(() {}),
          ),
          if (_role == 'guardian' && (ageFrom(_birth.text) ?? 0) >= 65)
            const NoticeBox('만 65세 이상이시네요. 셔틀을 직접 타시려면 가입한 뒤 [나도 셔틀 타기]도 할 수 있어요.'),
          LabeledField(
            label: '휴대폰 번호 (로그인 아이디)',
            controller: _phone,
            hint: '01012345678',
            helper: '예: 01012345678 (- 없이 숫자만)',
            digits: 11,
          ),
          LabeledField(
            label: _isElder ? '비밀번호 (숫자 6자리)' : '비밀번호 (8자 이상)',
            controller: _password,
            obscure: !_showPassword,
            keyboard: _isElder ? TextInputType.number : null,
            digits: _isElder ? 6 : null,
            suffix: IconButton(
              tooltip: _showPassword ? '비밀번호 가리기' : '비밀번호 보기',
              icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility, color: AppColors.sub),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          ),
          LabeledField(
            label: '비밀번호 한 번 더',
            controller: _password2,
            obscure: true,
            keyboard: _isElder ? TextInputType.number : null,
            digits: _isElder ? 6 : null,
          ),
        ],
        if (_isElder) ...[
          LabeledDropdown(
            label: '셔틀 타실 곳',
            value: _stop,
            hint: _stops.isEmpty ? '불러오는 중…' : '골라 주세요',
            options: _stops,
            onChanged: (v) => setState(() => _stop = v),
          ),
          if (!widget.addRole) _check('가족이 대신 신청하고 있어요', _proxy, (v) => _proxy = v),
        ],
        if (_role == 'guardian')
          LabeledDropdown(
            label: '어르신과의 관계',
            value: _relation,
            hint: '골라 주세요',
            options: {for (final r in relations) r: r},
            onChanged: (v) => setState(() => _relation = v),
          ),
        if (_role == 'driver' || _role == 'operator')
          LabeledField(label: '초대 코드', controller: _invite, hint: 'HG-XXXX-XX', helper: '운영 담당자에게 받은 코드'),
        if (_role == 'driver')
          LabeledDropdown(
            label: '운행 차량 (선택)',
            value: _vehicle,
            hint: '모르면 비워 두세요',
            options: {for (final v in vehicles) v: '${v.substring(1)}호차'},
            onChanged: (v) => setState(() => _vehicle = v),
          ),
        const SizedBox(height: 4),
        NoticeBox(docNotice),
        if (!widget.addRole) _check('(필수) 개인정보 수집·이용에 동의해요', _agreePrivacy, (v) => _agreePrivacy = v),
        if (_isElder) _check('(필수) 셔틀 승하차 기록 수집에 동의해요', _agreeRides, (v) => _agreeRides = v),
        if (_role == 'driver') ...[
          const NoticeBox('운행 중에만 차량 위치를 모아요. 가장 최근 위치 1개만 두고, 운행이 끝나면 지워요. '
              '이 위치는 그 차에 타고 있는 어르신의 보호자만 볼 수 있어요.'),
          _check('(필수) 운행 중 차량 위치 수집에 동의해요', _agreeLocation, (v) => _agreeLocation = v),
        ],
        const SizedBox(height: 16),
        WideButton(label: widget.addRole ? '신청하기' : '가입 신청하기', busy: _busy, onPressed: _submit),
      ],
    );
  }
}
