const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// "14:30" → (14, 30). 형식이 다르면 null
(int, int)? _parseHm(String hm) {
  final parts = hm.split(':');
  if (parts.length != 2) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null) return null;
  return (h, m);
}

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

/// "09:00" → "9:00" (시안의 큰 숫자용). "10:30~"처럼 다른 형식은 그대로
String formatHm(String hm) {
  final p = _parseHm(hm);
  if (p == null) return hm;
  final (h, m) = p;
  return '$h:${m.toString().padLeft(2, '0')}';
}

/// "14:00" → "오후 2:00"
String formatClock(String hm) {
  final p = _parseHm(hm);
  if (p == null) return hm;
  final (h, m) = p;
  final ampm = h < 12 ? '오전' : '오후';
  final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
  return '$ampm $h12:${m.toString().padLeft(2, '0')}';
}

/// "14:30" → "오후 2시 30분" (문장 안에서 읽기 쉬운 형태)
String formatTime(String hm) {
  final p = _parseHm(hm);
  if (p == null) return hm;
  final (h, m) = p;
  final ampm = h < 12 ? '오전' : '오후';
  final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
  return m == 0 ? '$ampm $h12시' : '$ampm $h12시 $m분';
}

/// 2.5 → "2시간 30분"
String formatHours(double hours) {
  final total = (hours * 60).round();
  final h = total ~/ 60;
  final m = total % 60;
  if (h == 0) return '$m분';
  return m == 0 ? '$h시간' : '$h시간 $m분';
}

/// 받침에 맞는 조사. josa('예약증', '을', '를') → '을'
String josa(String word, String withBatchim, String withoutBatchim) {
  if (word.isEmpty) return withoutBatchim;
  final code = word.codeUnitAt(word.length - 1);
  if (code < 0xAC00 || code > 0xD7A3) return withoutBatchim;
  return (code - 0xAC00) % 28 == 0 ? withoutBatchim : withBatchim;
}

/// "부론면 마을회관" → "마을회관" (짧게 부를 때)
String shortPlace(String place) {
  final parts = place.trim().split(' ');
  return parts.isEmpty ? place : parts.last;
}

/// 차량 id → 화면 이름. "V1" → "1호차", "예비1" → "예비 1호차"
String vehicleLabel(String id) {
  if (id.startsWith('V')) return '${id.substring(1)}호차';
  if (id.startsWith('예비')) return '예비 ${id.substring(2)}호차';
  return id;
}

/// "부론면 행정복지센터 앞" → "부론면" (짧게 부를 때)
String placeArea(String place) {
  final parts = place.trim().split(' ');
  return parts.isEmpty ? place : parts.first;
}

/// 오늘부터 그 날짜까지 며칠 남았는지 (오늘 0, 내일 1, 지난 날은 음수)
int daysUntil(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return 0;
  final now = DateTime.now();
  return DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
}

/// "D-3" / "오늘" / "내일"
String dDay(String date) {
  final n = daysUntil(date);
  if (n == 0) return '오늘';
  if (n == 1) return '내일';
  return n > 0 ? 'D-$n' : '지난 일정';
}

/// DateTime → "2026-11-20"
String ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "2026-11-20" + "10:30" → DateTime (형식이 다르면 null)
DateTime? dateTimeOf(String date, String hm) {
  final d = DateTime.tryParse(date);
  final p = _parseHm(hm);
  if (d == null || p == null) return null;
  final (h, m) = p;
  return DateTime(d.year, d.month, d.day, h, m);
}

/// 예약 날짜를 부르는 말: "오늘은" / "내일은" / "11월 20일 (금)은"
String dayLabel(String date) {
  final d = DateTime.tryParse(date);
  if (d == null) return '';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  if (diff == 0) return '오늘은';
  if (diff == 1) return '내일은';
  return '${formatShortDate(date)}은';
}


/// 한글 문장이 줄바꿈될 때 낱말 중간("행정복지센\n터")이 아니라 띄어쓰기에서만 넘어가게 함.
/// 낱말 안 글자 사이에 보이지 않는 '붙임 글자'(U+2060)를 넣는 방법
String keepWords(String text) => text
    .split(' ')
    .map((w) => w.runes.map(String.fromCharCode).join('\u2060'))
    .join(' ');
