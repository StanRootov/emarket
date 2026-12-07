from datetime import datetime, timedelta, timezone

from airflow.sdk import DAG
from airflow.providers.standard.operators.bash import BashOperator


with DAG(
    dag_id="emarket_dwh_refresh",
    description="Refresh emarket DWH models and marts",
    start_date=datetime(2026, 12, 7, tzinfo=timezone.utc),
    schedule="*/15 * * * *",
    catchup=False,
    max_active_runs=1,
    default_args={
        "retries": 1,
        "retry_delay": timedelta(minutes=2),
        "execution_timeout": timedelta(minutes=10),
    },
    tags=["emarket", "dbt", "dwh"],
) as dag:
    dbt_build = BashOperator(
        task_id="dbt_build",
        bash_command="/home/airflow/dbt-venv/bin/dbt build",
        do_xcom_push=False,
        skip_on_exit_code=None,
    )
