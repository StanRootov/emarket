FROM python:3.13-slim-bookworm

RUN apt-get update \
    && apt-get install -y --no-install-recommends git \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --no-cache-dir \
    dbt-core==1.8.2 \
    git+https://github.com/Broadcom/dbt-greenplum.git

WORKDIR /usr/app/dbt
