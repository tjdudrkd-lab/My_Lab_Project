import 'package:flutter/material.dart';

import '../app_colors.dart';
import '../data/api.dart';
import 'open_link.dart';

/// 어르신이 올린 예약증 사진 (운영자 확인 카드·새 접수·접수 목록). 누르면 새 탭에서 크게.
/// path: 서버가 준 1시간짜리 서명 주소 "/photos/r…?exp=…&sig=…".
/// 사진은 예약을 취소하거나 진료일이 지나면(늦어도 14일 뒤) 서버가 지워요.
class UploadedPhoto extends StatelessWidget {
  final String path;
  final double height;

  const UploadedPhoto({super.key, required this.path, this.height = 180});

  String get url => '${Api.baseUrl}$path';

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => openLink(context, url),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            Icon(Icons.photo_outlined, size: 18, color: AppColors.navy),
            SizedBox(width: 6),
            Expanded(
              child: Text('어르신이 올린 사진 · 눌러서 크게 보기',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy)),
            ),
          ]),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.network(
              url,
              height: height,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                height: 56,
                alignment: Alignment.center,
                color: AppColors.background,
                child: const Text('사진을 불러오지 못했어요 · 눌러서 열기',
                    style: TextStyle(fontSize: 13, color: AppColors.sub)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
