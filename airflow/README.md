# Apache Airflow

Оркестрация обновления аналитических моделей emarket.

## Конфигурация

| Параметр | Значение |
| --- | --- |
| Airflow | 3.4.0 |
| Python | 3.13 |
| Executor | LocalExecutor |
| Deployment | Standalone |
| Metadata DB | PostgreSQL 16 |
| Docker Compose profile | orchestration |
| Web UI | http://localhost:8080 |

Airflow и его metadata DB развёрнуты отдельными сервисами `airflow` и `airflow-db`.

## Интеграция с dbt

dbt установлен в отдельном виртуальном окружении `/home/airflow/dbt-venv`. Зависимости Airflow и dbt не смешиваются.

Образы для ручного запуска dbt и запуска через Airflow используют общий файл `dbt/requirements.txt`:

- dbt-core 1.8.2;
- dbt-greenplum 1.8.2, commit `b9cc89aebd777e4a8ce41ce1f1b6f740a1390691`.

Прямые зависимости зафиксированы. Полный lock-файл транзитивных зависимостей отсутствует.

dbt-проект подключается через read-only bind mount. Изменение SQL-моделей, макросов и тестов не требует пересборки образа. При изменении зависимостей необходимо пересобрать образы dbt и Airflow.

## Структура

```text
airflow/
├── Dockerfile
├── Dockerfile.dockerignore
├── README.md
└── dags/
    └── emarket_dwh_refresh.py
```

| Путь в контейнере | Назначение |
| --- | --- |
| `/opt/airflow/dags` | Исходный код DAG |
| `/opt/emarket/dbt` | dbt-проект и profiles.yml |
| `/home/airflow/dbt-venv` | Python-окружение dbt |
| `/opt/airflow/dbt-artifacts/target` | Артефакты dbt |
| `/opt/airflow/dbt-artifacts/logs` | Логи dbt |

DAG и dbt-проект монтируются в режиме read-only. Артефакты выполнения и логи сохраняются в `airflow_data`, метаданные Airflow - в `airflow_db_data`.

## Запуск

Перед запуском Airflow необходимо завершить initial snapshot, обработку CDC-событий в Raw и первоначальную сборку DWH.

В `.env` должны быть заполнены `AIRFLOW_DB_PASSWORD` и `GREENPLUM_PASSWORD`.

Для `AIRFLOW_DB_PASSWORD` рекомендуется использовать hex-пароль, поскольку он подставляется непосредственно в SQLAlchemy URI:

```bash
openssl rand -hex 24
```

Запуск из корня проекта:

```bash
docker compose --profile orchestration up -d --build airflow
```

Проверка состояния:

```bash
docker compose --profile orchestration ps
docker compose logs --tail=80 airflow
```

Интерфейс доступен по адресу http://localhost:8080.

Пользователь: `admin`. Сгенерированный Simple Auth Manager пароль можно получить командой:

```bash
docker compose exec airflow \
    cat /opt/airflow/simple_auth_manager_passwords.json.generated
```

Пароль не добавляется в Git.

После запуска необходимо активировать DAG `emarket_dwh_refresh`.

## DAG emarket_dwh_refresh

DAG содержит одну задачу `dbt_build`, реализованную через BashOperator.

```bash
/home/airflow/dbt-venv/bin/dbt build
```

Порядок выполнения SQL-моделей определяется зависимостями dbt. Отдельные модели не дублируются в виде Airflow tasks.

| Параметр | Значение |
| --- | --- |
| Schedule | `*/15 * * * *` |
| Timezone | UTC |
| Catchup | False |
| Max active runs | 1 |
| Retries | 1 |
| Retry delay | 2 минуты |
| Execution timeout | 10 минут |
| XCom push | False |

При успешном завершении dbt задача получает состояние success. При ненулевом exit code Airflow регистрирует ошибку и выполняет повторную попытку, если она доступна.

При retry повторяется весь build. Airflow не откатывает результаты предыдущей попытки.

## Диагностика

Проверка версии dbt:

```bash
docker compose exec airflow \
    /home/airflow/dbt-venv/bin/dbt --version
```

Проверка подключения к Greenplum:

```bash
docker compose exec airflow \
    /home/airflow/dbt-venv/bin/dbt debug
```

Список DAG и ошибок импорта:

```bash
docker compose exec airflow airflow dags list
docker compose exec airflow airflow dags list-import-errors
```

Последние запуски:

```bash
docker compose exec airflow \
    airflow dags list-runs emarket_dwh_refresh \
    --limit 5 -o json
```

Запуск `dbt build` вручную не должен выполняться одновременно с рабочим DAG. Ограничение `max_active_runs` не распространяется на внешние процессы.

При необходимости ручной сборки следует приостановить DAG и убедиться в отсутствии активных запусков.

## Артефакты dbt

Основные артефакты:

| Файл | Назначение |
| --- | --- |
| manifest.json | Метаданные проекта и граф зависимостей |
| run_results.json | Статусы и длительность выполнения моделей и тестов |
| partial_parse.msgpack | Кэш парсинга проекта |
| compiled/ | Скомпилированный SQL |
| run/ | SQL, подготовленный для выполнения |

Получение статистики последней сборки:

```bash
docker compose exec airflow python -c '
import json
from collections import Counter
from pathlib import Path

path = Path("/opt/airflow/dbt-artifacts/target/run_results.json")
data = json.loads(path.read_text())

print("Invocation ID:", data["metadata"]["invocation_id"])
print("Elapsed time:", data["elapsed_time"])
print("Results:", Counter(r["status"] for r in data["results"]))
'
```

На контрольном наборе v2 ожидаются 40 моделей со статусом success и 438 тестов со статусом pass.

Артефакты перезаписываются при следующих запусках. Для хранения истории выполнения моделей потребуется отдельное сохранение результатов каждого invocation.

## Обновление окружения

После изменения `dbt/requirements.txt`:

```bash
docker compose --profile orchestration build dbt airflow
docker compose --profile orchestration up -d --no-deps airflow
```

Изменения DAG и SQL-моделей доступны через bind mount без пересборки образа.

