# 한걸음 디자인 명세서 (AI 적용용)

> 이 파일은 Claude Code 같은 AI 코딩 도구가 읽고 Flutter 앱(`app/lib/`)에 디자인을 적용하도록 만든 명세입니다.
> 최종 시안: "한걸음 최종 시안 · 네이비 & 옐로" 5장 (시작 / 어르신 홈 / 판독 결과 / 탑승권 / 보호자).
> 참고용 원본 시안 HTML은 같은 묶음의 `reference/` 폴더에 있습니다 (390×844 휴대폰 화면 기준).
>
> **적용 상태 (2026-11-28):** 1장 색과 3장의 "현재 코드와 다른 점"은 `design/navy-yellow` 브랜치에서 코드에 반영했습니다.
> `TimelineRow`에 `dotSize`, `lineWidth`, `timeFontSize`, `timeWidth` 옵션이 생겼습니다 (어르신 홈은 22 / 5 / 19 / 60).
> 글꼴(1-2)은 패키지 추가가 필요해 아직 적용하지 않았습니다.

---

## 0. AI에게 주는 작업 규칙 (먼저 읽기)

1. **바꾸는 것은 "보이는 모양"만.** 색, 글자 크기·굵기, 여백, 모서리, 버튼 높이만 바꾼다.
   서버 호출(`lib/data/`), 모델(`lib/models/`), 화면 이동, 상태 관리, 문구의 뜻은 바꾸지 않는다.
2. **색은 반드시 `AppColors`를 통해서만** 쓴다. 화면 파일에 `Color(0xFF…)`를 새로 쓰지 않는다.
   `AppColors`의 **이름은 그대로 두고 값만** 1장의 표대로 바꾼다 (로그인·가입 화면이 옛 이름 `pine`, `slate` 등을 씀).
3. 이미 있는 공용 위젯을 쓴다: `AppPage`, `AppTopBar`, `PillButton`, `SoftCard`, `Tag`, `TimelineRow`, `HangeoleumLogo`, `CircleButton`.
   새 위젯이 필요하면 `lib/widgets/`에 만든다.
4. **어르신이 보는 화면**(시작, 어르신 홈, 판독 결과, 탑승권)은 2장의 "어르신 화면 규칙"을 지킨다.
5. 화면별로 한 파일씩 고치고, 고칠 때마다 `flutter analyze`가 깨끗한지 확인한다.
6. 테스트용 기능(글자로 입력, 영수증 글자 넣기 등)은 지우지 말고 눈에 덜 띄게만 둔다.

---

## 1. 디자인 토큰

### 1-1. 색 (`lib/app_colors.dart`)

| 이름 | 값 | 쓰는 곳 |
|---|---|---|
| `background` | `#F1F4F9` | 화면 바탕 |
| `navy` | `#0B3D91` | 주색. 어르신 카드, "지금 할 일" 카드, 탑승권 바탕, 확인 버튼, 큰 시간 숫자 |
| `navySoft` | `#1E4FA8` | 파란 카드·배경 위 장식 원 |
| `navyTint` | `#E3EAF6` | 흰 카드 안 아이콘 동그라미 배경 |
| `night` | `#0B1F3A` | 가장 진한 버튼 (서류 찍기, 소리로 들려주세요, 기사님께 전화) |
| `yellow` | `#FFC800` | 보조색. 보호자 카드, 탑승권 머리, 날짜·시간 강조 줄, "집 도착" 칸, "소리로 듣기" 버튼 |
| `yellowTint` | `#FFF4CC` | 노란 안내 한 줄 배경 |
| `amber` | `#8A5D00` | 노란 연한 배경 위 아이콘·글자 (대비 확보용으로 기존보다 어둡게) |
| `red` | `#B3261E` | 금식, "진료 중" 같은 꼭 지켜야 할 것 |
| `redTint` | `#FCE8E6` | 빨간 아이콘 동그라미 배경 |
| `ink` | `#0B1F3A` | 본문 글자 |
| `sub` | `#4A5568` | 보조 글자 |
| `faint` | `#A9B6C8` | 아직 안 된 단계의 점 |
| `line` | `#D5DDE8` | 구분선, 흰 카드 테두리 |

**글자색 짝 규칙 (대비 4.5:1 이상)**
- `navy`, `night` 위 → 흰색(`Colors.white`) 또는 `yellow`
- `yellow` 위 → `ink` (흰 글자 금지)
- `background`, 흰색 위 → `ink`, `sub`, `navy`, `red`

```dart
import 'package:flutter/material.dart';

/// 앱 전체 색 (최종 시안: 네이비 & 옐로)
class AppColors {
  static const navy = Color(0xFF0B3D91);
  static const navySoft = Color(0xFF1E4FA8);
  static const navyTint = Color(0xFFE3EAF6);
  static const night = Color(0xFF0B1F3A);
  static const yellow = Color(0xFFFFC800);
  static const yellowTint = Color(0xFFFFF4CC);
  static const amber = Color(0xFF8A5D00);
  static const red = Color(0xFFB3261E);
  static const redTint = Color(0xFFFCE8E6);
  static const ink = Color(0xFF0B1F3A);
  static const sub = Color(0xFF4A5568);
  static const faint = Color(0xFFA9B6C8);
  static const line = Color(0xFFD5DDE8);
  static const background = Color(0xFFF1F4F9);

  // ── 옛 색 이름 (로그인·가입 화면이 씀). 지우지 말 것 ──
  static const pine = navy;
  static const pineLight = navySoft;
  static const guardianBlue = navy;
  static const busAmber = amber;
  static const slate = sub;
  static const noticeBg = yellowTint;
}
```

### 1-2. 글꼴

- 시안 글꼴: **Noto Sans KR** (굵기 500 / 700 / 800 / 900).
- 적용 방법(둘 중 하나, 팀이 정함):
  - `google_fonts` 패키지 추가 후 `ThemeData(textTheme: GoogleFonts.notoSansKrTextTheme())`
  - 또는 글꼴 파일을 `assets/fonts/`에 넣고 `pubspec.yaml`의 `fonts:`에 등록, `ThemeData(fontFamily: 'NotoSansKR')`
- 글꼴을 못 넣어도 아래 크기·굵기는 그대로 적용한다.
- 큰 숫자(시간)는 `letterSpacing` 음수로 좁힌다 (예: 80px → -4, 40px → -1).

### 1-3. 글자 크기 단계

| 역할 | 크기 | 굵기 |
|---|---|---|
| 탑승권 타는 시간 | 76–80 | w900 |
| 시작 화면 "어르신" | 44–46 | w900 |
| 판독 결과 시간, 보호자 "14:30" | 34–40 | w900 |
| 화면 큰 제목 | 28–30 (어르신 홈) / 34–38 (시작) | w900 |
| 카드 제목, 타임라인 단계 | 22 | w800 |
| "지금 할 일" 문장 | 26 | w900 |
| 본문, 정보 값 | 18–21 | w700–w800 |
| 보조 설명 | 17 (어르신 화면) / 14–15 (보호자·관리 화면) | w500 |
| 작은 라벨 | 14 이상 (어르신 화면) / 13 이상 (그 외) | w700 |

### 1-4. 모양

| 항목 | 값 |
|---|---|
| 큰 카드 모서리 | 28–32 |
| 버튼 모서리 | 24–28 (알약 모양은 999) |
| 작은 칩 | 999 (알약) |
| 화면 좌우 여백 | 20 |
| 카드 안 여백 | 18–22 |
| 요소 사이 간격 | 10–16 |
| 흰 카드 | 흰 바탕 + `line` 2px 테두리 (그림자 대신 테두리) |
| 장식 원 | 파란 카드 오른쪽 위에 지름 170 `navySoft` 원, 일부만 보이게 잘림 |

---

## 2. 어르신 화면 규칙 (가독성 최우선)

- **글자 최소 17px**, 핵심 정보(시간·장소)는 22px 이상.
- 주요 버튼 높이 **80px 이상**, 보조 버튼은 64px 이상. 누르는 곳 최소 48×48.
- **한 화면에 주요 버튼은 1개**, 보조 버튼은 1–2개까지만.
- 색만으로 뜻을 전하지 않는다: "금식"은 빨간색 + 아이콘 + 글자를 함께 쓴다.
- 아이콘에는 항상 글자 라벨을 붙인다.
- 숫자 시간은 `formatHm()` ("9:00")을 쓰고, 오전/오후가 헷갈리면 앞에 "아침", "오전"을 붙인다.

---

## 3. 화면별 명세

> 괄호 안은 현재 코드의 파일·클래스 이름입니다. 대부분의 구조는 이미 시안대로 만들어져 있으니,
> 아래 **"현재 코드와 다른 점"**을 위주로 고치면 됩니다.

### 3-1. 시작 (`screens/role_select_screen.dart` · `RoleSelectScreen`)

참고: `reference/1-home.html`

위에서부터:
1. `HangeoleumLogo(size: 22)` — 노란 원 + 파란 원 겹침, 옆에 "한걸음" w900.
2. 제목 "병원 가는 날도\n**든든하게**" — 38px w900, `letterSpacing -1.5`, "든든하게"만 `navy`.
3. "원주세브란스기독병원 동행 셔틀" — 17px `sub`.
4. (빈 공간으로 아래로 밀기)
5. **어르신 카드** (`_ElderCard`): 높이 230, 모서리 32, `navy` 바탕, 흰 글자.
   왼쪽 위 흰 알약 "처음이면 여기"(15px w700, `ink`), 왼쪽 아래 "어르신" 46px w900 + "서류 찍고 차 시간 보기" 18px w700,
   오른쪽 아래 지름 60 `night` 원 안에 노란 화살표. 오른쪽 위 `navySoft` 장식 원.
6. **보호자 카드** (`_GuardianCard`): 높이 84, 모서리 26, `yellow` 바탕, `ink` 글자.
   "보호자" 22px w800 / "가족 일정과 탑승·귀가 알림" 15px, 오른쪽 `chevron_right`.
7. **기사·운영자** (`_SmallRoleCard`) 2칸: 높이 76, 모서리 24, 흰 바탕 + `line` 2px 테두리.
   제목 19px w800 / 설명 14px `sub`.

**현재 코드와 다른 점**
- 제목 34 → 38, 부제 14 → 17
- "어르신" 40 → 46, 설명 16 → 18
- 보호자 제목 19 → 22, 설명 13 → 15
- 기사·운영자 제목 17 → 19, 설명 12 → 14

### 3-2. 어르신 홈 (`screens/elder_screen.dart` · `ElderScreen`)

참고: `reference/2-elder-home.html`

위에서부터:
1. 인사: "순자 님, 오늘은" 18px w500 `sub` / "병원 가는 날이에요" 30px w900.
2. **하루 흐름 타임라인** (`TimelineRow` 사용). 왼쪽 시간 칸 폭 60, 오른쪽 정렬.
   | 단계 | 시간 글자 | 점 | 아래 선 | 내용 |
   |---|---|---|---|---|
   | 지금 할 일 (탑승) | 20px w900 `navy` | `navy` 채움 + 연한 테두리 | `navy` 6px | `_NowCard` |
   | 병원 진료 | 19px w800 | 흰 점 + `yellow` 테두리 | `yellow` | "병원 진료" 22px w800 / "보호자와 함께" 17px `sub` |
   | 돌아오는 차 타기 | 19px w800 | 흰 점 + `navy` 테두리 | `navy` | 22px w800 / 장소 17px `sub` |
   | 집에 도착 | 19px w800 | `night` 채움 | 없음 | 22px w800 / 마을 이름 17px `sub` |
3. **지금 할 일 카드** (`_NowCard`): `navy` 바탕, 모서리 26, 안 여백 18×20, 흰 글자.
   노란 알약 "지금 할 일"(15px w800, `ink`) → 할 일 문장 **26px w900** (예: "마을회관 앞에서\n차를 타세요") → 보조 17px w700 (예: "차가 10분 뒤에 와요").
4. **아래 고정 버튼** (`AppPage.bottom`): 한 줄에
   - 왼쪽(넓게) "서류 찍기": `night` 바탕, 흰 글자 23px w900, 노란 카메라 아이콘, 높이 **84**, 모서리 26.
   - 오른쪽(폭 110) "소리로 듣기": `yellow` 바탕, `ink` 글자 16px w800, 아이콘 위·글자 아래, 높이 84.

**현재 코드와 다른 점**
- 버튼 높이 68 → 84, "서류 찍기" 글자 20 → 23, "소리로 듣기" 글자 13 → 16
- `_NowCard` 문장 21 → 26, 보조 14 → 17
- `_StepText` 제목 18 → 22, 보조 14 → 17
- 인사 제목 28 → 30, 인사 윗줄 15 → 18
- "진료 끝났어요" 같은 추가 버튼은 유지하되, 타임라인 안에서 `yellow` 알약(17px)으로 둔다 (지금 구조 유지).

### 3-3. 판독 결과 (`screens/elder_result_screen.dart` · `ElderResultScreen`)

참고: `reference/3-result.html`

1. `AppTopBar(title: '이렇게 읽었어요')` — 제목 24px w900.
2. 안내 한 줄 (`_ReadNotice`): 잘 읽었으면 `navy` 원 안 흰 체크 + "예약증을 잘 읽었어요. 맞나요?" 17px w700.
   확인 필요하면 `yellowTint` 바탕 + `amber` 아이콘 + 17px w800 (지금 구조 유지).
3. **정보 목록 카드**: 흰 바탕, 모서리 28, `line` 1px 테두리. 줄마다 (`_InfoRow`):
   - 왼쪽 지름 48 원 (`navyTint` 바탕 + `navy` 아이콘), 오른쪽 라벨 15px `sub` / 값 21px w800.
   - **날짜·시간 줄만** 바탕 전체 `yellow`, 원은 `navy` 바탕 + 흰 시계 아이콘, 날짜 20px w700 / 시간 **40px w900** (`letterSpacing -1`).
   - **준비할 것(금식)** 줄: 원 `redTint` + `red` 아이콘, 값 글자 `red` 21px w800.
   - 줄 사이 `line` 1px 구분선 (좌우 20 들여쓰기).
4. "소리로 들어보기" 텍스트 버튼: 가운데, 18px w700, `navy` 스피커 아이콘.
5. 아래 고정:
   - "네, 맞아요": `navy` 바탕, 흰 글자 **26px w900**, 높이 **80**, 모서리 26.
   - "아니에요, 다시 찍을게요": 글자 버튼 19px w700, 밑줄.

**현재 코드와 다른 점**
- 라벨 12 → 15, 값 18 → 21, 시간 34 → 40
- 안내 한 줄 15 → 17
- 확인 버튼 글자 23 → 26, 다시 찍기 16 → 19, 소리로 들어보기 16 → 18

### 3-4. 탑승권 (`screens/ticket_screen.dart` · `TicketScreen`)

참고: `reference/4-ticket.html`

- 화면 바탕 `navy`, 왼쪽 아래에 지름 300 `navySoft` 장식 원(잘려 보이게).
- `AppTopBar(title: '내 탑승권', onDark: true, centerTitle: true)` — 흰 원 뒤로가기 버튼, 흰 제목 21px w900.
- **표 카드** (`_Ticket`): 흰 바탕, 모서리 28, 그림자 `rgba(0,10,40,.25)` blur 24 y 8.
  - 머리(`yellow`): 왼쪽 "한걸음 셔틀" 14px w700 / 차량 26px w900, 오른쪽 "타는 분" 14px w700 / 이름 22px w900.
  - 몸통: "11월 20일 (금) 타는 시간" 16px w700 `sub` → **타는 시간 80px w900 `navy`, letterSpacing -4** → 타는 곳 23px w800.
  - 뜯는 선 (`_Perforation`): 양옆 반원 홈은 바탕색 `navy`, 가운데 점선 `line`.
  - 아래 3칸 (`_Fact`): 병원 도착 / 진료 / 돌아오는 차 — 라벨 14px `sub`, 값 20px w800.
- **잊지 마세요 카드**: 흰 바탕, 모서리 22, 왼쪽 지름 40 `yellow` 원 안 "!" 20px w900,
  "전날 밤 9시부터 **금식**,\n**보호자**와 함께 오세요" 18px.
- 아래 고정 "소리로 들려주세요": `night` 바탕, `yellow` 글자 23px w900, 높이 80, 모서리 28.
  ("탑승권 PDF 열기"는 그 위에 흰 테두리 보조 버튼으로 유지)

**현재 코드와 다른 점**
- 머리 라벨 12 → 14, 차량 24 → 26, 이름 20 → 22
- 날짜 라벨 14 → 16, 타는 시간 76 → 80, 타는 곳 19 → 23
- `_Fact` 라벨 12 → 14, 값 19 → 20
- 소리 버튼 글자 20 → 23

### 3-5. 보호자 (`screens/guardian_screen.dart` · `GuardianScreen`)

참고: `reference/5-guardian.html`

1. 위 줄: 가족 고르기 알약 (선택: `night` 바탕 + `yellow` 글자 / 비선택: 흰 바탕 + `line` 2px 테두리), 높이 44, 16px w800.
   오른쪽 알림 버튼(지름 44 흰 원 + `line` 테두리).
2. **지금 상황 2칸** (3:2 비율, 간격 10, 최소 높이 170, 모서리 28):
   - 왼쪽 `_NowTile`: `navy` 바탕, 흰 글자. "지금 어머니는" 15px w700 / 상태 **32px w900** ("진료\n받는 중").
   - 오른쪽 `_HomeTile`: `yellow` 바탕, `ink` 글자. "집 도착" 15px w700 / 시간 **34px w900** / "쯤 예정" 14px w700.
3. **다녀오는 길 카드**: 흰 바탕 + `line` 2px 테두리, 모서리 28.
   제목 "11월 20일 (금) 다녀오는 길" 14px w700 `sub`. 타임라인 점 18px:
   - 끝난 단계: `navy` 채움, 글자 17px w700 `ink`, 시각 14px `sub`
   - 지금 단계: 흰 점 + `red` 5px 테두리, 글자 17px w900 `red`, 시각 14px w700 `red`
   - 남은 단계: 흰 점 + `faint` 3px 테두리, 글자 `sub`
   - 선: 끝난 구간 `navy` 3px, 나머지 `line`
4. 아래 고정 2칸: "기사님께 전화" (`night` 바탕, `yellow` 글자, 전화 아이콘, 17px w800) / "탑승권 보기" (흰 바탕 + `line` 테두리, 17px w800). 높이 66, 모서리 24.

**현재 코드와 다른 점**
- `_NowTile` 라벨 13 → 15, 상태 28 → 32
- `_HomeTile` 라벨 13 → 15, 시간 32 → 34, 꼬리 12 → 14
- `_EventText` 제목 15 → 17, 시각 12 → 14
- 아래 버튼 글자 16 → 17, 높이 66

---

## 4. 적용 순서 (AI용 체크리스트)

- [ ] 1. `lib/app_colors.dart` 값을 1-1 표대로 교체 (이름 유지)
- [ ] 2. (선택) 글꼴 Noto Sans KR 적용 — `main.dart`의 `ThemeData`
- [ ] 3. `role_select_screen.dart` — 3-1의 "다른 점"
- [ ] 4. `elder_screen.dart` — 3-2의 "다른 점"
- [ ] 5. `elder_result_screen.dart` — 3-3의 "다른 점"
- [ ] 6. `ticket_screen.dart` — 3-4의 "다른 점"
- [ ] 7. `guardian_screen.dart` — 3-5의 "다른 점"
- [ ] 8. 화면 파일에서 `Color(0xFF` 검색 → `AppColors`로 바꾸기
- [ ] 9. `flutter analyze` 통과, Chrome에서 390×844로 5개 화면 확인
- [ ] 10. 노란 바탕 위에 흰 글자가 없는지, 어르신 화면에 17px 미만 글자가 없는지 확인

## 5. AI에게 붙여 넣을 요청 예시

```
DESIGN.md를 읽고 app/lib에 디자인을 적용해 줘.
규칙: 0장의 작업 규칙을 지키고, 4장 체크리스트 순서대로 한 파일씩 고쳐.
서버 호출·모델·화면 이동 로직은 건드리지 마. 각 단계마다 flutter analyze를 돌려.
참고 시안은 reference/ 폴더의 HTML이야.
```
