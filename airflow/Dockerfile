FROM apache/airflow:3.4.0-python3.13

USER root

RUN apt-get update \
    && apt-get install -y --no-install-recommends git \
    && rm -rf /var/lib/apt/lists/*

USER airflow

COPY dbt/requirements.txt /tmp/dbt-requirements.txt

RUN python -m venv /home/airflow/dbt-venv \
    && /home/airflow/dbt-venv/bin/python -m pip install \
        --no-cache-dir -r /tmp/dbt-requirements.txt
