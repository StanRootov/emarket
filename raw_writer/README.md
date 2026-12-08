# Raw Writer

Python-сервис пакетной доставки CDC-событий из Kafka в объектное хранилище MinIO.

Raw Writer сохраняет изменения исходных таблиц PostgreSQL в формате Parquet вместе с метаданными Kafka. Преобразование бизнес-данных, дедупликация и восстановление актуального состояния выполняются в DWH.

## Архитектура

```text
PostgreSQL
    |
Debezium CDC
    |
Kafka
    |
Raw Writer
    |
MinIO / Parquet
    |
Greenplum / PXF
    |
dbt
```

Raw Writer работает непрерывно и не зависит от расписания Airflow. Сервис не выполняет запросы к PostgreSQL и Greenplum.

| Компонент | Назначение |
| --- | --- |
| Python 3.13 | Runtime |
| confluent-kafka | Kafka consumer |
| PyArrow | Формирование Parquet |
| boto3 | Работа с S3 API |
| python-dotenv | Загрузка конфигурации |
| uv | Управление зависимостями и Python-окружением |

## Структура проекта

```text
raw_writer/
├── Dockerfile
├── .dockerignore
├── .python-version
├── pyproject.toml
├── uv.lock
├── README.md
└── src/
    └── raw_writer/
        ├── __init__.py
        ├── main.py
        ├── config.py
        ├── consumer.py
        ├── raw_record.py
        └── storage.py
```

| Модуль | Назначение |
| --- | --- |
| `main.py` | Жизненный цикл приложения и обработка батчей |
| `config.py` | Загрузка конфигурации Kafka, MinIO и параметров батчей |
| `consumer.py` | Чтение сообщений и формирование commit offsets |
| `raw_record.py` | Преобразование Kafka message в Raw-запись |
| `storage.py` | Parquet schema, сериализация, загрузка и проверка объектов |

Точка входа приложения определена в `pyproject.toml`:

```toml
[project.scripts]
raw-writer = "raw_writer.main:main"
```

## Сборка Docker-образа

Используется базовый образ `python:3.13-slim-bookworm`. Бинарные файлы uv копируются из образа `ghcr.io/astral-sh/uv:0.13.2`.

Сборка выполняется в два этапа:

1. Копируются `pyproject.toml` и `uv.lock`, устанавливаются зависимости без установки самого проекта.
2. Копируются исходники и устанавливается пакет `raw-writer`.

Зависимости устанавливаются через `uv sync --frozen --no-dev`. При сборке используется существующий lock-файл без его обновления.

Python-окружение создаётся в `/app/.venv`. Его каталог `bin` добавляется в PATH контейнера:

```dockerfile
ENV PATH="/app/.venv/bin:$PATH"

CMD ["raw-writer"]
```

Отдельная активация виртуального окружения не требуется.

Разделение установки зависимостей и исходного кода позволяет переиспользовать Docker build cache при изменении приложения.

## Bootstrap

### Инициализация инфраструктуры

Raw Writer запускается через Docker Compose:

```bash
docker compose up -d --build raw-writer
```

Compose запускает необходимые зависимости и выполняет инициализацию Kafka Connect и MinIO.

```text
PostgreSQL ─────┐
                ├── Kafka Connect ── connect-init ──┐
Kafka ──────────┘                                   │
                                                    ├── Raw Writer
MinIO ───────────── minio-init ─────────────────────┘
```

| Сервис | Условие готовности |
| --- | --- |
| PostgreSQL | Healthcheck |
| Kafka | Healthcheck |
| Kafka Connect | Доступность REST API проверяется в connect-init |
| connect-init | Успешное завершение скрипта регистрации |
| minio-init | Успешное завершение init-сервиса |

Raw Writer имеет следующие зависимости в `compose.yaml`:

```yaml
depends_on:
  kafka:
    condition: service_healthy
  connect-init:
    condition: service_completed_successfully
  minio-init:
    condition: service_completed_successfully
```

Greenplum, dbt, Airflow и Superset не входят в обязательные зависимости Raw Writer.

### Bootstrap Kafka Connect

Сервис `connect-init` запускает:

```text
kafka/scripts/register_connectors.py
```

Скрипт ожидает доступности Kafka Connect REST API, загружает JSON-конфигурации, подставляет параметры подключения к PostgreSQL и регистрирует оба Debezium-коннектора:

- `emarket-order-outbox`;
- `emarket-dwh-cdc`.

Если коннектор уже существует, его конфигурация обновляется через PUT.

После регистрации проверяется состояние коннектора и его tasks. При ошибке инициализации скрипт завершается с ненулевым exit code.

Подробнее: [Kafka и Debezium](../kafka/README.md).

### Bootstrap MinIO

Сервис `minio-init` использует MinIO Client (`mc`).

```sh
until mc alias set local http://minio:9000 "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD"; do
    sleep 2
done

mc mb --ignore-existing local/emarket-raw
mc ls local
```

Скрипт выполняет настройку подключения к MinIO, создаёт бакет `emarket-raw` и выводит список доступных бакетов.

Параметр `--ignore-existing` позволяет повторно выполнять инициализацию без удаления существующего бакета и его данных.

Содержимое MinIO сохраняется в named volume `minio_data`.

Raw Writer не создаёт бакет самостоятельно. Подготовка объектного хранилища является ответственностью init-сервиса.

### Первоначальная загрузка данных

При первом запуске Debezium DWH connector выполняет initial snapshot девяти бизнес-таблиц PostgreSQL:

```text
snapshot.mode=initial
```

Существующие строки публикуются в Kafka как CDC-события с операцией `r` (snapshot read).

После завершения snapshot коннектор продолжает читать изменения из WAL.

Raw Writer обрабатывает snapshot-события и последующие CDC-события одинаковым способом. Отдельный алгоритм bulk load или прямое чтение PostgreSQL не используются.

При отсутствии сохранённых consumer offsets используется:

```text
auto.offset.reset=earliest
```

Consumer начинает чтение с наиболее ранних доступных offsets.

На контрольном наборе при массовой загрузке использовались:

```dotenv
MAX_BATCH_SIZE=10000
MAX_BATCH_WAIT_TIME=5
```

Увеличение размера батча позволяет уменьшить количество небольших Parquet-объектов при интенсивном поступлении данных.

Состояние Debezium RUNNING не означает завершение initial snapshot. Raw Writer может начать обработку данных до окончания snapshot.

Перед первоначальной сборкой DWH необходимо убедиться, что snapshot завершён, Kafka consumer lag обработан, а данные доступны через PXF.

### Контроль первоначальной загрузки

На синтетическом датасете при `scale=1`:

| Источник | Строк |
| --- | ---: |
| `sales.tb_orders` | 100 000 |
| `sales.tb_order_items` | 252 935 |
| `sales.tb_order_status_history` | 455 253 |
| `customer.tb_customers` | 20 000 |
| `catalog.tb_products` | 5 000 |
| `catalog.tb_categories` | 20 |
| `sales.tb_payment_types` | 3 |
| `sales.tb_delivery_types` | 2 |
| `general.tb_cities` | 30 |
| Всего | 833 243 |

Количество строк соответствует исходному состоянию PostgreSQL до последующих изменений.

## Конфигурация

Конфигурация загружается через `load_config()` и представлена неизменяемыми dataclass-объектами:

- `KafkaSettings`;
- `MinioSettings`;
- `AppSettings`.

При локальном запуске используется `.env`. В Docker Compose параметры передаются через environment.

| Переменная | Значение по умолчанию |
| --- | --- |
| `KAFKA_BOOTSTRAP_SERVERS` | `localhost:9092` |
| `KAFKA_GROUP` | `emarket-raw-writer-v1` |
| `KAFKA_AUTO_OFFSET_RESET` | `earliest` |
| `KAFKA_ENABLE_AUTO_COMMIT` | `false` |
| `KAFKA_TOPICS` | Список топиков через запятую |
| `MINIO_ENDPOINT` | `http://localhost:9000` |
| `MINIO_ROOT_USER` | Из окружения |
| `MINIO_ROOT_PASSWORD` | Из окружения |
| `MINIO_BUCKET` | `emarket-raw` |
| `MAX_BATCH_SIZE` | `1000` |
| `MAX_BATCH_WAIT_TIME` | `5` |

Внутри Docker Compose используются адреса `kafka:29092` и `http://minio:9000`.

Compose переопределяет список Kafka topics и передаёт все девять CDC-источников.

Outbox-топик и служебная таблица Debezium Signal не входят в подписку Raw Writer.

Автоматический commit offsets должен оставаться отключённым.

## Алгоритм обработки

```text
Kafka poll
    |
Read batch
    |
Build Raw records
    |
Group by source / partition / time
    |
Serialize Parquet
    |
Upload to MinIO
    |
Verify uploaded objects
    |
Commit Kafka offsets
    |
Next batch
```

### Чтение Kafka

Сообщения читаются через `consumer.poll()`.

Батч формируется до достижения одного из условий:

- максимального количества сообщений;
- целевого времени накопления батча.

Для измерения времени используется `time.monotonic()`, не зависящий от изменения системных часов.

Kafka poll выполняется с timeout пять секунд. Поэтому `MAX_BATCH_WAIT_TIME` является целевым временем накопления, а не строгой верхней границей длительности чтения.

Пустой батч пропускается без записи в MinIO и commit offsets.

### Формирование Raw-записи

Функция `build_raw_record()` извлекает:

- Kafka topic, partition, offset и timestamp;
- key и value;
- схему и таблицу источника;
- тип CDC-операции;
- время формирования Raw-записи.

Исходный Kafka key и value сохраняются как JSON-текст без преобразования бизнес-атрибутов.

Для обычных CDC-событий `source_schema` и `source_table` извлекаются из Debezium envelope.

Для tombstone records, у которых отсутствует value, схема и таблица определяются из имени топика. Поля `operation` и `value_json` сохраняются как NULL.

### Группировка

Батч может содержать сообщения из нескольких топиков и партиций.

Raw-записи группируются по следующим атрибутам:

```text
topic
source_schema
source_table
partition
kafka_date
kafka_hour
```

Дата и час рассчитываются по Kafka timestamp в UTC.

Для каждой группы формируется отдельный Parquet-объект.

Такой подход не смешивает разные таблицы источника и Kafka partitions в одном файле.

## Формат хранения

Объекты сохраняются в бакете `emarket-raw`.

Шаблон object key:

```text
cdc/{schema}/{table}/dt={date}_hour={hour}_partition={partition}_offsets={min}-{max}.parquet
```

Пример структуры:

```text
emarket-raw/
└── cdc/
    ├── sales/
    │   ├── tb_orders/
    │   ├── tb_order_items/
    │   ├── tb_order_status_history/
    │   ├── tb_payment_types/
    │   └── tb_delivery_types/
    ├── catalog/
    │   ├── tb_products/
    │   └── tb_categories/
    ├── customer/
    │   └── tb_customers/
    └── general/
        └── tb_cities/
```

Пример имени объекта:

```text
dt=2026-12-07_hour=20_partition=0_offsets=33323-33326.parquet
```

Диапазон offsets в имени содержит минимальный и максимальный offset сообщений группы. Он не гарантирует, что в файле присутствуют все промежуточные offsets.

Дата, час, partition и диапазон offsets являются частью имени файла, а не отдельными Hive-style partition directories.

### Raw schema

Для всех CDC-источников используется единая PyArrow schema.

| Поле | Тип PyArrow | Nullable |
| --- | --- | --- |
| `topic` | string | Нет |
| `partition` | int64 | Нет |
| `offset` | int64 | Нет |
| `kafka_timestamp_ms` | int64 | Нет |
| `ingested_at` | timestamp(us, UTC) | Нет |
| `source_schema` | string | Нет |
| `source_table` | string | Нет |
| `operation` | string | Да |
| `key_json` | string | Да |
| `value_json` | string | Да |

`kafka_timestamp_ms` — timestamp исходного Kafka message.

`ingested_at` — время формирования Raw-записи в приложении. Оно не является временем завершения загрузки объекта в MinIO.

Бизнес-атрибуты остаются внутри JSON. Изменение состава полей исходной таблицы не требует изменения общей Parquet schema, но может потребовать изменения downstream-моделей dbt.

### Сериализация Parquet

Записи преобразуются в PyArrow Table и сериализуются в `io.BytesIO`.

```python
table = pa.Table.from_pylist(records, schema=RAW_SCHEMA)

buffer = io.BytesIO()

pq.write_table(
    table,
    buffer,
    compression="snappy",
    use_deprecated_int96_timestamps=True,
)

buffer.seek(0)
```

Используется компрессия Snappy и физическое представление timestamps INT96 для совместимости с текущим контуром PXF.

Промежуточные Parquet-файлы на локальном диске не создаются.

После сериализации буфер передаётся в boto3 `upload_fileobj()`.

## Семантика доставки

Raw Writer использует at-least-once delivery.

Автоматическое подтверждение Kafka offsets отключено. Commit выполняется только после успешной обработки всех групп текущего батча.

```text
Read batch
    |
Upload object A
    |
Verify object A
    |
Upload object B
    |
Verify object B
    |
Commit offsets
```

Проверка объекта выполняется через S3 HEAD request. Проверяются наличие объекта и положительное значение `ContentLength`.

HEAD не проверяет содержимое Parquet, контрольную сумму или соответствие количества строк исходному батчу.

### Commit offsets

Для каждой пары `(topic, partition)` определяется максимальный обработанный offset.

Подтверждается позиция:

```text
committed_offset = max_processed_offset + 1
```

Например:

| Topic | Partition | Обработанные offsets | Commit offset |
| --- | ---: | --- | ---: |
| tb_orders | 0 | 100, 101, 102 | 103 |
| tb_orders | 1 | 200, 201 | 202 |
| tb_order_items | 0 | 500, 501 | 502 |

Kafka хранит позицию следующего сообщения для чтения, а не offset последнего обработанного сообщения.

Commit выполняется синхронно:

```python
consumer.commit(
    offsets=commit_offsets,
    asynchronous=False,
)
```

Результат проверяется отдельно для каждой возвращённой партиции.

### Поведение при сбоях

| Момент сбоя | Поведение |
| --- | --- |
| До загрузки объектов | Батч будет прочитан повторно после восстановления |
| Во время загрузки | Ранее загруженные объекты могут сохраниться |
| После загрузки, до commit | Сообщения могут быть прочитаны повторно |
| Во время commit | Возможна частичная фиксация offsets по партициям |
| После успешного commit | Consumer продолжает чтение с подтверждённых позиций |

Между Kafka и MinIO нет распределённой транзакции. Атомарность записи всего батча не гарантируется.

При повторной обработке с теми же границами группы object key совпадёт с предыдущим. При изменении границ батча могут появиться новые объекты с пересекающимися диапазонами offsets.

Поэтому детерминированное именование объектов не обеспечивает exactly-once delivery.

### Дедупликация в DWH

Логический идентификатор CDC-события:

```text
(topic, partition, offset)
```

В dbt Intermediate Events повторные записи удаляются по:

```sql
ROW_NUMBER() OVER (
    PARTITION BY topic, kafka_partition, kafka_offset
    ORDER BY ingested_at DESC
)
```

Сохраняется одна запись каждого Kafka-события.

Intermediate Current восстанавливает последнее состояние сущности по её бизнес-ключу и Kafka offset.

Корректность такого восстановления зависит от сохранения порядка событий одной сущности внутри партиции.

Пересоздание Kafka topics, сброс offsets и изменение partitioning при сохранении прежней Raw-истории могут нарушить этот контракт.

## Жизненный цикл приложения

При запуске приложение:

1. Загружает конфигурацию.
2. Создаёт Kafka consumer.
3. Подписывается на CDC topics.
4. Создаёт S3 client.
5. Запускает цикл обработки батчей.

Для завершения используются обработчики сигналов SIGINT и SIGTERM.

Обработчик устанавливает флаг `stop_requested`. Приложение завершает текущую итерацию обработки и прекращает чтение новых батчей.

Kafka consumer закрывается в блоке `finally`.

При аварийном завершении процесса или превышении времени graceful shutdown завершение батча не гарантируется.

В Compose задана политика:

```yaml
restart: unless-stopped
```

При необработанной ошибке процесс завершается. Docker может перезапустить контейнер, после чего consumer продолжит чтение с сохранённых Kafka offsets.

Отдельный механизм повторной обработки ошибочных сообщений внутри приложения не реализован.

## Запуск и остановка

Запуск из корня проекта:

```bash
docker compose up -d --build raw-writer
```

Просмотр логов:

```bash
docker compose logs -f raw-writer
```

Остановка только Raw Writer:

```bash
docker compose stop raw-writer
```

Повторный запуск:

```bash
docker compose start raw-writer
```

При остановке Raw Writer Kafka и Debezium продолжают работать, если их сервисы не были остановлены отдельно.

Kafka offsets и данные MinIO сохраняются в соответствующих named volumes.

### Локальный запуск без Docker

При запущенных Kafka, Kafka Connect и MinIO приложение можно запускать непосредственно через uv.

Настроить `.env` на основе `docs/.env.example`, используя адреса сервисов, доступные с хоста.

Из корня проекта:

```bash
cd raw_writer

uv sync --frozen
uv run --env-file ../.env raw-writer
```

Не следует одновременно запускать Docker-экземпляр и локальный экземпляр приложения с одной consumer group без отдельной проверки поведения при rebalance.

## Диагностика

### Состояние bootstrap

```bash
docker compose ps -a

docker compose logs --tail=80 connect-init
docker compose logs --tail=80 minio-init
docker compose logs --tail=100 raw-writer
```

Для init-сервисов ожидается успешное завершение, для Raw Writer — работающий контейнер.

### Kafka consumer lag

```bash
docker compose exec kafka \
    /opt/kafka/bin/kafka-consumer-groups.sh \
    --bootstrap-server kafka:29092 \
    --group emarket-raw-writer-v1 \
    --describe
```

Основные показатели:

| Поле | Назначение |
| --- | --- |
| CURRENT-OFFSET | Подтверждённая позиция consumer group |
| LOG-END-OFFSET | Конечная позиция журнала |
| LAG | Разница между конечной и подтверждённой позициями |

При завершённом initial snapshot и отсутствии новых событий ожидается LAG=0 для всех CDC partitions.

Нулевой consumer lag не подтверждает свежесть DWH, поскольку dbt обновляет аналитические модели независимо от Raw Writer.

### Проверка объектов MinIO

MinIO Console доступна по адресу http://localhost:9001.

В бакете `emarket-raw` необходимо проверить наличие Parquet-объектов по соответствующим префиксам источников.

### Проверка Raw через Greenplum

```sql
SELECT
    operation,
    COUNT(*) AS record_count
FROM raw_ext.tb_orders
GROUP BY operation
ORDER BY operation;
```

Проверка диапазонов Kafka offsets и времени поступления:

```sql
SELECT
    topic,
    "partition",
    COUNT(*) AS record_count,
    MIN("offset") AS min_offset,
    MAX("offset") AS max_offset,
    MAX(ingested_at) AS last_ingested_at
FROM raw_ext.tb_orders
GROUP BY
    topic,
    "partition"
ORDER BY
    topic,
    "partition";
```

Поиск повторно доставленных событий:

```sql
SELECT
    topic,
    "partition",
    "offset",
    COUNT(*) AS record_count
FROM raw_ext.tb_orders
GROUP BY
    topic,
    "partition",
    "offset"
HAVING COUNT(*) > 1;
```

Наличие повторов в Raw допускается в рамках at-least-once delivery. Уникальность CDC-событий проверяется после дедупликации в Intermediate Events.

External tables создаются скриптом `greenplum/init/03_create_raw_external.sql`.

## Результаты тестирования

Доставка initial snapshot проверена на синтетическом датасете из девяти CDC-источников.

В ходе сквозного интеграционного тестирования подтверждена доставка:

- создания заказа;
- создания товарной позиции;
- начального статуса заказа;
- последовательных обновлений статуса;
- событий истории статусов.

В проверенном сценарии время от изменения данных в PostgreSQL до формирования Raw-записей составляло около 5,5–5,9 секунды.

Это наблюдаемая задержка конкретного теста, а не SLA. Время завершения загрузки Parquet отдельно не измерялось.

Контрольные запросы и результаты приведены в [протоколе интеграционного тестирования](../docs/testing/end-to-end.md).

## Ограничения

- Обработка батчей и загрузка групп выполняются последовательно.
- Parquet формируется в оперативной памяти.
- Отсутствует атомарная транзакция между Kafka и MinIO.
- Физическая уникальность Raw-событий не гарантируется.
- Нет отдельного DLQ для некорректных сообщений.
- Нет автоматической компактизации небольших Parquet-файлов.
- Используются общие учётные данные MinIO.
- Проверка загрузки ограничена наличием и размером объекта.

Для восстановления актуального состояния DWH из Raw требуется сохранить необходимую CDC-историю.

Подробнее:

- [Архитектура платформы](../docs/architecture.md)
- [Kafka и Debezium](../kafka/README.md)
- [Физический дизайн DWH](../docs/dwh/physical-design.md)
- [Интеграционное тестирование](../docs/testing/end-to-end.md)
