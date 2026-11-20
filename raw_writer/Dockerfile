FROM python:3.13-slim-bookworm
COPY --from=ghcr.io/astral-sh/uv:0.13.2 /uv /uvx /bin/

WORKDIR /app
# Компилируем байткод для быстрого старта и копируем файлы вместо хардлинков
ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    PYTHONUNBUFFERED=1

COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-install-project --no-dev

COPY README.md ./

COPY src/ ./src/
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-dev

ENV PATH="/app/.venv/bin:$PATH"

CMD ["raw-writer"]

