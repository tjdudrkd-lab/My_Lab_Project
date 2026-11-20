"""D(backend)·B(dispatch) 코드 연결.

운영 매니저와 진료 후 흐름은 D의 service.py를 통해 B의 make_plan·confirm_return을 쓰고,
D의 저장소(Firestore 또는 local_data.json)에 그대로 저장해요. A가 따로 저장소를 두지 않아요.

backend/service.py가 ai_reader를 import하기 때문에, 서로 물고 물리지 않도록
여기서는 함수가 처음 불릴 때 가져와요 (lazy import).

발송(send_notification)
  D에 발송 함수가 아직 없어요 (README의 "FCM 알림 1건 테스트" 할 일).
  D가 backend/notify.py에 send_notification(note: dict) -> dict 를 만들면 자동으로 그걸 써요.
  없으면 승인만 기록하고 실제 발송은 하지 않아요 (send_status = "승인됨-발송 기능 없음").
"""

from __future__ import annotations

import importlib
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]  # My_Lab_Project/
BACKEND, DISPATCH = REPO / "backend", REPO / "dispatch"


def _paths():
    for p in (BACKEND, DISPATCH):
        if str(p) not in sys.path:
            sys.path.insert(0, str(p))


def service():
    """D의 backend/service.py 모듈"""
    _paths()
    return importlib.import_module("service")


def store():
    """D의 저장소 (get_store(): Firestore 또는 local_data.json)"""
    _paths()
    return importlib.import_module("store").get_store()


def store_module():
    _paths()
    return importlib.import_module("store")


def stops() -> dict:
    """B의 탑승 거점 {id: {"name", "route", ...}}"""
    _paths()
    return importlib.import_module("travel").STOPS


def sender():
    """D의 발송 함수 send_notification(note) 또는 None"""
    _paths()
    try:
        mod = importlib.import_module("notify")
    except ImportError:
        return None
    return getattr(mod, "send_notification", None)
