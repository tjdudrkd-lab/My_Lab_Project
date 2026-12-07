"""시험으로 넣은 예약 지우기: 어르신 이름 + 날짜로 찾아서 그 예약만 지운다.

실행 (backend 폴더에서):
    py -3.12 delete_reservations.py 김영감 2026-12-08 2026-12-10
    py -3.12 delete_reservations.py 김영감 2026-12-08 2026-12-10 10:00   ← 그 시각 예약만

  1) 지울 예약을 먼저 보여 줌 (아직 안 지움)
  2) '삭제' 를 그대로 입력해야만 지움. 다른 글자를 치면 아무것도 안 함
  3) 되돌릴 수 없음

- serviceAccountKey.json 이 있으면 Firebase(배포 서버와 같은 창고), 없으면 local_data.json
- 함께 지우는 것: 그 예약의 안내문(notifications), 탑승 기록(trip_logs)
- 운행 계획: 그 날 계획에 지운 사람만 있었으면 계획도 지움.
  다른 사람도 있으면 계획은 두고 "계획 다시 만들기" 가 필요하다고 알려 줌.
"""
import sys

from store import get_store

CONFIRM = "삭제"


def _riders(plan):
    return {rd.get("reservation_id") for t in plan.get("trips", [])
            for s in t.get("stops", []) for rd in s.get("riders", [])}


def find_targets(store, name, dates, times=()):
    uids = {uid for uid, u in _docs(store, "users") if u.get("name") == name}
    rows = [r for r in store.find("reservations")
            if r.get("user_id") in uids and r.get("date") in dates
            and (not times or r.get("time") in times)]
    return sorted(rows, key=lambda r: (r.get("date", ""), r.get("time", ""))), uids


def _docs(store, col):
    """[(문서 이름, 내용)]"""
    if store.kind == "firestore":
        return [(d.id, d.to_dict() or {}) for d in store.db.collection(col).stream()]
    return list(store._load().get(col, {}).items())


def delete(store, rows):
    ids = {r["reservation_id"] for r in rows}
    for col in ("notifications", "trip_logs"):
        for doc_id, n in _docs(store, col):
            if n.get("reservation_id") in ids:
                store.delete(col, doc_id)
    for rid in ids:
        store.delete("reservations", rid)
    report = []
    for date in sorted({r["date"] for r in rows}):
        plan = store.get("plans", date)
        if not plan:
            continue
        inside = _riders(plan)
        if not (inside & ids):
            continue
        if inside <= ids:
            store.delete("plans", date)
            report.append(f"{date} 운행 계획: 지운 예약만 있어서 계획도 지움")
        else:
            report.append(f"{date} 운행 계획: 다른 사람도 있어서 남김 → 운영자 화면에서 [계획 다시 만들기] 눌러 주세요")
    return report


def main(argv, answer=None):
    if len(argv) < 2:
        print("사용법: py -3.12 delete_reservations.py 이름 날짜 [날짜 ...]  (예: 김영감 2026-12-08 2026-12-10)")
        return 1
    name = argv[0]
    times = {a for a in argv[1:] if ":" in a}
    dates = {a for a in argv[1:] if ":" not in a}
    store = get_store()
    where = "Firebase (배포 서버와 같은 창고)" if store.kind == "firestore" else "연습용 local_data.json"
    rows, uids = find_targets(store, name, dates, times)
    print(f"창고: {where}")
    if not uids:
        print(f"'{name}' 이름의 계정을 못 찾았어요. 아무것도 안 지웠어요.")
        return 1
    if not rows:
        print(f"{name} 님의 {', '.join(sorted(dates))} 예약이 없어요. 아무것도 안 지웠어요.")
        return 0
    print(f"{name} 님 예약 {len(rows)}건을 지웁니다:")
    for r in rows:
        print(f"  - {r['reservation_id']}  {r.get('date')} {r.get('time')}  {r.get('hospital')}  "
              f"[{r.get('status')}]  올린 때 {r.get('created_at', '')}")
    ans = answer if answer is not None else input(f"정말 지우려면 '{CONFIRM}' 두 글자만 입력하세요: ").strip()
    if ans != CONFIRM:
        print("아무것도 안 지웠어요.")
        return 0
    for line in delete(store, rows):
        print(line)
    print(f"예약 {len(rows)}건을 지웠어요.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
