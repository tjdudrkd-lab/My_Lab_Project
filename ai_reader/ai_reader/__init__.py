"""A파트: 예약 문자·영수증 판독, 사람별 안내물, AI 운영 매니저.

    from ai_reader import (read_text, read_document, read_receipt,        # 판독
                           image_to_text, read_receipt_image,             # 사진 → 글자 (LLM 키 필요)
                           make_guide, make_ticket_pdf, make_voice,       # 안내물
                           after_visit, run_manager)                      # 2주차 (D 백엔드·B 배차 사용)

after_visit, run_manager는 backend/service.py(D)와 dispatch/planner.py(B)를 쓰기 때문에
backend가 ai_reader를 import할 때 서로 물리지 않도록 처음 불릴 때 가져와요.
"""

from .card import make_next_visit_card
from .guide import make_guide
from .ocr import PhotoReadingUnavailable, image_to_text, read_photo
from .reader import read_document, read_text
from .receipt import read_receipt, read_receipt_image
from .ticket import make_ticket_pdf
from .voice import make_voice


def run_manager(*args, **kwargs):
    from .manager import run_manager as _run
    return _run(*args, **kwargs)


def after_visit(*args, **kwargs):
    from .flow import after_visit as _after
    return _after(*args, **kwargs)


__all__ = ["make_next_visit_card", "read_text", "read_document", "read_receipt", "read_receipt_image", "image_to_text", "read_photo",
           "PhotoReadingUnavailable", "make_guide", "make_ticket_pdf", "make_voice",
           "after_visit", "run_manager"]
