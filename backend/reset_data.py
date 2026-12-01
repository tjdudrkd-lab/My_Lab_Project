"""창고 비우기: 승인된 운영자(관리자) 계정만 남기고 전부 삭제.

실행 (backend 폴더에서):  py -3.12 reset_data.py
  1) 무엇이 몇 건 지워지는지, 어떤 운영자 계정이 남는지 먼저 보여 줌 (아직 안 지움)
  2) '전부 삭제' 를 그대로 입력해야만 지움. 다른 글자를 치면 아무것도 안 함
  3) 되돌릴 수 없음

- serviceAccountKey.json 이 있으면 Firebase(배포 서버와 같은 창고), 없으면 local_data.json
- 남는 것: 승인된 운영자 계정 (비밀번호 그대로, 운영자 역할만 남김)
- 지워지는 것: 다른 모든 계정, 예약, 운행 계획, 안내문, 탑승 기록, 차량 위치, 연결, 초대 코드,
  가입 신청, 푸시 기기, 로그인 세션(운영자도 다시 로그인), 그 밖의 모든 컬렉션
- 노트북의 backend/files (탑승권·음성 파일) 폴더도 비움
"""
import shutil
import sys

import service
from store import COLLECTIONS, get_store

CONFIRM = "전부 삭제"


def _is_operator(u):
    return (u.get("roles") or {}).get("operator") == "approved"


def _mask(phone):
    p = str(phone or "")
    return p[:3] + "****" + p[-4:] if len(p) >= 8 else p


def _all_docs(store):
    """{컬렉션: [(문서 이름, 내용)]} — 창고에 실제로 있는 모든 컬렉션."""
    out = {}
    if store.kind == "firestore":
        for col in store.db.collections():
            out[col.id] = [(d.id, d.to_dict() or {}) for d in col.stream()]
    else:
        data = store._load()
        for col, docs in data.items():
            out[col] = list(docs.items())
    for col in COLLECTIONS:
        out.setdefault(col, [])
    return out


def plan(store):
    """(지울 목록 {컬렉션: [문서 이름]}, 남길 운영자 [(uid, 내용)])"""
    docs = _all_docs(store)
    keep = [(i, u) for i, u in docs.get("users", []) if _is_operator(u)]
    keep_ids = {i for i, _ in keep}
    drop = {col: [i for i, _ in rows if not (col == "users" and i in keep_ids)] for col, rows in docs.items()}
    return drop, keep


def wipe(store, drop, keep):
    if store.kind == "firestore":
        db = store.db
        for col, ids in drop.items():
            for start in range(0, len(ids), 400):  # Firestore 한 번에 500건까지
                batch = db.batch()
                for i in ids[start:start + 400]:
                    batch.delete(db.collection(col).document(i))
                batch.commit()
    else:
        data = store._load()
        for col, ids in drop.items():
            for i in ids:
                data.get(col, {}).pop(i, None)
        store._save(data)
    for uid, u in keep:  # 운영자 역할만 남기기 (시험으로 붙인 보호자·어르신 역할 정리)
        store.update("users", uid, {"roles": {"operator": "approved"}})
    if service.FILES_DIR.exists():
        shutil.rmtree(service.FILES_DIR)
    service.FILES_DIR.mkdir(exist_ok=True)


def main(answer=None):
    store = get_store()
    where = "Firebase (배포 서버와 같은 창고)" if store.kind == "firestore" else "연습용 local_data.json"
    drop, keep = plan(store)
    print(f"\n창고: {where}\n")
    if not keep:
        print("⚠️ 승인된 운영자 계정이 없어요. 지우면 아무도 로그인할 수 없어서 멈출게요.")
        print("   먼저 py -3.12 create_operator.py 로 운영자를 만들어 주세요.")
        return 1
    print("남는 운영자 계정:")
    for uid, u in keep:
        print(f"  - {u.get('name', '')}  {_mask(u.get('phone'))}")
    print("\n지워질 것:")
    total = 0
    for col, ids in sorted(drop.items()):
        if ids:
            print(f"  - {col}: {len(ids)}건")
            total += len(ids)
    print(f"  - 노트북의 backend/files 폴더 (탑승권·음성 파일)")
    if total == 0:
        print("\n지울 데이터가 없어요. 이미 깨끗해요.")
        return 0
    print(f"\n합계 {total}건. 되돌릴 수 없어요.")
    if answer is None:
        answer = input(f"정말 지우려면 '{CONFIRM}' 을 그대로 입력하세요: ").strip()
    if answer != CONFIRM:
        print("취소했어요. 아무것도 안 지웠어요.")
        return 1
    wipe(store, drop, keep)
    left = sum(len(v) for v in plan(store)[0].values())
    print(f"\n✅ 다 지웠어요. 남은 것: 운영자 {len(keep)}명 (남은 다른 데이터 {left}건)")
    print("   운영자도 다시 로그인해야 해요.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
