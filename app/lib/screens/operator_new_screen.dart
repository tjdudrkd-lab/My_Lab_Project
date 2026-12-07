import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/reservation_repository.dart';
import '../data/stops.dart';
import '../models/reservation.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/uploaded_photo.dart';

/// 운영자: 새로 접수된 예약 (어르신·보호자가 사진·글자로 올린 것).
/// 잘 읽힌 예약은 이미 '확정'이라 따로 확정할 필요 없어요. 사진과 읽은 내용을 보고 [확인했어요]만 누르면 목록에서 빠짐.
/// '확인 필요' 예약은 [확인 필요] 탭에서 확정·수정·취소.
/// 운영자 할 일 알림 "새로 접수된 예약 n건"을 누르면 열림.
class OperatorNewScreen extends StatefulWidget {
  const OperatorNewScreen({super.key});

  @override
  State<OperatorNewScreen> createState() => _OperatorNewScreenState();
}

class _OperatorNewScreenState extends State<OperatorNewScreen> {
  final _repo = ReservationRepository();
  late Future<List<Reservation>> _items = _repo.getNewReservations();
  final _busy = <String>{};

  Future<void> _seen(Reservation r) async {
    setState(() => _busy.add(r.id));
    try {
      await _repo.markSeen(r);
      if (!mounted) return;
      setState(() => _items = _repo.getNewReservations());
    } catch (e) {
      if (mounted) showNote(context, '저장하지 못했어요. 다시 눌러 주세요.');
    } finally {
      if (mounted) setState(() => _busy.remove(r.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Reservation>>(
      future: _items,
      builder: (context, snap) {
        final top = const AppTopBar(title: '새로 접수된 예약');
        if (snap.connectionState != ConnectionState.done) {
          return AppPage(top: top, children: const [CenterMessage()]);
        }
        if (snap.hasError) {
          return AppPage(top: top, children: const [CenterMessage(text: '목록을 불러오지 못했어요. 잠시 뒤 다시 열어 주세요.')]);
        }
        final items = snap.data ?? const <Reservation>[];
        if (items.isEmpty) {
          return AppPage(top: top, children: const [CenterMessage(text: '새로 접수된 예약을 모두 확인했어요')]);
        }
        return AppPage(
          top: top,
          children: [
            const Text('잘 읽힌 예약은 이미 확정돼 배차에 들어가요. 사진과 읽은 내용이 맞는지만 확인해 주세요.',
                style: TextStyle(fontSize: 14, color: AppColors.sub, height: 1.5)),
            const SizedBox(height: 12),
            for (final r in items) ...[
              _NewCard(r: r, busy: _busy.contains(r.id), onSeen: () => _seen(r)),
              const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }
}

class _NewCard extends StatelessWidget {
  final Reservation r;
  final bool busy;
  final VoidCallback onSeen;

  const _NewCard({required this.r, required this.busy, required this.onSeen});

  @override
  Widget build(BuildContext context) {
    final check = r.status == '확인 필요';
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r.patientName.isNotEmpty ? '${r.patientName} 어르신' : '예약 ${r.docType}',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              if (check) const Tag.danger('확인 필요') else const Tag.done('확정'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              r.date.isEmpty ? '날짜를 못 읽었어요' : '${formatShortDate(r.date)} ${formatHm(r.time)}',
              if (r.hospital.isNotEmpty) r.hospital,
              if (r.pickupStop.isNotEmpty) placeArea(stopName(r.pickupStop)),
            ].join(' · '),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          if (r.needCompanion || r.prep.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              [if (r.needCompanion) '보호자 동행 필요', if (r.prep.isNotEmpty) '준비: ${r.prep.join(', ')}'].join(' · '),
              style: const TextStyle(fontSize: 13, color: AppColors.sub),
            ),
          ],
          if (r.photoUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            UploadedPhoto(path: r.photoUrl),
          ],
          if (check) ...[
            const SizedBox(height: 10),
            NoticeLine(
              '확인할 점: ${r.checkReasons.isEmpty ? '판독이 애매해요' : r.checkReasons.join(', ')}\n[확인 필요] 탭에서 확정하거나 고쳐 주세요.',
              tone: Tone.warn,
            ),
          ],
          const SizedBox(height: 12),
          PillButton(
            label: busy ? '저장 중' : '확인했어요',
            height: 46,
            fontSize: 15,
            onPressed: busy ? null : onSeen,
          ),
        ],
      ),
    );
  }
}
