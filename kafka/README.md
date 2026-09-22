# Kafka, Kafka Connect и Debezium

Этот раздел описывает ручной запуск и проверку потока бизнес-событий заказов:

```text
План:

1. Вот PostgreSQL.
2. Вот Outbox.
3. Вот replication slot.
4. Вот Debezium task.
5. Вот Kafka topic.
6. Создаю заказ.
7. Вот событие.
8. Меняю статус.
9. Вот второе событие.
10. Одинаковый key → одна partition → порядок сохранён.

```

## 1. Запуск инфраструктуры

Из корня проекта:

```bash
docker compose up -d
```

Проверить состояние:

```bash
docker compose ps
```

## 2. Проверка Kafka Connect

Проверить REST API:

```bash
curl -s http://localhost:8083/
```

Пример ответа:

```json
{
  "version": "4.3.0",
  "kafka_cluster_id": "..."
}
```

Проверить зарегистрированные connector-ы:

```bash
curl -s http://localhost:8083/connectors
```

До регистрации Outbox connector ожидается:

```json
[]
```

Проверить наличие PostgreSQL Debezium plugin:

```bash
curl -s http://localhost:8083/connector-plugins
```

В списке должен присутствовать:

```text
io.debezium.connector.postgresql.PostgresConnector
```

## 3. Проверка PostgreSQL logical replication

Подключиться к PostgreSQL и выполнить:

```sql
SHOW wal_level;
SHOW max_replication_slots;
SHOW max_wal_senders;
```

Ожидается:

```text
wal_level = logical
max_replication_slots >= 1
max_wal_senders >= 1
```

В текущем стенде:

```text
max_replication_slots = 10
max_wal_senders = 10
```

До первого запуска Debezium можно проверить отсутствие replication slot:

```sql
SELECT
    slot_name,
    plugin,
    active
FROM pg_replication_slots;
```

Также можно проверить publications:

```sql
SELECT
    pubname,
    puballtables
FROM pg_publication;
```

Replication slot и publication выполняют разные задачи:

- publication определяет, изменения каких таблиц доступны logical replication;
- replication slot хранит позицию чтения WAL и не позволяет PostgreSQL удалить ещё необходимые WAL-записи;
- Kafka Connect offset хранит позицию, до которой Debezium уже обработал источник.

## 4. Создание Kafka topic

Бизнес-события заказов публикуются в:

```text
emarket.events.orders.v1
```

Создать topic:

```bash
docker compose exec kafka \
  /opt/kafka/bin/kafka-topics.sh \
  --bootstrap-server kafka:29092 \
  --create \
  --if-not-exists \
  --topic emarket.events.orders.v1 \
  --partitions 3 \
  --replication-factor 1
```

Пояснение параметров:

- `--bootstrap-server kafka:29092` — внутренний адрес Kafka внутри Docker Compose;
- `--topic` — имя topic;
- `--partitions 3` — topic состоит из трёх partitions;
- `--replication-factor 1` — для локального одноброкерного стенда используется одна replica;
- `--if-not-exists` — повторный запуск команды не завершится ошибкой, если topic уже существует.

Проверить topic:

```bash
docker compose exec kafka \
  /opt/kafka/bin/kafka-topics.sh \
  --bootstrap-server kafka:29092 \
  --describe \
  --topic emarket.events.orders.v1
```

Ожидается:

```text
PartitionCount: 3
ReplicationFactor: 1
```

## 5. Загрузка переменных из `.env`

Connector должен подключаться к PostgreSQL, поэтому перед его регистрацией загружаются переменные из `.env`:

```bash
set -a
source .env
set +a
```

## 6. Регистрация Debezium Outbox connector

Если connector с именем emarket-order-outbox уже существует,
повторный POST вернёт ошибку 409 Conflict.

Для повторной регистрации connector можно удалить:

curl -X DELETE \
  http://localhost:8083/connectors/emarket-order-outbox

Connector регистрируется вручную через Kafka Connect REST API:

```bash
curl -sS -X POST \
  http://localhost:8083/connectors \
  -H 'Content-Type: application/json' \
  --data-binary @- <<EOF | python3 -m json.tool
{
  "name": "emarket-order-outbox",
  "config": {
    "connector.class": "io.debezium.connector.postgresql.PostgresConnector",

    "database.hostname": "postgres",
    "database.port": "5432",
    "database.user": "${POSTGRES_USER}",
    "database.password": "${POSTGRES_PASSWORD}",
    "database.dbname": "${POSTGRES_DB}",

    "topic.prefix": "emarket_outbox",

    "plugin.name": "pgoutput",
    "slot.name": "emarket_outbox_slot",
    "publication.name": "emarket_outbox_publication",
    "publication.autocreate.mode": "filtered",

    "table.include.list": "outbox.tb_order_events",
    "snapshot.mode": "no_data",

    "key.converter": "org.apache.kafka.connect.json.JsonConverter",
    "key.converter.schemas.enable": "false",
    "value.converter": "org.apache.kafka.connect.json.JsonConverter",
    "value.converter.schemas.enable": "false",

    "transforms": "outbox",
    "transforms.outbox.type": "io.debezium.transforms.outbox.EventRouter",

    "transforms.outbox.table.field.event.id": "id",
    "transforms.outbox.table.field.event.key": "order_id",
    "transforms.outbox.table.field.event.payload": "payload",
    "transforms.outbox.table.expand.json.payload": "true",

    "transforms.outbox.table.fields.additional.placement": "event_type:header:event_type",

    "transforms.outbox.route.by.field": "event_type",
    "transforms.outbox.route.topic.regex": "^.*$",
    "transforms.outbox.route.topic.replacement": "emarket.events.orders.v1"
  }
}
EOF
```

### Основные параметры connector

`database.*` — параметры подключения Debezium к PostgreSQL. Внутри Docker используется hostname `postgres`, а не `localhost`.

`plugin.name=pgoutput` — используется встроенный PostgreSQL logical decoding plugin `pgoutput`.

`slot.name=emarket_outbox_slot` — имя logical replication slot, через который Debezium читает WAL.

`publication.name=emarket_outbox_publication` — имя PostgreSQL publication.

`publication.autocreate.mode=filtered` — Debezium создаёт publication на основе таблиц, указанных в `table.include.list`.

`table.include.list=outbox.tb_order_events` — connector читает только Outbox-таблицу.

`snapshot.mode=no_data` — при первом запуске существующие строки Outbox не копируются в Kafka. Connector начинает читать новые изменения через logical replication.

`JsonConverter` — Kafka key и value сериализуются в JSON без дополнительного Kafka Connect schema envelope.

### Настройки Outbox Event Router

```text
outbox.tb_order_events.id
        ↓
Kafka header id

outbox.tb_order_events.order_id
        ↓
Kafka key

outbox.tb_order_events.event_type
        ↓
Kafka header event_type

outbox.tb_order_events.payload
        ↓
Kafka value
```

`table.expand.json.payload=true` публикует PostgreSQL `jsonb` как JSON-объект, а не как строку с экранированным JSON.

Все Outbox-события маршрутизируются в:

```text
emarket.events.orders.v1
```

## 7. Проверка состояния connector

```bash
curl -s \
  http://localhost:8083/connectors/emarket-order-outbox/status \
  | python3 -m json.tool
```

Ожидается:

```text
connector state = RUNNING
task 0 state    = RUNNING
```

Важно проверять именно task.

Состояние connector `RUNNING` само по себе не гарантирует, что его task работает.

Если task находится в `FAILED`, поле `trace` содержит stack trace с причиной ошибки.

## 8. Проверка replication slot

После успешного запуска connector:

```sql
SELECT
    slot_name,
    plugin,
    active,
    restart_lsn,
    confirmed_flush_lsn
FROM pg_replication_slots;
```

Ожидается:

```text
slot_name = emarket_outbox_slot
plugin    = pgoutput
active    = true
```

`active=true` означает, что Debezium сейчас подключён к replication slot.

`restart_lsn` — наиболее старая позиция WAL, которая ещё может требоваться slot.

`confirmed_flush_lsn` — позиция, обработку которой logical consumer уже подтвердил.

Если Debezium долго не работает, replication slot может удерживать WAL и увеличивать использование диска. В production это обязательно мониторится.

## 9. Проверка publication

```sql
SELECT
    pubname,
    schemaname,
    tablename
FROM pg_publication_tables
WHERE pubname = 'emarket_outbox_publication';
```

Ожидаемая таблица:

```text
outbox.tb_order_events
```

## 10. Запуск Kafka consumer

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

Параметры вывода позволяют видеть Kafka record timestamp, partition, offset, headers, key и value.

`--from-beginning` читает сообщения начиная с самого раннего доступного offset для нового console consumer.

## 11. Генерация тестовых заказов

В другом терминале:

```bash
docker compose exec -T postgres sh -c \
'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
< postgres/queries/generate_orders.sql
```

Разбор команды:

- `docker compose exec` запускает команду внутри уже работающего контейнера;
- `-T` отключает интерактивный TTY, потому что SQL передаётся через stdin;
- `postgres` - имя сервиса из `compose.yaml`;
- `sh -c` позволяет выполнить shell-команду внутри контейнера и использовать его переменные окружения;
- `psql` - CLI-клиент PostgreSQL;
- `-v ON_ERROR_STOP=1` заставляет `psql` остановиться при первой SQL-ошибке;
- `< postgres/queries/generate_orders.sql` перенаправляет содержимое локального SQL-файла во вход `psql`.

Процедура `sales.create_order` в одной PostgreSQL-транзакции создаёт:

```text
sales.tb_orders
sales.tb_order_status_history
outbox.tb_order_events
```

После COMMIT Debezium получает Outbox INSERT через WAL.

## 12. Проверка события `order.created`

Пример сообщения:

```text
Partition:2
Offset:8
...
id:1da0eefc-a1cc-4a2e-98d9-ad7eac857c4d
event_type:order.created
100040
{"order_id":100040,...}
```

Здесь:

- `Partition:2` — partition, в которую записано сообщение;
- `Offset:8` — позиция внутри этой partition;
- `100040` — Kafka key, полученный из `order_id`;
- `event_type:order.created` — Kafka header;
- JSON в конце строки — Kafka value, полученный из `payload`.

Offset уникален только внутри конкретной partition.

## 13. Изменение статуса заказа

Для проверки порядка событий одного заказа:

```bash
docker compose exec -T postgres sh -c \
'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
< postgres/queries/change_order_status.sql
```

Процедура `sales.change_order_status` в одной транзакции выполняет:

```text
UPDATE sales.tb_orders
INSERT sales.tb_order_status_history
INSERT outbox.tb_order_events
```

Outbox-событие:

```text
order.status_changed
```

Payload содержит:

```json
{
  "order_id": 100040,
  "previous_status": "waiting_for_payment",
  "current_status": "paid",
  "changed_at": "..."
}
```

## 14. Проверка Kafka ordering

Для одного заказа были получены:

```text
order.created
key       = 100040
partition = 2
offset    = 8
```

и:

```text
order.status_changed
key       = 100040
partition = 2
offset    = 9
```

Одинаковый Kafka key приводит события одного заказа в одну partition.

Kafka сохраняет порядок сообщений внутри partition, поэтому:

```text
offset(order.created) < offset(order.status_changed)
```

Offsets не обязаны идти подряд. Корректным также был бы вариант `8 → 14`, если между ними в той же partition находятся события других заказов.

## 15. Что происходит при падении Debezium

После исправления конфигурации Debezium продолжил чтение WAL и доставит накопленные события в Kafka.

При этом события, существовавшие до создания slot, не были опубликованы, потому что используется `snapshot.mode=no_data`.

## 16. Просмотр Kafka topics

```bash
docker compose exec kafka \
  /opt/kafka/bin/kafka-topics.sh \
  --bootstrap-server kafka:29092 \
  --list
```

Ожидаются как минимум:

```text
__consumer_offsets
emarket.connect.configs
emarket.connect.offsets
emarket.connect.statuses
emarket.events.orders.v1
```

`emarket.connect.*` — internal topics Kafka Connect для configurations, source offsets и statuses.

## 17. Остановка стенда

Остановить и удалить контейнеры:

```bash
docker compose down
```

Удалить контейнеры и named volumes:

```bash
docker compose down -v
```

`-v` является разрушительной операцией для локального стенда: данные в named volumes удаляются.

Команда полезна для проверки полного воспроизведения проекта с чистого состояния.



Ключевая идея проекта:

```text
Бизнес-операция и Outbox INSERT выполняются в одной PostgreSQL-транзакции.

После COMMIT Debezium читает Outbox INSERT из WAL.

Outbox Event Router преобразует техническую CDC-запись в бизнес-событие.

order_id используется как Kafka key, поэтому события одного заказа
попадают в одну partition и сохраняют порядок.
```

## 18. Ограничения текущего стенда

Текущая конфигурация предназначена для локальной разработки и учебного проекта.

Упрощения:

- один Kafka broker;
- replication factor = 1;
- PostgreSQL credentials используются из общего `.env`;
- нет отдельного Debezium service account;
- нет TLS/SASL;
- connector регистрируется вручную;
- нет мониторинга WAL retention, connector lag и DLQ;
- payload хранится как JSONB без Schema Registry.

Для production эти аспекты потребуют отдельной настройки, но они не нужны для демонстрации основной архитектурной идеи проекта.
