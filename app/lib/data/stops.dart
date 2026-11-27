/// 탑승 거점·노선·차량 이름 (B의 dispatch/data/stops.json, config.json 기준).
/// 서버와 이름이 같아야 하니까 바꿀 때는 B 파일과 같이 바꾸기.

class StopInfo {
  final String id; // "S1"
  final String name; // "문막읍 행정복지센터 앞"
  final String route; // "R1"

  const StopInfo(this.id, this.name, this.route);
}

const routeNames = {
  'R1': '서부 (부론·문막·흥업)',
  'R2': '남부 (신림·귀래)',
  'R3': '북부 (소초·호저)',
};

/// 7개 마을 거점. 흥업면(S7)은 B가 깃허브에 올리면 id 확인할 것
const stops = [
  StopInfo('S1', '문막읍 행정복지센터 앞', 'R1'),
  StopInfo('S2', '부론면 행정복지센터 앞', 'R1'),
  StopInfo('S3', '귀래면 행정복지센터 앞', 'R2'),
  StopInfo('S4', '신림면 행정복지센터 앞', 'R2'),
  StopInfo('S5', '소초면 행정복지센터 앞', 'R3'),
  StopInfo('S6', '호저면 행정복지센터 앞', 'R3'),
  StopInfo('S7', '흥업면 행정복지센터 앞', 'R1'),
];

/// 차량: 정규 V1~V3 + 예비1 (B planner.py 이름 그대로)
const regularVehicles = ['V1', 'V2', 'V3'];
const spareVehicles = ['예비1'];

/// "S2" → "부론면 행정복지센터 앞". 모르는 id면 그대로
String stopName(String id) {
  for (final s in stops) {
    if (s.id == id) return s.name;
  }
  return id;
}
