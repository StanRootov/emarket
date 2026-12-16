# Kafka, Kafka Connect и Debezium

Kafka используется для доставки бизнес-событий заказов и изменений операционных таблиц PostgreSQL в аналитический контур.

## Конфигурация

| Компонент | Значение |
| --- | --- |
| Kafka | 4.3.1 |
| Debezium | 3.6.3.Final |
| Kafka deployment | KRaft, single broker/controller |
| Logical decoding plugin | pgoutput |
| Default partitions | 3 |
| Replication factor | 1 |
| Kafka Connect group | emarket-connect |

Адреса подключения:

| Компонент | Внутри Docker Compose | С хоста |
| --- | --- | --- |
| Kafka | `kafka:29092` | `localhost:9092` |
| Kafka Connect REST | `http://connect:8083` | `http://localhost:8083` |
| PostgreSQL | `postgres:5432` | `localhost:5435` |

## Структура

```text
kafka/
├── README.md
├── connect/
│   ├── dwh-cdc.json
│   └── order-outbox.json
└── scripts/
    └── register_connectors.py
```

Конфигурации коннекторов хранятся в Git. Параметры подключения к PostgreSQL подставляются из переменных окружения при регистрации.

## Потоки данных

```text
PostgreSQL
    |
    |-- outbox.tb_order_events
    |       -> Debezium Outbox Event Router
    |       -> emarket.events.orders.v1
    |
    `-- business tables
            -> Debezium CDC
            -> emarket_dwh.*
            -> Raw Writer
            -> MinIO
```

Потоки используют отдельные коннекторы, replication slots и publications.

| Параметр | Outbox | DWH CDC |
| --- | --- | --- |
| Connector | `emarket-order-outbox` | `emarket-dwh-cdc` |
| Slot | `emarket_outbox_slot` | `emarket_dwh_slot` |
| Publication | `emarket_outbox_publication` | `emarket_dwh_publication` |
| Snapshot mode | `no_data` | `initial` |
| Topic prefix | `emarket_outbox` | `emarket_dwh` |
| Tasks max | 1 | 1 |

Outbox-топик не используется в качестве источника DWH.

## Transactional Outbox

Процедура `sales.create_order` в рамках одной PostgreSQL-транзакции выполняет:

- создание заказа в `sales.tb_orders`;
- создание товарных позиций из `p_items` в `sales.tb_order_items`;
- запись начального статуса в `sales.tb_order_status_history`;
- запись события `order.created` в `outbox.tb_order_events`.

Процедура `sales.change_order_status` обновляет статус заказа, добавляет запись истории и событие `order.status_changed` в рамках той же транзакции.

При rollback бизнес-операции соответствующая Outbox-запись также откатывается.

После commit Debezium читает изменения Outbox из WAL. Outbox Event Router преобразует CDC-запись в бизнес-событие Kafka.

### Формат сообщения

| Поле Outbox | Назначение в Kafka |
| --- | --- |
| `id` | Header `id` |
| `order_id` | Message key |
| `event_type` | Header `event_type` |
| `payload` | Message value |

Параметр `table.expand.json.payload=true` позволяет публиковать payload как JSON-объект.

Все события маршрутизируются в топик:

```text
emarket.events.orders.v1
```

Режим `snapshot.mode=no_data` исключает публикацию существующих строк Outbox при первоначальном snapshot. После инициализации коннектор читает изменения из WAL.

### Порядок событий

`order_id` используется как Kafka key. При неизменном количестве партиций и способе partitioning события одного заказа направляются в одну партицию.

Kafka сохраняет порядок записей внутри партиции. Глобальный порядок между партициями не гарантируется.

Уникальный идентификатор Outbox-события позволяет потребителям реализовать дедупликацию.

## DWH CDC

Коннектор `emarket-dwh-cdc` передаёт изменения бизнес-таблиц в отдельные Kafka topics.

| PostgreSQL | Kafka topic |
| --- | --- |
| `sales.tb_orders` | `emarket_dwh.sales.tb_orders` |
| `sales.tb_order_items` | `emarket_dwh.sales.tb_order_items` |
| `sales.tb_order_status_history` | `emarket_dwh.sales.tb_order_status_history` |
| `customer.tb_customers` | `emarket_dwh.customer.tb_customers` |
| `catalog.tb_products` | `emarket_dwh.catalog.tb_products` |
| `catalog.tb_categories` | `emarket_dwh.catalog.tb_categories` |
| `sales.tb_payment_types` | `emarket_dwh.sales.tb_payment_types` |
| `sales.tb_delivery_types` | `emarket_dwh.sales.tb_delivery_types` |
| `general.tb_cities` | `emarket_dwh.general.tb_cities` |

Raw Writer подписан на эти девять топиков.

Таблица `cdc_control.debezium_signal` включена в `table.include.list` для управления incremental snapshot. Raw Writer на неё не подписан.

### Формат CDC-событий

В отличие от Outbox Event Router, аналитический коннектор сохраняет стандартную структуру Debezium CDC envelope.

Основные поля:

| Поле | Назначение |
| --- | --- |
| `before` | Состояние строки до изменения |
| `after` | Состояние строки после изменения |
| `source` | Метаданные источника |
| `op` | Тип операции |
| `ts_ms` | Время обработки события Debezium |

Доступность значений `before` зависит от операции и настроек replica identity PostgreSQL.

| Operation | Назначение |
| --- | --- |
| `r` | Snapshot read |
| `c` | INSERT |
| `u` | UPDATE |
| `d` | DELETE |

После DELETE также могут поступать tombstone records с NULL value.

Kafka key и value сериализуются через JsonConverter с отключёнными schemas. Decimal-значения передаются в строковом представлении (`decimal.handling.mode=string`).

### Snapshot

При первом запуске без сохранённого source offset коннектор выполняет initial snapshot, после чего переходит к чтению изменений из WAL.

Для выполнения ad hoc incremental snapshot настроены:

```text
signal.data.collection=cdc_control.debezium_signal
incremental.snapshot.chunk.size=1000
```

Сигнальная таблица создаётся скриптом `postgres/init/06_create_debezium_signal.sql`.

Состояние `RUNNING` коннектора и его task не означает, что initial snapshot завершён. Завершение snapshot необходимо контролировать отдельно по логам Debezium и состоянию доставки данных.

### PII

Из CDC-потока таблицы `customer.tb_customers` исключены:

- `last_name`;
- `first_name`;
- `middle_name`;
- `birth_date`;
- `email`;
- `phone`.

Таблицы адресов клиентов и адресов доставки не входят в аналитический CDC-поток.

## Запуск

Из корня проекта заполнить `.env` на основе `docs/.env.example`.

Для запуска Kafka, PostgreSQL, Kafka Connect и регистрации коннекторов:

```bash
docker compose up -d connect-init
```

Зависимые сервисы запускаются согласно `depends_on` в Compose.

Для запуска аналитической доставки до MinIO:

```bash
docker compose up -d raw-writer
```

Проверка состояния:

```bash
docker compose ps -a

docker compose logs --tail=80 connect-init
docker compose logs --tail=100 connect
```

`connect-init` является одноразовым init-сервисом. Состояние `Exited (0)` означает успешное завершение скрипта регистрации.

Raw Writer запускается после успешного завершения `connect-init` и `minio-init`.

## Регистрация коннекторов

Регистрация выполняется скриптом `kafka/scripts/register_connectors.py`.

Скрипт:

1. Ожидает доступности Kafka Connect REST API.
2. Загружает JSON-конфигурации из `kafka/connect/`.
3. Подставляет переменные окружения.
4. Проверяет наличие коннектора.
5. Создаёт отсутствующий коннектор через POST или обновляет существующий через PUT.
6. Проверяет состояние коннектора и всех его tasks.

При регистрации используются:

```text
POST /connectors
PUT /connectors/{name}/config
GET /connectors/{name}/status
```

Регистрация завершается ошибкой, если Kafka Connect недоступен, конфигурация некорректна, коннектор или его task переходит в FAILED либо не достигает состояния RUNNING за установленное время.

После изменения JSON-конфигураций повторно выполнить:

```bash
docker compose run --rm connect-init
```

## Проверка Kafka Connect

Доступность REST API:

```bash
curl -fsS http://localhost:8083/
```

Список зарегистрированных коннекторов:

```bash
curl -fsS http://localhost:8083/connectors \
    | python3 -m json.tool
```

Ожидаются:

```text
emarket-order-outbox
emarket-dwh-cdc
```

Проверка наличия PostgreSQL connector plugin:

```bash
curl -fsS http://localhost:8083/connector-plugins \
    | python3 -m json.tool
```

Проверка состояния обоих коннекторов:

```bash
for connector in emarket-order-outbox emarket-dwh-cdc; do
    echo "=== ${connector} ==="

    curl -fsS \
        "http://localhost:8083/connectors/${connector}/status" \
        | python3 -m json.tool
done
```

Ожидаемое состояние:

```text
connector: RUNNING
task 0: RUNNING
```

Состояние connector RUNNING само по себе не гарантирует работоспособность его task.

При состоянии FAILED поле `trace` содержит описание ошибки.

## Kafka topics

Список топиков:

```bash
docker compose exec kafka \
    /opt/kafka/bin/kafka-topics.sh \
    --bootstrap-server kafka:29092 \
    --list
```

Параметры топиков:

```bash
docker compose exec kafka \
    /opt/kafka/bin/kafka-topics.sh \
    --bootstrap-server kafka:29092 \
    --describe
```

Проверка Outbox-топика:

```bash
docker compose exec kafka \
    /opt/kafka/bin/kafka-topics.sh \
    --bootstrap-server kafka:29092 \
    --describe \
    --topic emarket.events.orders.v1
```

Для бизнес-топиков текущего стенда ожидаются:

```text
PartitionCount: 3
ReplicationFactor: 1
```

Количество партиций существующего топика не изменяется автоматически при изменении `KAFKA_NUM_PARTITIONS` в Compose.

### Внутренние топики

| Topic | Назначение |
| --- | --- |
| `__consumer_offsets` | Kafka consumer group offsets |
| `emarket.connect.configs` | Конфигурации коннекторов |
| `emarket.connect.offsets` | Source offsets Kafka Connect |
| `emarket.connect.statuses` | Состояния коннекторов и tasks |

Source offsets Kafka Connect и offsets группы Raw Writer относятся к разным этапам доставки.

## PostgreSQL logical replication

Проверка параметров PostgreSQL:

```sql
SHOW wal_level;
SHOW max_replication_slots;
SHOW max_wal_senders;
```

Для работы Debezium используется `wal_level=logical`. Количество replication slots и WAL senders должно быть достаточным для обоих коннекторов.

### Replication slots

```sql
SELECT
    slot_name,
    plugin,
    slot_type,
    active,
    restart_lsn,
    confirmed_flush_lsn
FROM pg_replication_slots
ORDER BY slot_name;
```

Ожидаются два logical replication slots:

```text
emarket_dwh_slot
emarket_outbox_slot
```

Для работающих коннекторов ожидаются `plugin=pgoutput` и `active=true`.

`restart_lsn` определяет наиболее старую позицию WAL, которая ещё может требоваться replication slot.

`confirmed_flush_lsn` — позиция WAL, обработку которой logical consumer подтвердил.

### WAL retention

При остановке logical consumer replication slot может продолжать удерживать WAL.

```sql
SELECT
    slot_name,
    active,
    restart_lsn,
    confirmed_flush_lsn,
    pg_wal_lsn_diff(
        pg_current_wal_lsn(),
        restart_lsn
    ) AS retained_wal_bytes,
    pg_size_pretty(
        pg_wal_lsn_diff(
            pg_current_wal_lsn(),
            restart_lsn
        )::bigint
    ) AS retained_wal
FROM pg_replication_slots
WHERE slot_type = 'logical'
ORDER BY slot_name;
```

Запрос показывает расстояние между текущей позицией WAL и `restart_lsn`. Значение используется для оценки удерживаемого WAL, но не является точным измерением дискового пространства, занятого конкретным replication slot.

При длительной недоступности Debezium необходимо контролировать размер `pg_wal` и состояние slots.

### Publications

```sql
SELECT
    pubname,
    schemaname,
    tablename
FROM pg_publication_tables
WHERE pubname IN (
    'emarket_outbox_publication',
    'emarket_dwh_publication'
)
ORDER BY
    pubname,
    schemaname,
    tablename;
```

Outbox publication содержит `outbox.tb_order_events`.

DWH publication содержит девять бизнес-таблиц и `cdc_control.debezium_signal`.

Publication определяет состав таблиц logical replication. Replication slot хранит состояние чтения WAL. Kafka Connect source offset используется для возобновления обработки источника.

## Проверка доставки событий

### Outbox consumer

В отдельном терминале:

```bash
docker compose exec kafka \
    /opt/kafka/bin/kafka-console-consumer.sh \
    --bootstrap-server kafka:29092 \
    --topic emarket.events.orders.v1 \
    --from-beginning \
    --property print.partition=true \
    --property print.offset=true \
    --property print.timestamp=true \
    --property print.key=true \
    --property print.headers=true
```

Consumer выводит partition, offset, timestamp, headers, key и value.

Без `--from-beginning` новый console consumer начинает чтение с конца топика.

### Создание тестовых заказов

В репозитории сохранён диагностический скрипт `postgres/queries/generate_orders.sql`.

```bash
docker compose exec -T postgres sh -c \
    'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < postgres/queries/generate_orders.sql
```

Скрипт создаёт до десяти заказов через `sales.create_order`, используя существующих клиентов, города и способы оплаты и доставки. Для каждого заказа выбирается одна позиция с активным товаром и ценой в городе заказа.

Скрипт предназначен для проверки Outbox на тестовом стенде. Он изменяет OLTP и влияет на аналитические показатели после обновления DWH.

### Изменение статуса

```bash
docker compose exec -T postgres sh -c \
    'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < postgres/queries/change_order_status.sql
```

Скрипт выбирает последний заказ с номером `ORD-TEST-*` в статусе `waiting_for_payment` и переводит его в `paid`.

В Kafka ожидается событие `order.status_changed` с тем же message key, что и у исходного события `order.created`.

### Результат проверки ordering

В ходе функциональной проверки получены следующие события одного заказа:

| Event type | Key | Partition | Offset |
| --- | --- | ---: | ---: |
| `order.created` | 100040 | 2 | 8 |
| `order.status_changed` | 100040 | 2 | 9 |

Оба события попали в одну партицию. Offset события изменения статуса больше offset события создания заказа.

Offsets не обязаны быть последовательными: между событиями одного заказа могут находиться события других заказов.

Приведённые идентификаторы и offsets относятся к ранее выполненному тесту и не являются ожидаемыми значениями для нового развёртывания.

### DWH CDC consumer

Проверка технических событий изменения заказов:

```bash
docker compose exec kafka \
    /opt/kafka/bin/kafka-console-consumer.sh \
    --bootstrap-server kafka:29092 \
    --topic emarket_dwh.sales.tb_orders \
    --property print.partition=true \
    --property print.offset=true \
    --property print.key=true
```

Для чтения ранее записанной истории добавить `--from-beginning`.

Сквозной сценарий с созданием заказа с товарной позицией, изменением статусов и проверкой DWH описан в [протоколе интеграционного тестирования](../docs/testing/end-to-end.md).

## Consumer lag

Raw Writer использует consumer group `emarket-raw-writer-v1`.

Проверка offsets:

```bash
docker compose exec kafka \
    /opt/kafka/bin/kafka-consumer-groups.sh \
    --bootstrap-server kafka:29092 \
    --group emarket-raw-writer-v1 \
    --describe
```

| Поле | Назначение |
| --- | --- |
| CURRENT-OFFSET | Подтверждённая позиция consumer group |
| LOG-END-OFFSET | Конечная позиция журнала партиции |
| LAG | Разница между конечным и подтверждённым offset |

При остановке Raw Writer и продолжающейся записи CDC-событий lag растёт.

Raw Writer подтверждает offsets после загрузки и проверки всех Parquet-объектов текущего батча. После восстановления сервис продолжает чтение с сохранённых offsets.

Нулевой consumer lag подтверждает отсутствие необработанных записей относительно доступных Kafka offsets, но не гарантирует завершение initial snapshot, актуальность PostgreSQL CDC или свежесть DWH.

Подробнее: [Raw Writer](../raw_writer/README.md).

## Восстановление после ошибок

При ошибке коннектора проверить:

```bash
docker compose logs --tail=200 connect
docker compose logs --tail=100 connect-init
```

Дополнительно проверить:

- состояние connector и tasks через REST API;
- параметры подключения к PostgreSQL;
- состояние replication slots и publications;
- доступность Kafka;
- свободное место на диске PostgreSQL.

После исправления конфигурации:

```bash
docker compose run --rm connect-init
```

При сохранённых replication slots, source offsets и необходимом WAL коннектор может продолжить обработку с ранее сохранённой позиции.

Удаление Kafka volumes, сброс source offsets и удаление replication slots нарушают этот механизм восстановления и требуют отдельного сценария повторной инициализации.

## Ограничения

Текущая конфигурация предназначена для локального стенда:

- один Kafka broker/controller без отказоустойчивости;
- replication factor 1;
- один Kafka Connect worker;
- подключение Debezium с общими учётными данными PostgreSQL;
- JSON без Schema Registry;
- отдельный DLQ не настроен;
- автоматический мониторинг WAL retention и consumer lag не настроен.

Подробнее: [архитектура платформы](../docs/architecture.md).
