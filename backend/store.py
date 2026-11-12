"""데이터 저장소 (창고).

- backend/serviceAccountKey.json 이 있고 firebase-admin 이 설치돼 있으면 -> Firestore 에 저장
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


def now_iso():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


# ---------- Firestore ----------
class FirestoreStore:
    kind = "firestore"

    def __init__(self, key_path):
        import firebase_admin
        from firebase_admin import credentials, firestore

        if not firebase_admin._apps:
            firebase_admin.initialize_app(credentials.Certificate(str(key_path)))
        self.db = firestore.client()

    def save_reservation(self, r):
        self.db.collection("reservations").document(r["reservation_id"]).set(r)

    def list_reservations(self, date=None, status=None):
        from google.cloud.firestore_v1.base_query import FieldFilter

        q = self.db.collection("reservations")
        if date:
            q = q.where(filter=FieldFilter("date", "==", date))
        if status:
            q = q.where(filter=FieldFilter("status", "==", status))
        return [d.to_dict() for d in q.stream()]

    def save_plan(self, date, plan):
        self.db.collection("plans").document(date).set(plan)

    def get_plan(self, date):
        doc = self.db.collection("plans").document(date).get()
        return doc.to_dict() if doc.exists else None

    def update_plan(self, date, fields):
        self.db.collection("plans").document(date).update(fields)


# ---------- 로컬 파일 (연습용) ----------
class LocalStore:
    kind = "local"

    def __init__(self, path=LOCAL_PATH):
        self.path = Path(path)

    def _load(self):
        if self.path.exists():
            return json.loads(self.path.read_text(encoding="utf-8"))
        return {"reservations": {}, "plans": {}}

    def _save(self, data):
        self.path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")

    def save_reservation(self, r):
        data = self._load()
        data["reservations"][r["reservation_id"]] = r
        self._save(data)

    def list_reservations(self, date=None, status=None):
        rows = list(self._load()["reservations"].values())
        if date:
            rows = [r for r in rows if r.get("date") == date]
        if status:
            rows = [r for r in rows if r.get("status") == status]
        return rows

    def save_plan(self, date, plan):
        data = self._load()
        data["plans"][date] = plan
        self._save(data)

    def get_plan(self, date):
        return self._load()["plans"].get(date)

    def update_plan(self, date, fields):
        data = self._load()
        data["plans"][date].update(fields)
        self._save(data)


_store = None


def get_store():
    """처음 부를 때 한 번만 저장소를 정한다."""
    global _store
    if _store is None:
        if KEY_PATH.exists():
            _store = FirestoreStore(KEY_PATH)
        else:
            _store = LocalStore()
    return _store
