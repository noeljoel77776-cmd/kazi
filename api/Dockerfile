# KAZI API — production image.
#
#   docker build -t kazi-api .
#   docker run -p 8000:8000 --env-file .env kazi-api
#
# Stateless: run as many copies as the load needs behind a load balancer.
# Migrations run once per deploy (see README), not on every container start.
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    WEB_CONCURRENCY=4

WORKDIR /app
COPY pyproject.toml ./
# Dependencies only — the app runs from source, it is not a package.
RUN pip install --upgrade pip && \
    pip install $(python -c "import tomllib; print(' '.join(tomllib.load(open('pyproject.toml','rb'))['project']['dependencies']))")
COPY app ./app
COPY alembic ./alembic
COPY alembic.ini ./

RUN useradd --create-home --uid 10001 kazi
USER kazi

EXPOSE 8000
# One process per core; no --reload in production.
CMD ["sh", "-c", "uvicorn app.main:app --host 0.0.0.0 --port 8000 --workers ${WEB_CONCURRENCY} --proxy-headers --no-access-log"]
