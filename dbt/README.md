# dbt

SQL-трансформации аналитического контура emarket в Greenplum.

dbt выполняет преобразование CDC-событий из Raw, дедупликацию, восстановление актуального состояния сущностей, построение фактов, измерений и аналитических витрин.

## Конфигурация

| Компонент | Значение |
| --- | --- |
| Python | 3.13 |
| dbt-core | 1.8.2 |
| dbt-greenplum | 1.8.2 |
| Greenplum | 6.27.1 |
| PXF | 6.10.1 |
| Database | emarket_dwh |
| Profile | emarket |
| Target | dev |
| Threads | 4 |
| Orchestration | Apache Airflow 3.4.0 |

Версия dbt-core и commit SHA адаптера Greenplum зафиксированы в `requirements.txt`:

```text
dbt-core==1.8.2
dbt-greenplum @ git+https://github.com/Broadcom/dbt-greenplum.git@b9cc89aebd777e4a8ce41ce1f1b6f740a1390691
```

Файл используется при сборке отдельного Docker-образа dbt и Python-окружения dbt внутри Airflow.

## Структура проекта

```text
dbt/
├── Dockerfile
├── README.md
├── requirements.txt
├── dbt_project.yml
├── profiles.yml
├── macros/
│   ├── cdc_prepare.sql
│   ├── cdc_metadata_columns.sql
│   ├── cdc_deduplicate.sql
│   ├── cdc_current_state.sql
│   └── generate_schema_name.sql
├── models/
│   ├── staging/
│   ├── intermediate/
│   ├── core/
│   │   ├── dimensions/
│   │   └── facts/
│   └── marts/
└── tests/
```

| Файл или каталог | Назначение |
| --- | --- |
| `dbt_project.yml` | Конфигурация проекта, схем, материализации и физического хранения |
| `profiles.yml` | Подключение к Greenplum |
| `requirements.txt` | Зависимости Python |
| `macros/` | Переиспользуемые SQL-преобразования |
| `models/` | SQL-модели и YAML-описания |
| `tests/` | Singular data tests |
| `target/` | Артефакты выполнения dbt |
| `logs/` | Логи локальных запусков |

Каталоги `target/` и `logs/` исключены из Git.

## Архитектура

```text
MinIO / Parquet
       |
       v
Raw External Tables (PXF)
       |
       v
Staging
       |
       v
Intermediate Events
       |
       v
Intermediate Current
       |
       v
Core Dimensions / Facts
       |
       v
Data Marts
       |
       v
Apache Superset
```

dbt выполняет SQL-трансформации внутри Greenplum. Данные не выгружаются в Python для обработки.

CDC-доставка из PostgreSQL в MinIO выполняется независимо от dbt.

Зависимости моделей определяются через `source()` и `ref()`. dbt строит DAG зависимостей и определяет порядок выполнения моделей и связанных тестов.

## Bootstrap

### Предварительные условия

Перед первоначальной сборкой DWH необходимо:

1. Инициализировать PostgreSQL и загрузить исходные данные.
2. Запустить Kafka, Debezium, MinIO и Raw Writer.
3. Дождаться завершения Debezium Initial Snapshot.
4. Дождаться обработки накопленных Kafka-событий.
5. Инициализировать Greenplum и PXF.
6. Проверить доступность Parquet через external tables.

Подробнее: [Raw Writer](../raw_writer/README.md) и [Kafka](../kafka/README.md).

### Bootstrap Greenplum

Greenplum развёрнут отдельным сервисом Docker Compose.

```bash
docker compose up -d greenplum
docker compose logs -f greenplum
```

При инициализации нового Greenplum volume выполняются скрипты из `greenplum/init/`.

| Скрипт | Назначение |
| --- | --- |
| `01_create_dwh_schemas.sql` | Создание схем staging, core, marts и restricted |
| `02_configure_pxf.sh` | Настройка PXF server для MinIO |
| `03_create_raw_external.sql` | Создание схемы raw_ext и девяти external tables |
| `04_create_bi_reader.sql` | Создание BI-роли и настройка привилегий |
| `05_set_bi_reader_password.sh` | Установка пароля BI-роли |

Конфигурация подключения PXF к MinIO хранится в:

```text
greenplum/pxf/servers/minio/
├── core-site.xml
└── minio-site.xml
```

Скрипт `02_configure_pxf.sh` копирует конфигурацию в `${PXF_BASE}/servers/minio/` и выполняет `pxf cluster sync`.

External tables используют профиль `s3:parquet` и PXF server `minio`.

Пример расположения данных:

```text
pxf://emarket-raw/cdc/sales/tb_orders?PROFILE=s3:parquet&SERVER=minio
```

Raw-данные физически остаются в MinIO. External tables предоставляют SQL-интерфейс для их чтения.

Init-скрипты Greenplum выполняются при первоначальной инициализации volume. Изменение SQL-файлов не приводит к их автоматическому повторному выполнению в существующем кластере.

При чистом развёртывании ранее наблюдалась ошибка выполнения `02_configure_pxf.sh`. Порядок восстановления приведён в [архитектурной документации](../docs/architecture.md#bootstrap-greenplum).

### Проверка Raw

Перед первоначальным запуском dbt проверить наличие external tables:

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

Проверка чтения Parquet:

```sql
SELECT COUNT(*)
FROM raw_ext.tb_orders;

SELECT COUNT(*)
FROM raw_ext.tb_order_status_history;

SELECT COUNT(*)
FROM raw_ext.tb_cities;
```

Для исходного snapshot при отсутствии новых событий и повторной доставки ожидаются 100000, 455253 и 30 строк соответственно.

### Первоначальная сборка dbt

Из корня проекта:

```bash
docker compose build dbt

docker compose run --rm dbt dbt debug

docker compose run --rm dbt dbt build
```

dbt создаёт отсутствующие схемы моделей и выполняет сборку согласно графу зависимостей.

Схема `intermediate` создаётся средствами dbt и не входит в первоначальный список схем Greenplum bootstrap.

Результат успешной полной сборки на контрольном наборе:

```text
PASS=478 WARN=0 ERROR=0 SKIP=0 TOTAL=478
```

После первоначальной сборки можно запускать Superset и активировать периодическое обновление DWH через Airflow.

## Подключение к Greenplum

Профиль определён в `profiles.yml`:

```yaml
emarket:
  target: dev

  outputs:
    dev:
      type: greenplum
      host: greenplum
      port: 5432
      user: gpadmin
      password: "{{ env_var('GREENPLUM_PASSWORD') }}"
      dbname: emarket_dwh
      schema: staging
      threads: 4
```

Пароль передаётся через переменную окружения `GREENPLUM_PASSWORD` и не хранится в Git.

Подключение выполняется под `gpadmin`, который является владельцем создаваемых аналитических моделей.

Максимальное количество потоков выполнения dbt — 4. Фактический параллелизм зависит от графа зависимостей моделей.

### Именование схем

Стандартное поведение dbt при использовании custom schema переопределено макросом `generate_schema_name`.

```jinja
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
```

В результате модели создаются непосредственно в схемах:

```text
staging
intermediate
core
marts
```

Префикс target schema не добавляется.

Текущая конфигурация рассчитана на один аналитический контур. При использовании нескольких независимых окружений необходимо обеспечить изоляцию схем или баз данных.

## Слои DWH

| Слой | Материализация | Количество моделей |
| --- | --- | ---: |
| Raw | External table | 9 источников |
| Staging | View | 9 |
| Intermediate Events | Table | 9 |
| Intermediate Current | Table | 9 |
| Core Dimensions | Table | 7 |
| Core Facts | Table | 3 |
| Data Marts | Table | 3 |
| Всего моделей dbt | | 40 |

Raw external tables не входят в количество моделей dbt.

### Raw

Источники объявлены в `models/staging/_sources.yml`.

| External table | Исходная таблица PostgreSQL |
| --- | --- |
| `raw_ext.tb_orders` | `sales.tb_orders` |
| `raw_ext.tb_order_items` | `sales.tb_order_items` |
| `raw_ext.tb_order_status_history` | `sales.tb_order_status_history` |
| `raw_ext.tb_customers` | `customer.tb_customers` |
| `raw_ext.tb_products` | `catalog.tb_products` |
| `raw_ext.tb_categories` | `catalog.tb_categories` |
| `raw_ext.tb_payment_types` | `sales.tb_payment_types` |
| `raw_ext.tb_delivery_types` | `sales.tb_delivery_types` |
| `raw_ext.tb_cities` | `general.tb_cities` |

Все источники имеют общую структуру Raw-записи. Бизнес-атрибуты находятся внутри `value_json`, ключ исходной строки — в `key_json`.

### Staging

Staging выполняет разбор Debezium CDC envelope и приведение исходных атрибутов к SQL-типам.

Основные операции:

- исключение tombstone records;
- извлечение бизнес-атрибутов из `after`;
- восстановление первичного ключа при DELETE;
- приведение числовых значений, дат и идентификаторов к целевым типам;
- извлечение метаданных Kafka и PostgreSQL WAL.

Поддерживаются CDC-операции:

| Operation | Назначение |
| --- | --- |
| `r` | Snapshot read |
| `c` | INSERT |
| `u` | UPDATE |
| `d` | DELETE |

При DELETE поле `after` отсутствует. Первичный ключ восстанавливается из Kafka key.

Например, для заказа:

```sql
COALESCE(
    (row_data ->> 'order_id')::bigint,
    (key_json ->> 'order_id')::bigint
) AS order_id
```

Для позиции заказа восстанавливаются обе части составного ключа: `order_id` и `line_number`.

DELETE-события сохраняются в Staging и Intermediate Events, поскольку они необходимы для восстановления актуального состояния.

Tombstone records с NULL value исключаются.

### Intermediate Events

Содержит дедуплицированную историю CDC-событий.

Raw Writer использует at-least-once delivery, поэтому одна Kafka-запись может присутствовать в нескольких Parquet-объектах.

Логический идентификатор события:

```text
(topic, kafka_partition, kafka_offset)
```

Дедупликация выполняется через оконную функцию:

```sql
ROW_NUMBER() OVER (
    PARTITION BY topic, kafka_partition, kafka_offset
    ORDER BY ingested_at DESC
)
```

Сохраняется запись с `row_num = 1`.

При повторной доставке выбирается запись с наиболее поздним `ingested_at`. Бизнес-содержимое повторов одного Kafka-события должно совпадать.

Дедупликация не выполняется по бизнес-ключу: необходимо сохранить все различные изменения одной сущности.

### Intermediate Current

Содержит актуальное состояние исходных сущностей.

Для каждого бизнес-ключа выбирается последнее CDC-событие:

```sql
ROW_NUMBER() OVER (
    PARTITION BY order_id
    ORDER BY kafka_offset DESC
)
```

После определения последнего события исключаются удалённые сущности:

```sql
WHERE row_num = 1
  AND cdc_operation <> 'd'
```

Порядок выполнения этих операций важен. Если исключить DELETE до выбора последнего события, ранее удалённая сущность может ошибочно появиться в Current State.

Для позиции заказа используется составной ключ:

```sql
PARTITION BY order_id, line_number
```

Kafka offset сравним только в пределах одной партиции. Поэтому восстановление Current State требует, чтобы события одного бизнес-ключа находились в одной Kafka partition.

Этот контракт проверяется отдельными dbt data tests.

Например:

```sql
SELECT
    order_id,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_orders_events') }}
GROUP BY order_id
HAVING COUNT(DISTINCT kafka_partition) > 1
```

Изменение числа партиций, пересоздание топика или сброс offsets при сохранении прежней Raw-истории могут нарушить корректность восстановления.

### Пример восстановления состояния

| Kafka offset | CDC operation | Status |
| ---: | --- | --- |
| 100 | c | waiting_for_payment |
| 101 | u | paid |
| 101 | u | paid |
| 102 | u | processing |
| 103 | u | completed |

В Raw присутствуют пять записей.

Intermediate Events содержит четыре уникальных события после дедупликации.

Intermediate Current содержит одну запись со статусом `completed`.

Если позднее поступит DELETE с offset 104, событие останется в Intermediate Events, а соответствующая сущность будет исключена из Current.

## Макросы

Общая логика CDC вынесена в переиспользуемые Jinja-макросы.

| Макрос | Назначение |
| --- | --- |
| `cdc_prepare` | Разбор Raw envelope, исключение tombstones, извлечение метаданных |
| `cdc_metadata_columns` | Общий список технических полей CDC |
| `cdc_deduplicate` | Дедупликация событий |
| `cdc_current_state` | Восстановление актуального состояния |
| `generate_schema_name` | Управление именованием схем |

Макросы позволяют использовать единый алгоритм для сущностей с различным составом бизнес-атрибутов.

Например, модель `int_customers_events`:

```sql
{{ cdc_deduplicate(
    ref('stg_customers'),
    [
        'customer_id',
        'gender',
        'is_blocked',
        'is_email_verified',
        'is_phone_verified',
        'created_at',
        'updated_at'
    ]
) }}
```

Модель `int_customers_current`:

```sql
{{ cdc_current_state(
    ref('int_customers_events'),
    [
        'customer_id',
        'gender',
        'is_blocked',
        'is_email_verified',
        'is_phone_verified',
        'created_at',
        'updated_at'
    ],
    [
        'customer_id'
    ]
) }}
```

Макрос Current State принимает список ключевых полей, поэтому может использоваться для сущностей с составными ключами.

Модели заказов, позиций и истории статусов сохраняют явную SQL-реализацию алгоритмов CDC. Остальные источники используют общие макросы.

### Метаданные CDC

В Intermediate сохраняются:

| Поле | Назначение |
| --- | --- |
| `ingested_at` | Время формирования Raw-записи |
| `topic` | Kafka topic |
| `kafka_partition` | Kafka partition |
| `kafka_offset` | Kafka offset |
| `cdc_operation` | Тип операции |
| `kafka_timestamp_ms` | Timestamp Kafka message |
| `source_lsn` | PostgreSQL WAL LSN |
| `source_ts_ms` | Timestamp источника из Debezium |
| `debezium_ts_ms` | Время обработки события Debezium |
| `key_json` | Исходный Kafka key |

Эти поля используются для диагностики доставки, дедупликации и контроля порядка событий.

## Core

Core реализован в виде fact constellation: три факта используют семь согласованных измерений.

### Dimensions

| Модель | Grain | Ключ |
| --- | --- | --- |
| `dim_date` | Календарный день | date_key |
| `dim_customer` | Покупатель | customer_id |
| `dim_product` | Товар | product_id |
| `dim_city` | Город | city_id |
| `dim_payment_type` | Способ оплаты | payment_type_id |
| `dim_delivery_type` | Способ доставки | delivery_type_id |
| `dim_order_status` | Статус заказа | status_key |

Измерения исходных сущностей строятся на основе Intermediate Current и отражают актуальные значения атрибутов (SCD Type 1).

`dim_date` формируется через `generate_series` за период с 2020-01-01 по 2030-12-31 включительно.

`dim_order_status` формируется из статического SQL-справочника.

`dim_product` объединяет данные товаров и категорий. Корневая категория определяется через рекурсивный CTE.

`dim_city` содержит координаты и часовой пояс города, необходимые для географической аналитики и расчёта локального времени заказа.

Персональные данные клиентов, исключённые Debezium, отсутствуют в измерении `dim_customer`.

### Facts

| Модель | Grain | Логический ключ |
| --- | --- | --- |
| `fct_order` | Один заказ | order_id |
| `fct_order_item` | Одна позиция заказа | order_id, line_number |
| `fct_order_status_event` | Один переход статуса | order_status_history_id |

#### fct_order

Содержит актуальное состояние заказа и агрегированные показатели:

- количество позиций;
- количество единиц товара;
- стоимость заказа;
- текущий статус;
- даты создания, оплаты, обработки, завершения и отмены;
- длительность отдельных этапов жизненного цикла.

Стоимость заказа рассчитывается на основе текущих товарных позиций:

```sql
SUM(quantity * unit_price)
```

Контрольные точки жизненного цикла определяются по истории статусов. Для каждого статуса используется время первого соответствующего события.

Агрегации позиций и истории выполняются до соединения с заголовком заказа. Это предотвращает размножение строк и искажение сумм.

#### fct_order_item

Содержит одну строку на товарную позицию заказа.

Стоимость позиции:

```sql
(quantity * unit_price)::numeric(20, 2)
```

Атрибуты заказа и текущий статус добавляются из актуального состояния заголовка заказа и справочника статусов.

#### fct_order_status_event

Содержит события жизненного цикла заказа с предыдущим и текущим статусами.

Grain определяется исходным `order_status_history_id`.

Хронология жизненного цикла восстанавливается по времени изменения статуса и идентификатору события.

Kafka offsets разных событий истории нельзя использовать как общий порядок переходов одного заказа, поскольку ключом Kafka является идентификатор строки истории, а не идентификатор заказа.

В текущих витринах отдельный факт истории статусов напрямую не используется. Он участвует в проверках согласованности жизненного цикла заказа.

Подробнее: [логическая модель DWH](../docs/dwh/logical-model.md).

## Data Marts

| Модель | Grain | Основное назначение |
| --- | --- | --- |
| `mart_orders` | Один заказ | KPI, покупатели, география, оплата, доставка, исполнение |
| `mart_order_items` | Одна позиция заказа | Товары, категории, бренды, GMV, количество проданных единиц |
| `mart_sales_daily` | День × город | Предварительная агрегация аддитивных показателей |

### Зависимости

```text
fct_order + dimensions
          |
          v
      mart_orders
          |
          |--------------------|
          |                    |
          v                    v
mart_order_items        mart_sales_daily
          ^
          |
fct_order_item + dim_product
```

`mart_orders` денормализует факты заказов и необходимые измерения.

`mart_order_items` переиспользует аналитические атрибуты `mart_orders` и добавляет товарные характеристики из `dim_product`.

`mart_sales_daily` агрегирует показатели заказов по дате и городу.

### Семантика показателей

GMV учитывает стоимость товарных позиций завершённых заказов.

```sql
CASE
    WHEN status_code = 'completed'
        THEN order_amount
    ELSE 0
END
```

Уникальные покупатели и перцентили рассчитываются на детальных данных.

AOV и доли рассчитываются как отношение агрегированных числителей и знаменателей. Средние значения дневных AOV без учёта весов не используются.

Дата создания заказа для календарной аналитики определяется в часовом поясе Europe/Moscow.

Для heatmap активности дополнительно рассчитываются локальный час и день недели с использованием часового пояса города заказа.

Подробнее: [BI design](../docs/dwh/bi-design.md).

## Физический дизайн

Параметры материализации и хранения определены в `dbt_project.yml` и конфигурациях отдельных моделей.

| Слой | Materialization | Storage | Distribution | Compression |
| --- | --- | --- | --- | --- |
| Staging | view | — | — | — |
| Intermediate | table | По умолчанию | По умолчанию | По умолчанию |
| Core Dimensions | table | HEAP | REPLICATED | — |
| Core Facts | table | AOCO | HASH(order_id) | ZSTD 1 |
| mart_orders | table | AOCO | HASH(order_id) | ZSTD 1 |
| mart_order_items | table | AOCO | HASH(order_id) | ZSTD 1 |
| mart_sales_daily | table | AOCO | HASH(order_date_key) | ZSTD 1 |

Факты распределяются по `order_id`, что позволяет выполнять colocated JOIN между заказами, позициями и событиями статусов.

Измерения реплицируются на все primary segments. Это позволяет соединять их с фактами без перераспределения измерений между сегментами.

Для фактов и витрин используется append-optimized column-oriented storage с компрессией ZSTD level 1.

Партиционирование таблиц не используется.

Выбор физической конфигурации основан на проверках distribution skew, execution plans, размера таблиц и стоимости агрегаций.

Результаты экспериментов приведены в [физическом дизайне DWH](../docs/dwh/physical-design.md).

## Стратегия обновления

Все модели Intermediate, Core и Marts материализуются как `table`.

При обычном запуске:

```bash
dbt build
```

таблицы пересчитываются целиком из доступных исходных данных.

Флаг `--full-refresh` для текущих моделей не требуется. Инкрементальных dbt-моделей в проекте нет.

Полный пересчёт включает:

1. Чтение накопленной CDC-истории.
2. Дедупликацию событий.
3. Восстановление Current State.
4. Пересчёт измерений и фактов.
5. Пересчёт витрин.
6. Выполнение data tests.

Фактический порядок выполнения определяется dbt DAG. Независимые модели могут выполняться параллельно.

При повторном запуске на неизменном наборе Raw-событий ожидается совпадение бизнес-содержимого моделей.

Отдельный watermark для dbt не хранится. Модели читают доступные данные Raw во время выполнения запросов.

## Data quality

Контроль качества реализован через generic и singular data tests.

Generic tests определены в YAML-файлах моделей:

- `not_null`;
- `unique`;
- `relationships`;
- `accepted_values`.

Singular tests находятся в каталоге `tests/` и представляют SQL-запросы, возвращающие строки, нарушающие проверяемое условие.

Пустой результат соответствует успешной проверке.

### Классификация singular tests

Имена singular tests отражают проверяемую модель и тип проверки.

Шаблон имени:

```text
test_<model_name>_<check_type>.sql
```

| Суффикс | Назначение |
| --- | --- |
| `_required_fields` | Проверка обязательных бизнес-атрибутов CDC-событий для операций `r`, `c`, `u`. DELETE исключается из проверки, поскольку не содержит полного состояния строки. |
| `_unique` | Проверка уникальности логического ключа модели или идентификатора CDC-события. |
| `_single_partition` | Проверка принадлежности всех событий одного бизнес-ключа одной Kafka partition. Необходима для корректного восстановления Current State по offset. |
| `_valid_values` | Проверка допустимых значений атрибутов, диапазонов и бизнес-ограничений. |
| `_key_coverage` | Двусторонняя сверка ключей измерения с Intermediate Current. Выявляет отсутствующие и лишние ключи. |
| `_coverage` | Проверка покрытия календарного диапазона или наличия используемых статусов в соответствующем измерении. |
| `_reachable` | Проверка достижимости всех категорий от корневых элементов иерархии. |
| `_consistency` | Проверка согласованности атрибутов между связанными моделями. |
| `_reconciliation` | Сверка состава строк, атрибутов и расчётных показателей между моделями. |
| `_local_time` | Проверка преобразования времени создания заказа в локальное время города, расчёта часа и дня недели. |

### Reconciliation tests

Reconciliation tests проверяют сохранение данных при переходе между слоями DWH и корректность расчётных показателей.

| Группа | Назначение |
| --- | --- |
| `_source_reconciliation` | Сверка модели с её источником: наличие строк с обеих сторон, соответствие ключей, атрибутов и показателей. |
| `_measures_reconciliation` | Сверка количества позиций, количества единиц товара и стоимости заказа с агрегированными данными факта позиций. |
| `_lifecycle_reconciliation` | Сверка текущего статуса заказа, контрольных дат и длительности этапов с историей статусов. |
| `_header_reconciliation` | Сверка агрегированных показателей товарных позиций с показателями заголовка заказа. |

Для двусторонней сверки используются `FULL JOIN` и проверка отсутствующих ключей. Для сравнения nullable-атрибутов применяется `IS DISTINCT FROM`.

Тесты возвращают ключи строк, для которых обнаружено нарушение. Успешная проверка не возвращает строк.

Reconciliation между моделями DWH не заменяет сверку с операционной базой PostgreSQL.

### Покрытие тестами

| Тип тестов | Количество |
| --- | ---: |
| Generic data tests | 377 |
| Singular data tests | 61 |
| Всего | 438 |

SQL-код singular tests, зависимости и скомпилированные запросы доступны в dbt Docs.

### Staging и Intermediate

Проверяются:

- обязательные бизнес-ключи и технические поля;
- допустимые значения атрибутов;
- уникальность CDC-событий;
- принадлежность событий одного бизнес-ключа одной Kafka partition;
- уникальность актуального состояния;
- корректность иерархии категорий.

Примеры тестов:

```text
test_int_orders_events_required_fields.sql
test_int_orders_events_unique.sql
test_int_orders_events_single_partition.sql
test_int_order_items_current_unique.sql
test_int_categories_current_reachable.sql
```

### Core

Проверяются:

- уникальность логических ключей фактов и измерений;
- покрытие ключей измерениями;
- отсутствие потери или дублирования позиций;
- соответствие фактов Intermediate Current;
- согласованность заголовков заказов и товарных позиций;
- соответствие текущего статуса истории переходов;
- корректность дат и длительности жизненного цикла;
- сверка денежных и количественных показателей.

Примеры:

```text
test_dim_product_key_coverage.sql
test_dim_city_key_coverage.sql
test_fct_order_source_reconciliation.sql
test_fct_order_measures_reconciliation.sql
test_fct_order_lifecycle_reconciliation.sql
test_fct_order_item_source_reconciliation.sql
test_fct_order_status_event_source_reconciliation.sql
```

### Marts

Проверяются:

- уникальность grain витрин;
- сохранение количества строк относительно исходных фактов;
- согласованность атрибутов заказа;
- допустимые значения показателей;
- корректность локального времени;
- соответствие предварительно агрегированных показателей детальной витрине.

Примеры:

```text
test_mart_orders_source_reconciliation.sql
test_mart_orders_valid_values.sql
test_mart_orders_local_time.sql
test_mart_order_items_unique.sql
test_mart_order_items_header_reconciliation.sql
test_mart_sales_daily_unique.sql
test_mart_sales_daily_source_reconciliation.sql
```

Для сравнения nullable-значений в reconciliation tests используется `IS DISTINCT FROM`.

## Ручной запуск

Команды выполняются из корня проекта.

Отдельный сервис `dbt` предназначен для разработки, диагностики и первоначальной сборки DWH.

### Основные команды

Компиляция SQL:

```bash
docker compose run --rm dbt dbt compile
```

Полная сборка:

```bash
docker compose run --rm dbt dbt build
```

Пересчёт моделей без выполнения отдельного набора data tests:

```bash
docker compose run --rm dbt dbt run
```

Запуск data tests:

```bash
docker compose run --rm dbt dbt test
```

Получение списка моделей:

```bash
docker compose run --rm dbt \
    dbt ls --resource-type model
```

### Выборочное выполнение

| Selector | Назначение |
| --- | --- |
| `mart_orders` | Указанная модель |
| `+mart_orders` | Модель и её upstream-зависимости |
| `mart_orders+` | Модель и её downstream-зависимости |
| `+mart_orders+` | Модель, её upstream и downstream |
| `path:models/core` | Модели Core |

Например, сборка витрины заказов и её upstream-зависимостей:

```bash
docker compose run --rm dbt \
    dbt build --select +mart_orders
```

Пересчёт Core:

```bash
docker compose run --rm dbt \
    dbt run --select path:models/core
```

Проверка конкретной модели:

```bash
docker compose run --rm dbt \
    dbt test --select fct_order
```

Запуск конкретного singular test:

```bash
docker compose run --rm dbt \
    dbt test --select test_fct_order_lifecycle_reconciliation
```

Выборочный запуск предполагает наличие необходимых зависимостей, не включённых в selector.

Для первоначального развёртывания используется полный `dbt build`.

## Оркестрация Airflow

Рабочий DAG:

```text
emarket_dwh_refresh
```

Содержит одну задачу `dbt_build`, которая запускает:

```bash
/home/airflow/dbt-venv/bin/dbt build
```

| Параметр | Значение |
| --- | --- |
| Schedule | */15 * * * * |
| Max active runs | 1 |
| Retries | 1 |
| Retry delay | 2 минуты |
| Execution timeout | 10 минут |
| Catchup | False |

dbt установлен внутри отдельного Python venv в образе Airflow.

Исходный проект подключается в режиме read-only:

```text
/opt/emarket/dbt
```

Артефакты и логи сохраняются отдельно:

```text
/opt/airflow/dbt-artifacts/target
/opt/airflow/dbt-artifacts/logs
```

При ненулевом exit code dbt задача Airflow завершается ошибкой. При retry повторяется весь build.

Airflow управляет расписанием и повторными попытками, а dbt определяет граф выполнения SQL-моделей и тестов.

Ручной запуск dbt нельзя выполнять одновременно с рабочим DAG. Перед ручным изменением моделей следует приостановить DAG и убедиться в отсутствии активных запусков.

Ограничение `max_active_runs=1` не распространяется на внешние процессы dbt.

Подробнее: [Airflow](../airflow/README.md).

## Артефакты выполнения

| Артефакт | Назначение |
| --- | --- |
| `manifest.json` | Метаданные проекта, зависимости и описания моделей |
| `run_results.json` | Результаты выполнения выбранных моделей и тестов |
| `partial_parse.msgpack` | Кэш парсинга |
| `compiled/` | Скомпилированный SQL |
| `run/` | SQL, подготовленный для выполнения |

При ручном запуске через Docker Compose артефакты сохраняются в локальном каталоге `dbt/target/`.

Для запусков через Airflow используется отдельный каталог внутри `airflow_data`.

Получение статистики последнего ручного запуска из корня проекта:

```bash
python3 - <<'PY'
import json
from collections import Counter
from pathlib import Path

path = Path("dbt/target/run_results.json")
data = json.loads(path.read_text())

print("Invocation ID:", data["metadata"]["invocation_id"])
print("Elapsed time:", data["elapsed_time"])
print("Results:", Counter(
    result["status"]
    for result in data["results"]
))
PY
```

Для успешной полной сборки ожидается:

```text
Counter({'pass': 438, 'success': 40})
```

Результаты выполнения перезаписываются при последующих запусках. Отдельное архивирование артефактов каждого invocation не настроено.

## Доступ BI

Superset подключается к Greenplum под ролью `bi_reader`.

Для роли предоставлены:

- CONNECT к базе `emarket_dwh`;
- USAGE на схему `marts`;
- SELECT на таблицы схемы `marts`.

Права на новые таблицы владельца `gpadmin` задаются через:

```sql
ALTER DEFAULT PRIVILEGES FOR ROLE gpadmin
    IN SCHEMA marts
    GRANT SELECT ON TABLES TO bi_reader;
```

Это позволяет сохранять доступ BI при пересоздании витрин.

Роль не используется для запуска dbt.

Права чтения и запрет модификации данных под `bi_reader` проверены после пересборки витрин.

Подробнее: [архитектура платформы](../docs/architecture.md#доступ-bi).

## Ограничения

- При ошибке сборки часть моделей может быть обновлена.
- Измерения отражают актуальные атрибуты; изменение атрибута может изменить распределение исторических показателей.
- Логические связи проверяются data tests, а не физическими PK/FK constraints.
- Успешный build не гарантирует завершение доставки всех изменений из PostgreSQL.

## Документация

- [Архитектура](../docs/architecture.md)
- [Логическая модель DWH](../docs/dwh/logical-model.md)
- [Физический дизайн DWH](../docs/dwh/physical-design.md)
- [BI design](../docs/dwh/bi-design.md)
- [Source to DWH mapping](../docs/diagrams/source-to-dwh-mapping.svg)
- [Raw Writer](../raw_writer/README.md)
- [Airflow](../airflow/README.md)
- [Интеграционное тестирование](../docs/testing/end-to-end.md)
