# 한걸음 백엔드 (Render Docker 방식). 무료 OCR(Tesseract 한국어)까지 설치해서 API 키 없이 사진 판독.
# Render 설정: Language=Docker, Root Directory=(비움), Dockerfile Path=backend/Dockerfile, Build Context=.
FROM python:3.12-slim

# 사진 → 글자 (무료 OCR): tesseract + 한국어
# 한글 글꼴(fonts-noto-cjk): 탑승권·다음 예약 카드 PDF에 한글이 빠지지 않게 (C 추가, 12/2)
RUN apt-get update \
 && apt-get install -y --no-install-recommends tesseract-ocr tesseract-ocr-kor fonts-noto-cjk \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY backend/requirements.txt backend/requirements.txt
RUN pip install --no-cache-dir -r backend/requirements.txt

# 백엔드(D) + AI 판독(A) + 배차(B). 앱(C)은 따로 배포
COPY shared shared
COPY dispatch dispatch
COPY ai_reader ai_reader
COPY backend backend

WORKDIR /app/backend
ENV PYTHONIOENCODING=utf-8 PYTHONUNBUFFERED=1
CMD ["sh", "-c", "uvicorn main:app --host 0.0.0.0 --port ${PORT:-10000}"]
