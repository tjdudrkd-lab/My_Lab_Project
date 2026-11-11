import 'package:flutter/material.dart';
import '../app_colors.dart';
import '../models/reservation.dart';
import '../utils/format.dart';

/// 판독 결과를 어르신이 큰 글씨로 확인하는 화면
class ElderResultScreen extends StatelessWidget {
  final Reservation reservation;

  const ElderResultScreen({super.key, required this.reservation});

  void _notReady(BuildContext context, String what) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$what 기능은 준비 중이에요',
            style: const TextStyle(fontSize: 18)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = reservation;
    return Scaffold(
      appBar: AppBar(
        title: const Text('이렇게 읽었어요', style: TextStyle(fontSize: 24)),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              if (r.needsCheck) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.noticeBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.busAmber),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline,
                          color: AppColors.busAmber, size: 30),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '잘 안 보이는 글자가 있어요. 직원이 한 번 더 확인할게요.',
                          style: TextStyle(fontSize: 20, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // 병원·날짜·시간: 가장 중요한 정보라 제일 크게
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.pine, width: 2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.hospital,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      formatDate(r.date),
                      style:
                          const TextStyle(fontSize: 26, color: AppColors.ink),
                    ),
                    Text(
                      formatTime(r.time),
                      style: const TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        color: AppColors.pine,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      r.docType,
                      style:
                          const TextStyle(fontSize: 18, color: AppColors.slate),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              if (r.needCompanion)
                const _InfoRow(icon: Icons.people, text: '보호자와 함께 가야 해요'),
              if (r.stayHours > 0)
                _InfoRow(
                  icon: Icons.schedule,
                  text: '병원에 ${formatHours(r.stayHours)}쯤 있어요',
                ),
              if (r.prep.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text(
                  '준비할 것',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (final p in r.prep)
                  _InfoRow(icon: Icons.check_circle_outline, text: p),
              ],
              const SizedBox(height: 24),

              // A가 만드는 탑승권 PDF·음성 안내가 들어갈 자리
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(60),
                        textStyle: const TextStyle(fontSize: 18),
                      ),
                      icon: const Icon(Icons.confirmation_number),
                      label: const Text('탑승권 보기'),
                      onPressed: () => _notReady(context, '탑승권'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(60),
                        textStyle: const TextStyle(fontSize: 18),
                      ),
                      icon: const Icon(Icons.volume_up),
                      label: const Text('소리로 듣기'),
                      onPressed: () => _notReady(context, '소리 안내'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 32),

              SizedBox(
                height: 72,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.pine,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: () {
                    // 나중에: 여기서 D 백엔드로 예약 확정 보내기
                    final messenger = ScaffoldMessenger.of(context);
                    Navigator.pop(context);
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('예약을 보냈어요',
                            style: TextStyle(fontSize: 18)),
                      ),
                    );
                  },
                  child: const Text('네, 맞아요', style: TextStyle(fontSize: 26)),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 60,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('아니에요, 다시 할게요',
                      style: TextStyle(fontSize: 20)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 30, color: AppColors.pine),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 22, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
