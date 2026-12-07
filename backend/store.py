"""데이터 저장소 (창고).

- backend/serviceAccountKey.json 이 있고 firebase-admin 이 설치돼 있으면 -> Firestore 에 저장
  (배포 서버: 환경변수 FIREBASE_KEY=열쇠 파일 경로, 또는 FIREBASE_KEY_JSON=열쇠 파일 내용 전체)
- 없으면 -> backend/local_data.json 파일에 저장 (Firebase 없이 연습할 때)

다른 파일은 get_store() 로 저장소를 받아서 아래 함수만 쓰면 된다.
어느 쪽에 저장되든 사용법은 똑같다.
"""
import json
import os
from datetime import datetime, timezone
from pathlib import Path

BACKEND_DIR = Path(__file__).parent
KEY_PATH = Path(os.environ.get("FIREBASE_KEY", BACKEND_DIR / "serviceAccountKey.json"))
LOCAL_PATH = BACKEND_DIR / "local_data.json"

COLLECTIONS = ("users", "reservations", "plans", "notifications", "trip_logs",
               # 로그인·가입 (auth.py)
               "sessions", "signup_requests", "invite_codes", "link_codes", "links",
               # 차량 위치 (location.py, D, 차 1대당 최근 1건) · 휴대폰 푸시 토큰 (notify.py)
               "vehicle_locations", "push_tokens",
               # 예약증 사진 (운영자 확인용, 확정·취소하면 지움, 14일 한도)
               "reservation_photos",
               # 운영자 도구 (operator_tools.py, C 작성)
               "trip_approvals", "operator_memos")


def now_iso():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def _clean(doc):
    """Firestore에 넣을 수 있는 모양으로 (튜플 → 목록 등)."""
    return json.loads(json.dumps(doc, ensure_ascii=False))


# ---------- Firestore ----------
class FirestoreStore:
    kind = "firestore"

    def __init__(self, key_path):
        import firebase_admin
        from firebase_admin import credentials, firestore

        if not firebase_admin._apps:
            raw = os.environ.get("FIREBASE_KEY_JSON")
            cert = json.loads(raw) if raw else str(key_path)
            firebase_admin.initialize_app(credentials.Certificate(cert))
        self.db = firestore.client()

    def put(self, col, doc_id, doc):
        self.db.collection(col).document(doc_id).set(_clean(doc))

    def get(self, col, doc_id):
        d = self.db.collection(col).document(doc_id).get()
        return d.to_dict() if d.exists else None

    def update(self, col, doc_id, fields):
        self.db.collection(col).document(doc_id).update(_clean(fields))

    def find(self, col, **where):
        from google.cloud.firestore_v1.base_query import FieldFilter

        q = self.db.collection(col)
        for k, v in where.items():
            if v is not None:
                q = q.where(filter=FieldFilter(k, "==", v))
        return [d.to_dict() for d in q.stream()]

    def delete(self, col, doc_id):
        self.db.collection(col).document(doc_id).delete()


# ---------- 로컬 파일 (연습용) ----------
class LocalStore:
    kind = "local"

    def __init__(self, path=LOCAL_PATH):
        self.path = Path(path)

    def _load(self):
        data = json.loads(self.path.read_text(encoding="utf-8")) if self.path.exists() else {}
        for c in COLLECTIONS:
            data.setdefault(c, {})
        return data

    def _save(self, data):
        self.path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")

    def put(self, col, doc_id, doc):
        data = self._load()
        data[col][doc_id] = _clean(doc)
        self._save(data)

    def get(self, col, doc_id):
        return self._load()[col].get(doc_id)

    def update(self, col, doc_id, fields):
        data = self._load()
        data[col][doc_id].update(_clean(fields))
        self._save(data)

    def find(self, col, **where):
        rows = list(self._load()[col].values())
        return [r for r in rows if all(v is None or r.get(k) == v for k, v in where.items())]

    def delete(self, col, doc_id):
        data = self._load()
        data[col].pop(doc_id, None)
        self._save(data)


_store = None


def get_store():
    """처음 부를 때 한 번만 저장소를 정한다."""
    global _store
    if _store is None:
        use_firebase = os.environ.get("FIREBASE_KEY_JSON") or KEY_PATH.exists()
        _store = FirestoreStore(KEY_PATH) if use_firebase else LocalStore()
    return _store
