# Greenplum

Аналитическая база данных платформы emarket. Greenplum выполняет SQL-трансформации CDC-данных, хранит аналитические модели и обслуживает запросы Apache Superset.

Чтение исходных данных из MinIO выполняется через Platform Extension Framework (PXF).

## Конфигурация

| Параметр | Значение |
| --- | --- |
| Greenplum | 6.27.1 |
| PXF | 6.10.1 |
| Docker image | woblerr/greenplum:6.27.1 |
| Deployment | singlenode |
| Primary segments | 2 |
| Database | emarket_dwh |
| Database owner | gpadmin |
| BI user | bi_reader |
| Docker hostname | greenplum |
| Internal port | 5432 |
| Host port | 5436 |
| Container timezone | UTC |
| Docker volume | greenplum_data |

Все компоненты Greenplum размещены внутри одного Docker-контейнера. Несмотря на использование нескольких сегментов, текущий стенд не обеспечивает отказоустойчивость на уровне физических узлов.

## Архитектура

```text
                       dbt / Airflow
                             |
                             v
MinIO               Greenplum Coordinator
  ^                   |              |
  |                   |              |
  |              Segment 0      Segment 1
  |                   |              |
  +-------------- PXF / S3 API ------+
                      |
                Raw External Tables

                  Greenplum DWH
                      |
           staging / intermediate
                      |
                 core / marts
                      |
                   Superset
```

Coordinator принимает SQL-запросы, формирует execution plan, распределяет выполнение между сегментами и собирает результаты.

Сегменты выполняют операции чтения, фильтрации, соединения и агрегации данных. PXF предоставляет доступ к внешним источникам, включая Parquet в S3-совместимом объектном хранилище.

Raw-данные физически хранятся в MinIO. Материализованные модели Intermediate, Core и Marts хранятся в Greenplum.

## Структура

```text
greenplum/
├── README.md
├── init/
│   ├── 01_create_dwh_schemas.sql
│   ├── 02_configure_pxf.sh
│   ├── 03_create_raw_external.sql
│   ├── 04_create_bi_reader.sql
│   └── 05_set_bi_reader_password.sh
└── pxf/
    └── servers/
        └── minio/
            ├── core-site.xml
            └── minio-site.xml
```

Каталог `init/` содержит скрипты первоначальной инициализации аналитической базы.

Каталог `pxf/` содержит конфигурацию подключения к MinIO.

SQL-модели DWH и их физические параметры определяются в отдельном [dbt-проекте](../dbt/README.md).

## Bootstrap

### Конфигурация окружения

Перед запуском необходимо заполнить `.env` на основе `docs/.env.example`.

| Переменная | Назначение |
| --- | --- |
| `GREENPLUM_PASSWORD` | Пароль пользователя gpadmin |
| `BI_READER_PASSWORD` | Пароль пользователя bi_reader |
| `MINIO_ROOT_USER` | S3 access key |
| `MINIO_ROOT_PASSWORD` | S3 secret key |

Внутри контейнера Greenplum параметры MinIO передаются через стандартные переменные окружения AWS SDK:

```yaml
AWS_ACCESS_KEY_ID: ${MINIO_ROOT_USER}
AWS_SECRET_ACCESS_KEY: ${MINIO_ROOT_PASSWORD}
```

Учётные данные не включаются в XML-конфигурацию PXF.

### Запуск

Из корня проекта:

```bash
docker compose up -d greenplum

docker compose logs -f greenplum
```

Состояние контейнера:

```bash
docker compose ps greenplum
```

Доступность SQL-интерфейса:

```bash
docker compose exec -T -u gpadmin greenplum \
    /usr/local/greenplum-db/bin/psql \
    -d emarket_dwh \
    -c 'SELECT version();'
```

Успешное подключение к Greenplum не означает, что PXF настроен и может читать данные MinIO.

Готовность внешнего источника проверяется отдельным SQL-запросом к external table.

### Порядок инициализации

Init-скрипты подключаются в контейнер в режиме read-only:

```yaml
volumes:
  - greenplum_data:/data
  - ./greenplum/init:/docker-entrypoint-initdb.d:ro
  - ./greenplum/pxf/servers/minio:/opt/emarket/pxf/minio:ro
```

При инициализации нового Greenplum volume выполняются следующие операции:

| Скрипт | Назначение |
| --- | --- |
| `01_create_dwh_schemas.sql` | Создание прикладных схем |
| `02_configure_pxf.sh` | Копирование и синхронизация конфигурации PXF |
| `03_create_raw_external.sql` | Создание external tables |
| `04_create_bi_reader.sql` | Создание роли BI и настройка привилегий |
| `05_set_bi_reader_password.sh` | Установка пароля BI |

Схема `intermediate` и аналитические модели создаются средствами dbt.

Init-скрипты не выполняются автоматически повторно при обычном перезапуске уже инициализированного контейнера.

Изменение файлов в `greenplum/init/` требует явного применения соответствующих изменений к существующему кластеру.

### Проверка топологии

```sql
SELECT
    dbid,
    content,
    role,
    preferred_role,
    mode,
    status,
    hostname,
    port
FROM gp_segment_configuration
ORDER BY content, role;
```

В текущем кластере используются coordinator и два primary segments.

Количество доступных primary segments:

```sql
SELECT COUNT(*) AS primary_segment_count
FROM gp_segment_configuration
WHERE content >= 0
  AND role = 'p'
  AND status = 'u';
```

Ожидаемое значение — 2.

## PXF

PXF обеспечивает чтение Parquet непосредственно из MinIO без отдельной загрузки файлов на локальный диск Greenplum.

В проекте используется именованный PXF server:

```text
minio
```

Конфигурация сервера хранится в:

```text
greenplum/pxf/servers/minio/
```

### Подключение к S3

| Параметр | Значение |
| --- | --- |
| `fs.s3a.endpoint` | http://minio:9000 |
| `fs.s3a.path.style.access` | true |
| `fs.s3a.connection.ssl.enabled` | false |
| `fs.s3a.aws.credentials.provider` | EnvironmentVariableCredentialsProvider |
| `fs.s3a.impl` | S3AFileSystem |

Path-style access используется для подключения к S3-совместимому MinIO.

`EnvironmentVariableCredentialsProvider` получает access key и secret key из окружения процесса.

Конфигурация рассчитана на локальную Docker-сеть. TLS для S3-соединения не используется.

### Синхронизация конфигурации

Скрипт `02_configure_pxf.sh`:

```bash
#!/usr/bin/env bash
set -e

mkdir -p "${PXF_BASE}/servers/minio"

cp -R /opt/emarket/pxf/minio/. \
    "${PXF_BASE}/servers/minio/"

pxf cluster sync
```

Конфигурация из репозитория копируется в рабочий каталог PXF и синхронизируется между узлами кластера.

После изменения конфигурации необходимо повторно применить её и проверить чтение external tables.

### Диагностика PXF

Проверка состояния PXF:

```bash
docker compose exec -u gpadmin greenplum \
    bash -lc 'pxf cluster status'
```

Проверка версии:

```bash
docker compose exec -u gpadmin greenplum \
    bash -lc 'pxf version'
```

Проверка регистрации расширения:

```sql
SELECT
    extname,
    extversion
FROM pg_extension
WHERE extname = 'pxf';
```

Версия PostgreSQL extension и версия установленного PXF runtime могут различаться.

Проверка доступности внешних данных:

```sql
SELECT COUNT(*)
FROM raw_ext.tb_orders;
```

Успешное выполнение запроса подтверждает работоспособность пути Greenplum — PXF — MinIO для выбранного источника.

## External Tables

External tables создаются скриптом `03_create_raw_external.sql` в схеме `raw_ext`.

Для каждого CDC-источника используется отдельная external table.

| External table | MinIO prefix |
| --- | --- |
| `raw_ext.tb_orders` | cdc/sales/tb_orders/ |
| `raw_ext.tb_order_items` | cdc/sales/tb_order_items/ |
| `raw_ext.tb_order_status_history` | cdc/sales/tb_order_status_history/ |
| `raw_ext.tb_customers` | cdc/customer/tb_customers/ |
| `raw_ext.tb_products` | cdc/catalog/tb_products/ |
| `raw_ext.tb_categories` | cdc/catalog/tb_categories/ |
| `raw_ext.tb_payment_types` | cdc/sales/tb_payment_types/ |
| `raw_ext.tb_delivery_types` | cdc/sales/tb_delivery_types/ |
| `raw_ext.tb_cities` | cdc/general/tb_cities/ |

Все источники используют бакет `emarket-raw`.

Outbox-события и служебная таблица Debezium Signal не входят в состав external tables.

### Определение external table

Пример `raw_ext.tb_orders`:

```sql
CREATE EXTERNAL TABLE raw_ext.tb_orders
(
    topic               text,
    "partition"         bigint,
    "offset"            bigint,
    kafka_timestamp_ms  bigint,
    ingested_at         timestamp,
    source_schema       text,
    source_table        text,
    operation           text,
    key_json            text,
    value_json          text
)
LOCATION (
    'pxf://emarket-raw/cdc/sales/tb_orders?PROFILE=s3:parquet&SERVER=minio'
)
FORMAT 'CUSTOM' (
    FORMATTER='pxfwritable_import'
);
```

Параметры LOCATION:

| Параметр | Назначение |
| --- | --- |
| `pxf://` | Протокол PXF |
| `emarket-raw` | MinIO bucket |
| `cdc/sales/tb_orders` | Префикс исходных объектов |
| `PROFILE=s3:parquet` | Чтение Parquet через S3 API |
| `SERVER=minio` | Именованная конфигурация подключения |

`partition` и `offset` заключены в двойные кавычки при обращении в SQL.

### Совместимость с Raw schema

Все external tables используют одинаковый набор технических полей.

| Raw / PyArrow | Greenplum |
| --- | --- |
| string | text |
| int64 | bigint |
| timestamp(us, UTC) | timestamp |

Raw Writer сериализует timestamps с использованием Parquet INT96 для совместимости с текущей конфигурацией PXF.

`ingested_at` представляет время UTC, но в Greenplum external table имеет тип `timestamp without time zone`.

Бизнес-атрибуты хранятся в `value_json` и разбираются на слое Staging.

Подробнее: [контракт Raw Writer](../raw_writer/README.md).

### Особенности чтения

External tables не содержат локальной копии Parquet.

При выполнении SQL-запроса PXF обращается к объектам, доступным по заданному префиксу MinIO.

Новые объекты становятся доступны последующим запросам без пересоздания external tables.

В Raw могут присутствовать повторно доставленные CDC-события. Дедупликация выполняется в dbt Intermediate Events.

Дата, час, Kafka partition и диапазон offsets включены в имя Parquet-файла. В текущем определении external tables эти атрибуты имени не используются для partition pruning.

### Проверка состава external tables

```sql
SELECT
    n.nspname,
    c.relname
FROM pg_exttable AS e
JOIN pg_class AS c
    ON c.oid = e.reloid
JOIN pg_namespace AS n
    ON n.oid = c.relnamespace
WHERE n.nspname = 'raw_ext'
ORDER BY c.relname;
```

Ожидается девять external tables.

### Проверка первоначальной загрузки

На исходном синтетическом наборе v2 при `scale=1`:

| External table | Строк |
| --- | ---: |
| tb_orders | 100 000 |
| tb_order_items | 252 935 |
| tb_order_status_history | 455 253 |
| tb_customers | 20 000 |
| tb_products | 5 000 |
| tb_categories | 20 |
| tb_payment_types | 3 |
| tb_delivery_types | 2 |
| tb_cities | 30 |
| Всего | 833 243 |

Эти значения соответствуют исходному состоянию PostgreSQL и применимы при завершённом initial snapshot, отсутствии новых CDC-событий и повторной доставки.

Для проверки актуального состояния используются модели Intermediate Current, а не количество физических Raw-записей.

## Схемы DWH

| Схема | Назначение | Создаётся |
| --- | --- | --- |
| raw_ext | External tables для CDC-источников | Init |
| staging | Разбор JSON и типизация | Init / dbt |
| intermediate | Events и Current State | dbt |
| core | Факты и измерения | Init / dbt |
| marts | Аналитические витрины | Init / dbt |
| restricted | Зарезервированная схема ограниченного доступа | Init |

В текущем аналитическом контуре реализованы 40 dbt-моделей.

Схема `restricted` не содержит отдельного реализованного PII pipeline.

## Физическое хранение

Greenplum использует распределённое хранение и выполнение SQL-запросов.

| Объект | Storage | Distribution | Compression |
| --- | --- | --- | --- |
| Core Dimensions | HEAP | REPLICATED | — |
| Core Facts | AOCO | HASH(order_id) | ZSTD 1 |
| mart_orders | AOCO | HASH(order_id) | ZSTD 1 |
| mart_order_items | AOCO | HASH(order_id) | ZSTD 1 |
| mart_sales_daily | AOCO | HASH(order_date_key) | ZSTD 1 |

Staging реализован через views и не содержит отдельной физической копии данных.

Партиционирование аналитических таблиц не используется.

### Distribution policy

Общий ключ распределения `order_id` позволяет размещать связанные строки фактов на одном сегменте.

Репликация небольших измерений обеспечивает локальную доступность справочных данных на каждом сегменте.

Для проверки фактической политики распределения:

```sql
SELECT
    n.nspname AS schema_name,
    c.relname AS table_name,
    pg_get_table_distributedby(c.oid) AS distribution
FROM gp_distribution_policy AS p
JOIN pg_class AS c
    ON c.oid = p.localoid
JOIN pg_namespace AS n
    ON n.oid = c.relnamespace
WHERE n.nspname IN ('core', 'marts')
ORDER BY
    n.nspname,
    c.relname;
```

### Проверка распределения строк

```sql
SELECT
    gp_segment_id,
    COUNT(*) AS row_count
FROM core.fct_order
GROUP BY gp_segment_id
ORDER BY gp_segment_id;
```

Для количественной оценки skew:

```sql
WITH segment_rows AS (
    SELECT
        gp_segment_id,
        COUNT(*) AS row_count
    FROM core.fct_order
    GROUP BY gp_segment_id
)
SELECT
    MIN(row_count) AS min_rows,
    MAX(row_count) AS max_rows,
    AVG(row_count)::numeric(20, 2) AS avg_rows,
    ROUND(
        MAX(row_count)::numeric / NULLIF(AVG(row_count), 0),
        4
    ) AS max_to_avg_ratio
FROM segment_rows;
```

Коэффициент, близкий к 1, указывает на равномерное распределение количества строк среди участвующих сегментов.

Равномерное распределение строк не исключает skew на уровне отдельных операций execution plan. При проверке необходимо также учитывать сегменты, не содержащие строк.

### Размер таблиц

```sql
SELECT
    n.nspname AS schema_name,
    c.relname AS table_name,
    pg_size_pretty(
        pg_total_relation_size(c.oid)
    ) AS total_size
FROM pg_class AS c
JOIN pg_namespace AS n
    ON n.oid = c.relnamespace
WHERE n.nspname IN ('core', 'marts')
  AND c.relkind = 'r'
ORDER BY pg_total_relation_size(c.oid) DESC;
```

### Execution plans

Пример диагностики соединения фактов:

```sql
EXPLAIN ANALYZE
SELECT
    o.order_id,
    SUM(i.line_amount) AS order_amount
FROM core.fct_order AS o
JOIN core.fct_order_item AS i
    ON i.order_id = o.order_id
GROUP BY o.order_id;
```

При анализе плана необходимо учитывать:

- Redistribute Motion — перераспределение строк между сегментами;
- Broadcast Motion — передача строк на все участвующие сегменты;
- Gather Motion — сбор результатов;
- фактическое количество строк;
- время выполнения отдельных операторов;
- распределение нагрузки между сегментами;
- объём памяти и операции spill.

Выбор физического дизайна основан на выполненных экспериментах с distribution policy, HEAP, AOCO и компрессией ZSTD.

Результаты измерений и их ограничения описаны в [физическом дизайне DWH](../docs/dwh/physical-design.md).

## Управление доступом

Для SQL-трансформаций и BI используются разные роли.

| Роль | Назначение |
| --- | --- |
| gpadmin | Администрирование Greenplum и выполнение dbt |
| bi_reader | Чтение аналитических витрин через Superset |

Роль `bi_reader` создаётся с параметрами:

```sql
CREATE ROLE bi_reader
    LOGIN
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE;
```

Привилегии:

```sql
GRANT CONNECT ON DATABASE emarket_dwh TO bi_reader;

GRANT USAGE ON SCHEMA marts TO bi_reader;

GRANT SELECT ON ALL TABLES IN SCHEMA marts TO bi_reader;
```

Доступ к остальным прикладным схемам DWH явно не предоставляется.

Общие привилегии роли PUBLIC в рамках bootstrap не изменяются.

### Привилегии после пересборки dbt

dbt пересоздаёт материализованные таблицы. Однократного назначения SELECT существующим объектам недостаточно для сохранения доступа при последующих пересборках.

Для таблиц, создаваемых пользователем `gpadmin`, используются default privileges:

```sql
ALTER DEFAULT PRIVILEGES FOR ROLE gpadmin
    IN SCHEMA marts
    GRANT SELECT ON TABLES TO bi_reader;
```

При изменении владельца моделей default privileges необходимо пересмотреть.

### Установка пароля

Пароль роли задаётся скриптом `05_set_bi_reader_password.sh` из переменной `BI_READER_PASSWORD`.

Если переменная отсутствует, установка пароля пропускается.

Для существующего Greenplum volume:

```bash
docker compose exec -T -u gpadmin greenplum \
    bash /docker-entrypoint-initdb.d/05_set_bi_reader_password.sh
```

Контейнер должен иметь актуальное значение переменной окружения. Изменение `.env` не обновляет окружение уже созданного контейнера.

### Проверка привилегий

```sql
SELECT
    has_database_privilege(
        'bi_reader',
        'emarket_dwh',
        'CONNECT'
    ) AS can_connect,
    has_schema_privilege(
        'bi_reader',
        'marts',
        'USAGE'
    ) AS can_use_marts,
    has_schema_privilege(
        'bi_reader',
        'marts',
        'CREATE'
    ) AS can_create_objects;
```

Ожидаемые значения:

| Privilege | Result |
| --- | --- |
| can_connect | true |
| can_use_marts | true |
| can_create_objects | false |

Проверка прав на витрины:

```sql
SELECT
    table_name,
    has_table_privilege(
        'bi_reader',
        format('%I.%I', table_schema, table_name),
        'SELECT'
    ) AS can_select,
    has_table_privilege(
        'bi_reader',
        format('%I.%I', table_schema, table_name),
        'INSERT'
    ) AS can_insert,
    has_table_privilege(
        'bi_reader',
        format('%I.%I', table_schema, table_name),
        'UPDATE'
    ) AS can_update,
    has_table_privilege(
        'bi_reader',
        format('%I.%I', table_schema, table_name),
        'DELETE'
    ) AS can_delete
FROM information_schema.tables
WHERE table_schema = 'marts'
ORDER BY table_name;
```

Ожидается разрешение SELECT и отсутствие прав INSERT, UPDATE, DELETE.

Права `bi_reader` проверены после пересборки витрин через dbt.

## Подключение

### Через SQL-клиент

Параметры подключения с хоста:

| Параметр | Значение |
| --- | --- |
| Host | localhost |
| Port | 5436 |
| Database | emarket_dwh |
| User | gpadmin |
| Password | GREENPLUM_PASSWORD |

Внутри Docker Compose:

| Параметр | Значение |
| --- | --- |
| Host | greenplum |
| Port | 5432 |
| Database | emarket_dwh |

Superset использует роль `bi_reader`.

### Через psql

```bash
docker compose exec -u gpadmin greenplum \
    /usr/local/greenplum-db/bin/psql \
    -d emarket_dwh
```

## Диагностика

### Активные запросы

```sql
SELECT
    pid,
    usename,
    application_name,
    state,
    query_start,
    clock_timestamp() - query_start AS query_duration,
    query
FROM pg_stat_activity
WHERE datname = 'emarket_dwh'
  AND state = 'active'
  AND pid <> pg_backend_pid()
ORDER BY query_start;
```

Запрос позволяет определить активные пользовательские сессии, включая длительные SQL-трансформации dbt и запросы BI.

### Состояние блокировок

```sql
SELECT
    a.pid,
    a.usename,
    a.state,
    l.locktype,
    l.mode,
    l.granted,
    l.relation::regclass AS relation_name,
    a.query
FROM pg_locks AS l
JOIN pg_stat_activity AS a
    ON a.pid = l.pid
WHERE a.datname = 'emarket_dwh'
  AND NOT l.granted
ORDER BY a.query_start;
```

Запрос показывает ожидающие блокировки, доступные через системные представления текущего подключения. Он не заменяет полную диагностику распределённых блокировок Greenplum.

### Проверка оптимизатора

```sql
SHOW optimizer;
```

При сравнении execution plans необходимо учитывать используемый оптимизатор: GPORCA или PostgreSQL planner.

### Использование диска

```bash
docker compose exec greenplum df -h /data

docker compose exec greenplum du -sh /data
```

Каталог `/data` расположен в persistent volume Greenplum.

### Логи контейнера

```bash
docker compose logs --tail=200 greenplum
```

Дополнительная диагностика выполняется по логам coordinator, segments и PXF.

## Восстановление bootstrap

При первоначальном развёртывании был обнаружен сбой:

```text
02_configure_pxf.sh: bad interpreter: Permission denied
```

Greenplum и PXF были запущены, но последующий скрипт создания external tables не выполнился.

Повторный запуск контейнера не восполнил пропущенные init-скрипты.

### Проверка

Перед восстановлением проверить:

- доступность Greenplum;
- состояние PXF;
- наличие расширения pxf;
- наличие external tables в raw_ext;
- доступность MinIO и Parquet-объектов;
- наличие роли bi_reader и её привилегий.

### Восстановление конфигурации PXF

Из корня проекта:

```bash
docker compose exec -T -u gpadmin greenplum \
    bash -lc \
    'bash /docker-entrypoint-initdb.d/02_configure_pxf.sh'
```

Явный запуск через bash позволяет выполнить скрипт без прямого исполнения файла из bind mount.

### Создание external tables

На стенде без зависимых dbt-моделей:

```bash
docker compose exec -T -u gpadmin greenplum \
    /usr/local/greenplum-db/bin/psql \
    -v ON_ERROR_STOP=1 \
    -d emarket_dwh \
    -f /docker-entrypoint-initdb.d/03_create_raw_external.sql
```

Скрипт содержит `DROP EXTERNAL TABLE IF EXISTS`.

Не следует выполнять его без предварительной проверки на действующем DWH: external tables могут иметь зависимости со стороны Staging views.

Использование DROP CASCADE в штатной процедуре восстановления не предусмотрено.

### Восстановление BI-роли

При необходимости:

```bash
docker compose exec -T -u gpadmin greenplum \
    /usr/local/greenplum-db/bin/psql \
    -v ON_ERROR_STOP=1 \
    -d emarket_dwh \
    -f /docker-entrypoint-initdb.d/04_create_bi_reader.sql
```

Установка пароля:

```bash
docker compose exec -T -u gpadmin greenplum \
    bash /docker-entrypoint-initdb.d/05_set_bi_reader_password.sh
```

После восстановления проверить наличие всех девяти external tables и выполнить контрольные запросы:

```sql
SELECT COUNT(*)
FROM raw_ext.tb_order_status_history;

SELECT COUNT(*)
FROM raw_ext.tb_cities;
```

Ручное восстановление настройки PXF и external tables проверено.

Автоматический bootstrap требует отдельной проверки на новом Greenplum volume.

## Ошибки чтения PXF

При плановом обновлении DWH через Airflow наблюдалась ошибка:

```text
transfer error (18): Transferred a partial file
CONTEXT: External table tb_orders
```

Сбой произошёл при выполнении модели `int_orders_events`.

Первая попытка dbt build завершилась с ошибкой:

```text
PASS=278 WARN=0 ERROR=1 SKIP=199 TOTAL=478
```

Airflow выполнил повторную попытку, которая завершилась успешно.

Ошибка совпала с переходом хоста macOS в режим сна. Точная причина нарушения передачи данных между PXF и MinIO отдельно не подтверждена.

Конфигурация PXF и Greenplum после инцидента не изменялась.

При повторении ошибки необходимо проверить:

- доступность MinIO из контейнера Greenplum;
- состояние PXF;
- доступность объектов по соответствующему префиксу;
- логи PXF и Greenplum;
- сетевое состояние Docker;
- состояние хоста и доступность ресурсов.

Успешный retry подтверждает восстановление выполнения в проверенном сценарии, но не гарантирует устранение первопричины.

Подробнее: [интеграционное тестирование](../docs/testing/end-to-end.md).

## Запуск аналитических моделей

После завершения bootstrap Greenplum и первоначальной доставки CDC:

```bash
docker compose run --rm dbt dbt debug

docker compose run --rm dbt dbt build
```

Полная сборка на контрольном наборе включает:

- 9 view models;
- 31 table models;
- 438 data tests.

Подтверждённый результат:

```text
PASS=478 WARN=0 ERROR=0 SKIP=0 TOTAL=478
```

После первоначальной сборки периодическое обновление выполняется через Airflow.

Greenplum не управляет расписанием обновления моделей самостоятельно.

## Хранение и восстановление данных

Данные Greenplum сохраняются в volume `greenplum_data`.

При обычной остановке или пересоздании контейнера volume сохраняется.

```bash
docker compose stop greenplum
```

Исходная CDC-история хранится отдельно в MinIO. При наличии полной необходимой Raw-истории аналитические модели могут быть восстановлены повторной инициализацией Greenplum и выполнением dbt build.

Для восстановления необходимы:

- доступный MinIO с Raw-данными;
- согласованная конфигурация PXF;
- external tables;
- исходный dbt-проект;
- необходимые роли и привилегии.
