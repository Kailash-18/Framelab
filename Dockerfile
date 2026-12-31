ARG PYTHON_IMAGE=python:3.14-slim
FROM ${PYTHON_IMAGE}
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 DB=/data/studio.db
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && mkdir /data && chown 10001:10001 /data
COPY core.py pg_queue.py api.py access.py monitor.py worker.py ./
COPY web ./web
USER 10001:10001
CMD ["python","-m","uvicorn","api:app","--host","0.0.0.0","--no-access-log","--no-proxy-headers"]
