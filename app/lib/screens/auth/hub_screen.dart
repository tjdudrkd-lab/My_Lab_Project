import 'package:flutter/material.dart';
import '../../app_colors.dart';
import '../../data/api.dart';
import '../../data/push.dart';
import '../../data/reservation_repository.dart';
import '../../data/session.dart';
import '../../widgets/big_button.dart';
import '../../widgets/common.dart';
import '../../widgets/logo.dart';
import '../../widgets/logout_button.dart';
import '../../widgets/notification_bell.dart';
import '../../widgets/settings_button.dart';
import '../driver_screen.dart';
import '../elder_screen.dart';
import '../guardian_screen.dart';
import '../operator_screen.dart';
import '../reservation_history_screen.dart';
import '../ticket_screen.dart';
import 'auth_widgets.dart';
import 'guardian_link_screen.dart';
import 'link_code_screen.dart';
import 'login_screen.dart';
import 'operator_review_screen.dart';
import 'pending_screen.dart';
import 'signup_form_screen.dart';

/// 로그인 뒤 어디로 갈지: 승인된 역할이 없으면 '심사 중', 있으면 내 화면 모음
void goHome(BuildContext context) {
  final next = Session.approvedRoles.isEmpty ? const PendingScreen() : const HubScreen();
  Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => next), (_) => false);
}

Future<void> logoutAndGoLogin(BuildContext context) async {
  await Push.disableOnLogout(); // 이 휴대폰으로 오던 알림도 끔
  await Session.logout();
  if (!context.mounted) return;
  Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (_) => false);
}

/// 역할 추가 신청 버튼 이름 (내 계정에 역할을 하나 더 붙이는 것. 다른 사람 등록이 아님)
const addRoleLabel = {'elder': '나도 셔틀 타기', 'guardian': '가족 돌보기'};
const addRoleSub = {
  'elder': '만 65세 이상이면 병원 셔틀을 이용할 수 있어요',
  'guardian': '배우자·부모님의 병원 일정과 탑승 알림을 받아요',
};

/// 내 화면 모음: 승인된 역할의 화면 + 역할별 추가 기능 + 역할 추가 신청. 오른쪽 위: 알림 · 설정 · 로그아웃
class HubScreen extends StatelessWidget {
  const HubScreen({super.key});

  void _go(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  /// 내 탑승권 보기: 다가오는 예약의 탑승권. 없으면 안내
  Future<void> _openTicket(BuildContext context) async {
    try {
      final trip = await ReservationRepository().getElderToday();
      if (!context.mounted) return;
      if (trip == null) {
        showNote(context, '다가오는 병원 예약이 없어요. [병원 가는 날]에서 서류를 찍어 주세요.');
        return;
      }
      _go(context, TicketScreen(trip: trip));
    } catch (e) {
      if (context.mounted) {
        showNote(context, e is ApiException ? e.message : '탑승권을 불러오지 못했어요.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final roles = Session.approvedRoles;
    final pending = Session.roles.entries.where((e) => e.value == 'pending').map((e) => roleKo[e.key]).toList();
    // 내 계정에 역할 하나 더 붙이기 (노부부 등). 기사·운영자 계정에는 안 보임 (어르신 등록 버튼으로 오해하기 쉬워서)
    final staff = Session.roles.containsKey('driver') || Session.roles.containsKey('operator');
    final canAdd = staff
        ? const <String>[]
        : const ['elder', 'guardian']
            .where((r) => !Session.roles.containsKey(r) || Session.roles[r] == 'rejected')
            .toList();
    // 역할이 둘 이상이면 카드 묶음마다 작은 제목 (내 것 / 돌보는 가족 것 구분)
    final many = roles.length > 1;

    return AuthPage(
      showBack: false,
      children: [
        Row(children: [
          const HangeoleumLogo(),
          const Spacer(),
          // 내 역할 알림을 한곳에서 (운영자 할 일 포함)
          if (Session.loggedIn) ...[NotificationBell(roles: roles), const SizedBox(width: 8)],
          const SettingsButton(),
          // 로그아웃: 다른 화면들과 같은 자리 (오른쪽 위 맨 끝)
          const SizedBox(width: 8),
          const LogoutButton(compact: true),
        ]),
        const SizedBox(height: 28),
        Text('${Session.name} 님, 안녕하세요',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: AppColors.sub)),
        const SizedBox(height: 4),
        Text(roles.length > 1 ? '어느 화면으로 들어갈까요?' : '오늘도 한걸음',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: AppColors.ink, letterSpacing: -1)),
        const SizedBox(height: 22),
        if (roles.contains('elder')) ...[
          if (many) const _GroupTitle('내가 타는 셔틀'),
          BigButton(
            label: '병원 가는 날',
            description: '예약 서류 찍기 · 차 시간 · 진료 끝 알리기',
            icon: Icons.elderly,
            color: AppColors.navy,
            large: true,
            onTap: () => _go(context, const ElderScreen()),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '내 탑승권 보기',
            description: '차 타는 시간과 장소를 크게 봐요',
            icon: Icons.confirmation_number_outlined,
            color: AppColors.yellow,
            onTap: () => _openTicket(context),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '병원 예약 기록',
            description: '다가오는 예약과 다녀온 진료를 모아 봐요',
            icon: Icons.event_note_outlined,
            color: Colors.white,
            onTap: () => _go(context, const ReservationHistoryScreen(forGuardian: false)),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '보호자 연결',
            description: '가족에게 숫자 6개를 알려 주세요',
            icon: Icons.pin,
            color: Colors.white,
            onTap: () => _go(context, const LinkCodeScreen()),
          ),
          const SizedBox(height: 16),
        ],
        if (roles.contains('guardian')) ...[
          if (many) const _GroupTitle('돌보는 가족'),
          BigButton(
            label: '가족 일정 보기',
            description: '병원 일정과 탑승·귀가 알림을 봐요',
            icon: Icons.family_restroom,
            color: AppColors.yellow,
            large: true,
            onTap: () => _go(context, const GuardianScreen()),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '병원 예약 기록',
            description: '어르신의 다가오는 예약과 다녀온 진료를 봐요',
            icon: Icons.event_note_outlined,
            color: Colors.white,
            onTap: () => _go(context, const ReservationHistoryScreen(forGuardian: true)),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '어르신 연결하기',
            description: '어르신 화면의 숫자 6개를 입력해요',
            icon: Icons.link,
            color: Colors.white,
            onTap: () => _go(context, const GuardianLinkScreen()),
          ),
          const SizedBox(height: 16),
        ],
        if (roles.contains('driver')) ...[
          if (many) const _GroupTitle('운전'),
          BigButton(
            label: '운행 일정',
            description: '승차 순서와 승객 특이사항을 봐요',
            icon: Icons.directions_bus,
            color: AppColors.navy,
            large: true,
            onTap: () => _go(context, const DriverScreen()),
          ),
          const SizedBox(height: 16),
        ],
        if (roles.contains('operator')) ...[
          if (many) const _GroupTitle('운영'),
          BigButton(
            label: '운행 계획 승인',
            description: '운행 계획과 확인할 예약을 봐요',
            icon: Icons.fact_check,
            color: AppColors.navy,
            large: true,
            onTap: () => _go(context, const OperatorScreen()),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '운행 일정',
            description: '차마다 정류장·승객 순서와 길을 봐요 (보기 전용)',
            icon: Icons.directions_bus,
            color: Colors.white,
            onTap: () => _go(context, const DriverScreen(viewOnly: true)),
          ),
          const SizedBox(height: 12),
          BigButton(
            label: '가입 심사 · 초대 코드',
            description: '가입 신청을 승인하고 기사 초대 코드를 만들어요',
            icon: Icons.how_to_reg,
            color: Colors.white,
            onTap: () => _go(context, const OperatorReviewScreen()),
          ),
          const SizedBox(height: 16),
        ],
        if (pending.isNotEmpty) NoticeBox('${pending.join(', ')} 이용은 운영 담당자가 확인하고 있어요.'),
        if (canAdd.isNotEmpty) ...[
          const SizedBox(height: 8),
          const _GroupTitle('이런 경우라면'),
          for (final r in canAdd)
            _AddRoleCard(
              title: addRoleLabel[r]!,
              sub: addRoleSub[r]!,
              icon: r == 'elder' ? Icons.directions_bus : Icons.family_restroom,
              onTap: () => _go(context, SignupFormScreen(role: r, addRole: true)),
            ),
        ],
      ],
    );
  }
}


/// 카드 묶음 위 작은 제목 ("내가 타는 셔틀", "돌보는 가족")
class _GroupTitle extends StatelessWidget {
  final String text;

  const _GroupTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.sub)),
    );
  }
}

/// "나도 셔틀 타기 / 가족 돌보기" 작은 흰 카드 (대부분은 쓸 일이 없어서 작게)
class _AddRoleCard extends StatelessWidget {
  final String title;
  final String sub;
  final IconData icon;
  final VoidCallback onTap;

  const _AddRoleCard({required this.title, required this.sub, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: AppColors.line, width: 1.5),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(color: AppColors.navyTint, shape: BoxShape.circle),
                  child: Icon(icon, color: AppColors.navy, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
                      const SizedBox(height: 2),
                      Text(sub, style: const TextStyle(fontSize: 13, color: AppColors.sub, height: 1.35)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.navy),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
