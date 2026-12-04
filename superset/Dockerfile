FROM apache/superset:6.1.0

USER root
RUN uv pip install --python /app/.venv/bin/python \
    psycopg2-binary==2.9.11 \
    sqlalchemy-greenplum==0.2.1 \
    && uv pip check --python /app/.venv/bin/python
USER superset
