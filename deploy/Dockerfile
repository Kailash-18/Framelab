ARG PYTHON_IMAGE=python:3.14-alpine
FROM ${PYTHON_IMAGE}
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 DB=/data/studio.db
WORKDIR /app
COPY requirements/runtime.txt requirements/
RUN apk upgrade --no-cache && pip install --no-cache-dir -r requirements/runtime.txt && python -m pip uninstall -y pip && mkdir /data && chown 10001:10001 /data
COPY app/ ./app/
COPY web ./web
COPY monitoring/ /opt/monitoring/
USER 10001:10001
CMD ["python","-m","uvicorn","app.api:app","--host","0.0.0.0","--no-access-log","--no-proxy-headers"]
