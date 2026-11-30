/// 서버의 카카오 지도 페이지(/map)를 앱 화면 안에 띄우는 칸.
/// Chrome(웹)은 iframe, 휴대폰(안드로이드·아이폰)은 웹뷰로 보여 줌.
export 'map_view_stub.dart'
    if (dart.library.js_interop) 'map_view_web.dart'
    if (dart.library.io) 'map_view_mobile.dart';
