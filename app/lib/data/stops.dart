/// 탑승 거점·노선·차량 이름과 좌표 (B의 dispatch/data/stops.json, hospitals.json, config.json 기준).
/// 서버와 이름이 같아야 하니까 바꿀 때는 B 파일과 같이 바꾸기.
/// 좌표는 각 행정복지센터 (B가 카카오 장소 검색으로 확인, 2026-11). stops.json 이 바뀌면 여기 숫자도 같이 바꿈

class StopInfo {
  final String id; // "S1"
  final String name; // "문막읍 행정복지센터 앞"
  final String route; // "R1"
  final double lat;
  final double lng;

  const StopInfo(this.id, this.name, this.route, this.lat, this.lng);
}

const routeNames = {
  'R1': '서부 (부론·문막·흥업)',
  'R2': '남부 (신림·귀래)',
  'R3': '북부 (소초·호저)',
};

/// 7개 마을 거점
const stops = [
  StopInfo('S1', '문막읍 행정복지센터 앞', 'R1', 37.312627, 127.817203),
  StopInfo('S2', '부론면 행정복지센터 앞', 'R1', 37.207602, 127.750494),
  StopInfo('S3', '귀래면 행정복지센터 앞', 'R2', 37.169765, 127.884668),
  StopInfo('S4', '신림면 행정복지센터 앞', 'R2', 37.230691, 128.079482),
  StopInfo('S5', '소초면 행정복지센터 앞', 'R3', 37.417963, 128.002389),
  StopInfo('S6', '호저면 행정복지센터 앞', 'R3', 37.411034, 127.925707),
  StopInfo('S7', '흥업면 행정복지센터 앞', 'R1', 37.30255, 127.921181),
];

/// 병원 (승하차는 정문 앞. 실제 승하차 위치가 정해지면 B가 바꿈)
const hospital = StopInfo('WJSV', '원주세브란스기독병원', '', 37.348462, 127.945172);

/// 차량: 정규 V1~V3 + 예비1 (B planner.py 이름 그대로)
const regularVehicles = ['V1', 'V2', 'V3'];
const spareVehicles = ['예비1'];

/// "S2" → 거점 정보. 모르는 id면 null
StopInfo? stopInfo(String id) {
  for (final s in stops) {
    if (s.id == id) return s;
  }
  return null;
}

/// "S2" → "부론면 행정복지센터 앞". 모르는 id면 그대로
String stopName(String id) => stopInfo(id)?.name ?? id;
