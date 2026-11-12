const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// "2026-11-20" → "11월 20일 금요일"
String formatDate(String ymd) {
  final d = DateTime.tryParse(ymd);
  if (d == null) return ymd;
  return '${d.month}월 ${d.day}일 ${_weekdays[d.weekday - 1]}요일';
}

/// "2026-11-20" → "11월 20일 (금)"
String formatShortDate(String ymd) {
  final d = DateTime.tryParse(ymd);
  if (d == null) return ymd;
  return '${d.month}월 ${d.day}일 (${_weekdays[d.weekday - 1]})';
}

/// "14:30" → "오후 2시 30분"
String formatTime(String hm) {
  final parts = hm.split(':');
  if (parts.length != 2) return hm;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null) return hm;
  final ampm = h < 12 ? '오전' : '오후';
  final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
  return m == 0 ? '$ampm ${h12}시' : '$ampm ${h12}시 ${m}분';
}

/// 2.5 → "2시간 30분"
String formatHours(double hours) {
  final total = (hours * 60).round();
  final h = total ~/ 60;
  final m = total % 60;
  if (h == 0) return '${m}분';
  return m == 0 ? '${h}시간' : '${h}시간 ${m}분';
}
