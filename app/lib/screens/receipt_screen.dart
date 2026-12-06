import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../models/receipt_result.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// 어르신: 진료 끝 · 영수증 (DESIGN_v2 4-3). 화면은 고르기만 하고 돌려줌
/// → 'camera' / 'gallery' / 'text'(영수증 글자를 직접 입력). 사진 고르기·보내기는 어르신 화면이 그대로 함
class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      top: const AppTopBar(title: ''),
      children: [
        const Text('진료 끝났어요',
            style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: -1)),
        const SizedBox(height: 6),
        const Text('병원비 영수증을 보내 주세요.\n돌아오는 차를 바로 찾아 드려요.',
            style: TextStyle(fontSize: 18, height: 1.45, color: AppColors.sub)),
        const SizedBox(height: 20),
        // 지금 할 일 (네이비 카드)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: AppColors.navy, borderRadius: BorderRadius.circular(28)),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tag(text: '지금 할 일', background: AppColors.yellow, foreground: AppColors.ink),
              SizedBox(height: 12),
              Text('수납창구에서 받은\n영수증을 찍어 주세요',
                  style: TextStyle(
                      fontSize: 26, height: 1.3, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -0.5)),
              SizedBox(height: 10),
              Text('약국에서 약을 받은 뒤 찍어도 돼요',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.paleBlue)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const SoftCard(
          child: Row(
            children: [
              IconDot(icon: Icons.receipt_long_outlined, tone: Tone.warn),
              SizedBox(width: 14),
              Expanded(
                child: Text('진료비 영수증 한 장이면 돼요',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ],
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PillButton(
            label: '영수증 찍기',
            icon: Icons.photo_camera_outlined,
            iconColor: AppColors.yellow,
            background: AppColors.night,
            foreground: Colors.white,
            height: 84,
            fontSize: 23,
            onPressed: () => Navigator.pop(context, 'camera'),
          ),
          const SizedBox(height: 10),
          PillButton(
            label: '앨범에서 고르기',
            background: Colors.white,
            foreground: AppColors.ink,
            borderColor: AppColors.line,
            height: 64,
            fontSize: 19,
            onPressed: () => Navigator.pop(context, 'gallery'),
          ),
          // 사진이 어려우면 영수증 글자를 직접 입력
          TextButton(
            onPressed: () => Navigator.pop(context, 'text'),
            child: const Text('글자로 입력하기',
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    decoration: TextDecoration.underline)),
          ),
        ],
      ),
    );
  }
}

/// 어르신: 귀가 차 확정 (DESIGN_v2 4-4). 영수증을 보낸 결과
class ReceiptResultScreen extends StatelessWidget {
  final ReceiptResult result;

  const ReceiptResultScreen({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final r = result;
    final noShuttle = r.ok && r.returnStatus == '대체 수단 필요';
    return AppPage(
      top: const AppTopBar(title: ''),
      children: [
        const SizedBox(height: 8),
        Center(
          child: Column(
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(color: AppColors.navy, shape: BoxShape.circle),
                child: const Icon(Icons.check_rounded, size: 42, color: AppColors.yellow),
              ),
              const SizedBox(height: 14),
              const Text('수고하셨어요', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: -1)),
            ],
          ),
        ),
        const SizedBox(height: 22),
        if (!r.ok)
          NoticeLine(
            [
              '진료 기록을 찾지 못했어요. 운영센터에서 확인할게요.',
              // 테스트할 때 원인을 알 수 있게 서버가 준 이유를 같이 보여줌
              if (r.issues.isNotEmpty) '(확인할 점: ${r.issues.join(', ')})',
            ].join('\n'),
            tone: Tone.danger,
            fontSize: 18,
          )
        else if (noShuttle)
          const NoticeLine('오늘 셔틀 운행이 끝났어요. 운영센터에서 바로 연락드릴게요.', tone: Tone.danger, fontSize: 18)
        else if (r.returnDepart.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(color: AppColors.yellow, borderRadius: BorderRadius.circular(28)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('돌아오는 차', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    formatClock(r.returnDepart),
                    style: const TextStyle(fontSize: 64, height: 1.15, fontWeight: FontWeight.w900, letterSpacing: -3),
                  ),
                ),
                const Text('병원 정문 앞에서 출발해요', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ],
            ),
          )
        else
          const NoticeLine('받았어요. 돌아오는 차 시간은 곧 알려 드려요.', tone: Tone.info, fontSize: 18),
        if (r.nextDate.isNotEmpty) ...[
          const SizedBox(height: 14),
          SoftCard(
            child: Row(
              children: [
                const IconDot(icon: Icons.schedule, tone: Tone.info),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('다음 병원 예약도 넣어 두었어요', style: TextStyle(fontSize: 15, color: AppColors.sub)),
                      const SizedBox(height: 2),
                      Text('${formatShortDate(r.nextDate)} ${formatClock(r.nextTime)}',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
      bottom: PillButton(
        label: '확인',
        height: 84,
        fontSize: 23,
        onPressed: () => Navigator.pop(context),
      ),
    );
  }
}
