# emarket

Учебный проект платформы данных интернет-магазина. Операционная база PostgreSQL и аналитический контур Greenplum развёрнуты локально через Docker Compose.

## Архитектура

```text
PostgreSQL -> Debezium -> Kafka -> Raw Writer -> MinIO (Parquet)
                                                    |
                                             Greenplum / PXF
                                                    |
                                      dbt: staging -> intermediate
                                                    |
                                              core -> marts -> BI
```

Transactional Outbox публикует бизнес-события заказов в отдельный Kafka-топик. DWH получает изменения исходных таблиц через отдельный CDC-коннектор.

Реализован контур от OLTP до BI включительно. В Apache Superset
созданы 37 графиков и пять дашбордов. Конфигурация BI хранится
в Git и автоматически импортируется при инициализации Superset.

Airflow запускает обновление DWH каждые 15 минут. Проверены
автоматические запуски, повторное выполнение после ошибки
и доставка изменений от PostgreSQL до Superset.

Оставшиеся задачи MVP — мониторинг и проверка полного
развёртывания платформы из пустых volumes.

## Стек

| Компонент | Назначение |
| --- | --- |
| PostgreSQL 16 | OLTP, logical replication, Transactional Outbox |
| Kafka 4.3.1 | Транспорт CDC и бизнес-событий |
| Debezium 3.6.3 | Initial snapshot и CDC из PostgreSQL |
| Python 3.13, PyArrow, boto3 | Raw Writer: пакетная запись Parquet в MinIO |
| MinIO | Raw Storage |
| Greenplum 6.27.1, PXF | SQL DWH, чтение Parquet |
| dbt 1.8.2, dbt-greenplum 1.8.2 | SQL-модели, зависимости, тесты данных |
| Apache Superset 6.1.0 | BI, семантический слой, визуализация данных |
| Apache Airflow 3.4.0 | Оркестрация обновления DWH, расписание, retries |

## Данные

Генератор v2 создаёт воспроизводимый синтетический датасет за два года: с 28.11.2024 до 28.11.2026 (конечная дата не включается). Seed по умолчанию: `20261128`, scale: `1`.

| Источник | Строк при scale=1 |
| --- | ---: |
| Заказы | 100 000 |
| Строки заказов | 252 935 |
| История статусов | 455 253 |
| Клиенты | 20 000 |
| Товары | 5 000 |
| Категории | 20 |
| Города | 30 |
| Способы оплаты | 3 |
| Способы доставки | 2 |
| Всего | 833 243 |

В генерации учитываются сезонность спроса, различия между городами, частота покупок, популярность товаров, состав корзин и длительность исполнения заказов. Валидация OLTP проверяет хронологию, связи, статусы и географию. Данные не отражают статистику реального магазина.

## Обновление DWH

| Слой | Материализация |
| --- | --- |
| Raw | External Table (PXF / Parquet) |
| Staging | View |
| Intermediate Events | Table |
| Intermediate Current | Table |
| Core Dimensions | Table |
| Core Facts | Table |
| Data Marts | Table |

Raw Writer получает новые CDC-события и подтверждает Kafka offsets после успешной записи и проверки объектов. dbt пересчитывает модели целиком при каждом build.

На контрольном наборе v2 реализованы 40 моделей (9 views,
31 table) и 438 data tests. Полный набор тестов пройден.

Обновление DWH выполняется через Airflow каждые 15 минут.
Сквозной тест создания заказа и изменения его статуса
подтвердил корректность доставки CDC, пересчёта витрин
и отображения новых данных в Superset.

- [Физический дизайн DWH](docs/dwh/physical-design.md)
- [BI design](docs/dwh/bi-design.md)
- [Интеграционное тестирование](docs/testing/end-to-end.md)

Подробнее: [физический дизайн DWH](docs/dwh/physical-design.md).

## Локальный запуск

Нужны Docker и Docker Compose. Из корня проекта:

```bash
cp -n docs/.env.example .env
```

Заполнить параметры подключения и пароли в `.env`. Для датасета при массовой загрузке использовались `MAX_BATCH_SIZE=10000` и `MAX_BATCH_WAIT_TIME=5`.

```bash
docker compose config --quiet
docker compose up -d postgres
docker compose logs -f postgres
```

Дождаться завершения bootstrap PostgreSQL.

Проверка сгенерированных данных:

```bash
docker compose exec -T postgres \
  sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
  < postgres/queries/validate_synthetic_data.sql
```

Запуск CDC и Raw Writer:

```bash
docker compose up -d raw-writer
docker compose logs --tail=50 connect-init
docker compose logs --tail=30 raw-writer
```

Проверка consumer lag:

```bash
docker compose exec kafka /opt/kafka/bin/kafka-consumer-groups.sh \
  --bootstrap-server localhost:29092 \
  --group emarket-raw-writer-v1 --describe
```

При первом запуске дождаться завершения Initial Snapshot и обработки всех сообщений. Затем поднять DWH:

```bash
docker compose up -d greenplum
docker compose logs --tail=80 greenplum
```

Проверить доступность Greenplum:

```bash
docker compose exec -T -u gpadmin greenplum \
    psql -d emarket_dwh -c 'SELECT version();'
```

Проверить наличие external tables:

```bash
docker compose exec -T -u gpadmin greenplum \
    psql -d emarket_dwh -c "
        SELECT n.nspname, c.relname
        FROM pg_exttable AS e
        JOIN pg_class AS c ON c.oid = e.reloid
        JOIN pg_namespace AS n ON n.oid = c.relnamespace
        WHERE n.nspname = 'raw_ext'
        ORDER BY c.relname;
    "
```

Ожидается девять external tables.

При отсутствии external tables или ошибке настройки PXF использовать [инструкцию восстановления](greenplum/README.md#восстановление-bootstrap).

Проверить чтение Raw-данных через PXF:

```bash
docker compose exec -T -u gpadmin greenplum \
    psql -d emarket_dwh -v ON_ERROR_STOP=1 <<'SQL'
SELECT 'tb_orders' AS source, COUNT(*) FROM raw_ext.tb_orders
UNION ALL
SELECT 'tb_order_items', COUNT(*) FROM raw_ext.tb_order_items
UNION ALL
SELECT 'tb_order_status_history', COUNT(*) FROM raw_ext.tb_order_status_history
UNION ALL
SELECT 'tb_customers', COUNT(*) FROM raw_ext.tb_customers
UNION ALL
SELECT 'tb_products', COUNT(*) FROM raw_ext.tb_products
UNION ALL
SELECT 'tb_categories', COUNT(*) FROM raw_ext.tb_categories
UNION ALL
SELECT 'tb_cities', COUNT(*) FROM raw_ext.tb_cities
UNION ALL
SELECT 'tb_payment_types', COUNT(*) FROM raw_ext.tb_payment_types
UNION ALL
SELECT 'tb_delivery_types', COUNT(*) FROM raw_ext.tb_delivery_types;
SQL
```

При завершённом Initial Snapshot на чистом наборе данных (`scale=1`, seed `20261128`), без повторной доставки и последующих изменений, ожидаются следующие результаты:

| Источник | Строк |
| --- | ---: |
| tb_orders | 100 000 |
| tb_order_items | 252 935 |
| tb_order_status_history | 455 253 |
| tb_customers | 20 000 |
| tb_products | 5 000 |
| tb_categories | 20 |
| tb_cities | 30 |
| tb_payment_types | 3 |
| tb_delivery_types | 2 |
| Всего | 833 243 |

После успешной проверки выполнить первоначальную сборку DWH:

```bash
docker compose run --rm dbt dbt debug
docker compose run --rm dbt dbt build
```

Ожидаемый результат:

```text
PASS=478 WARN=0 ERROR=0 SKIP=0 TOTAL=478
```

Выполняются 40 моделей и 438 data tests.

### Запуск BI

Задать в `.env` параметры `BI_READER_PASSWORD`,
`SUPERSET_DB_PASSWORD`, `SUPERSET_ADMIN_PASSWORD`
и `SUPERSET_SECRET_KEY`.

При первоначальной инициализации Greenplum создаётся роль
`bi_reader` с правами чтения схемы `marts` и устанавливается
пароль из `BI_READER_PASSWORD`.

Для существующего Greenplum volume порядок настройки описан
в [архитектуре](docs/architecture.md#доступ-bi).

После успешной сборки dbt:

```bash
docker compose --profile bi up -d --build superset
curl http://localhost:8088/health
```

При первом запуске Superset конфигурация BI импортируется
из `superset/assets/`. Повторная инициализация не перезаписывает
существующие дашборды.

Основной дашборд — `emarket Analytics`, объединяющий четыре
аналитических раздела.

Подробнее: [Superset](superset/README.md).

### Запуск Airflow

Задать `AIRFLOW_DB_PASSWORD` в `.env`. Для локального стенда
можно использовать пароль, сгенерированный через `openssl rand -hex 24`.

После первоначальной сборки DWH:

```bash
docker compose --profile orchestration up -d --build airflow
```

Интерфейс доступен по адресу http://localhost:8080.
Активировать DAG `emarket_dwh_refresh`.

После активации DAG выполняется каждые 15 минут.
Ручной запуск dbt одновременно с выполнением DAG не допускается.

Подробнее: [Airflow](airflow/README.md).

### Подключения с хоста

| Сервис | Адрес |
| --- | --- |
| PostgreSQL | `localhost:5435` (база и пользователь из `.env`) |
| Greenplum | `localhost:5436`, `emarket_dwh`, `gpadmin` |
| Kafka | `localhost:9092` |
| Kafka Connect REST | `http://localhost:8083` |
| MinIO S3 API | `http://localhost:9000` |
| MinIO Console | `http://localhost:9001` |
| Superset | `http://localhost:8088` |
| Airflow | `http://localhost:8080` |

### Остановка

```bash
docker compose --profile "*" stop
```

`docker compose --profile "*" down` удаляет контейнеры и сеть,
но сохраняет named volumes.

Команда `docker compose --profile "*" down -v` удаляет также
данные сервисов, включая метаданные Airflow и Superset.
Использовать только для намеренного полного сброса стенда.

## Структура репозитория

```text
postgres/      OLTP, генератор, процедуры и диагностические запросы
kafka/         конфигурация Debezium и регистрация коннекторов
raw_writer/    Kafka consumer и запись Parquet
greenplum/    bootstrap DWH, PXF и external tables
dbt/          SQL-модели, макросы и data tests
docs/         архитектура, модели данных и спецификация генератора
superset/      BI-конфигурация, экспортированные assets и bootstrap
airflow/       оркестрация DWH, DAG и окружение выполнения dbt
compose.yaml  локальный стенд
```

## Документация

- [Архитектура](docs/architecture.md)
- [Логическая модель DWH](docs/dwh/logical-model.md)
- [Физический дизайн DWH](docs/dwh/physical-design.md)
- [BI design](docs/dwh/bi-design.md)
- [Интеграционное тестирование](docs/testing/end-to-end.md)

## Документация компонентов

- [PostgreSQL](postgres/README.md)
- [Kafka и Debezium](kafka/README.md)
- [Raw Writer](raw_writer/README.md)
- [Greenplum и PXF](greenplum/README.md)
- [dbt](dbt/README.md)
- [Airflow](airflow/README.md)
- [Superset](superset/README.md)
