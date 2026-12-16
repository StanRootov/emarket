# PostgreSQL

Операционная база интернет-магазина на PostgreSQL 16. Хранит состояние клиентов, каталога, запасов и заказов. PostgreSQL является источником данных для двух независимых потоков Debezium: бизнес-событий Transactional Outbox и CDC для DWH.

## Конфигурация

| Параметр | Значение |
| --- | --- |
| Docker image | `postgres:16-alpine` |
| Compose service | `postgres` |
| Container | `emarket-postgres` |
| Адрес внутри Docker | `postgres:5432` |
| Адрес с хоста | `localhost:5435` |
| База данных | `POSTGRES_DB` |
| Пользователь | `POSTGRES_USER` |
| Пароль | `POSTGRES_PASSWORD` |
| Volume | `emarket_data` |
| Logical replication | `wal_level=logical` |

Параметры подключения задаются в `.env` на основе [`docs/.env.example`](../docs/.env.example). Данные сохраняются в named volume `emarket_data`, подключённом к `/var/lib/postgresql/data`.

## Структура

```text
postgres/
├── README.md
├── init/
│   ├── 01_create_emarket.sql
│   ├── 02_fill_emarket.sql
│   ├── 03_create_outbox.sql
│   ├── 04_create_order_procedure.sql
│   ├── 05_change_order_status_procedure.sql
│   └── 06_create_debezium_signal.sql
└── queries/
    ├── validate_synthetic_data.sql
    ├── validate_create_order.sql
    ├── generate_orders.sql
    └── change_order_status.sql
```

## Модель данных

| Схема | Назначение | Таблиц |
| --- | --- | ---: |
| `general` | Города, регионы, координаты и часовые пояса | 1 |
| `customer` | Клиенты и их адреса | 2 |
| `catalog` | Категории, товары, свойства, единицы измерения и цены | 7 |
| `stock` | Склады и текущие остатки | 2 |
| `sales` | Способы оплаты и доставки, заказы, позиции, адреса доставки и история статусов | 6 |
| `outbox` | Бизнес-события заказов | 1 |
| `cdc_control` | Управление Debezium snapshot | 1 |

Всего 20 таблиц, включая Outbox и служебную таблицу Debezium.

В OLTP используются первичные и внешние ключи, ограничения уникальности и `CHECK`. Индексы предусмотрены для внешних ключей и типовых операций с заказами, каталогом и остатками. В частности, для заказов существуют индексы по клиенту, городу и статусу в сочетании с датой создания, а также индекс для поиска по сроку окончания резерва.

Позиция заказа идентифицируется составным ключом `(order_id, line_number)`. Цена товара хранится в разрезе товара и города, остаток — в разрезе склада и товара. Цена и ставка НДС в позиции заказа фиксируются на момент формирования позиции.

Город исполнения заказа хранится непосредственно в `sales.tb_orders.city_id`, независимо от способа доставки. `general.tb_cities` содержит координаты и часовой пояс для географической аналитики и расчёта локального времени.

Модель базы: [OLTP ERD (исходник Mermaid)](../docs/diagrams/oltp-erd.mmd).

## Bootstrap

Команды выполняются из корня репозитория. При первом запуске заполнить `.env` и выполнить:

```bash
docker compose up -d postgres
docker compose logs -f postgres
```

Docker-образ создаёт базу из `POSTGRES_DB` и выполняет скрипты `/docker-entrypoint-initdb.d/` в порядке имён файлов.

| Скрипт | Назначение |
| --- | --- |
| `01_create_emarket.sql` | Создание пяти операционных схем, таблиц, ограничений и индексов |
| `02_fill_emarket.sql` | Загрузка воспроизводимых синтетических данных v2 |
| `03_create_outbox.sql` | Создание схемы и таблицы Transactional Outbox |
| `04_create_order_procedure.sql` | Создание процедуры `sales.create_order` |
| `05_change_order_status_procedure.sql` | Создание процедуры `sales.change_order_status` |
| `06_create_debezium_signal.sql` | Создание схемы и таблицы Debezium Signal |

Init-скрипты выполняются при инициализации пустого каталога данных PostgreSQL. При обычном перезапуске контейнера они повторно не выполняются. Изменения в init-файлах не являются миграциями существующей базы.

Compose проверяет готовность PostgreSQL через `pg_isready`. Перед запуском CDC необходимо убедиться, что bootstrap завершился без ошибок: проверить логи и наличие всех прикладных объектов. Сам по себе успешный healthcheck не подтверждает корректность загруженных данных.

### Подключение

```bash
docker compose exec postgres sh -c \
    'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
```

Проверка состава схем и таблиц:

```sql
SELECT table_schema, COUNT(*) AS table_count
FROM information_schema.tables
WHERE table_type = 'BASE TABLE'
  AND table_schema IN (
      'general', 'customer', 'catalog', 'stock',
      'sales', 'outbox', 'cdc_control'
  )
GROUP BY table_schema
ORDER BY table_schema;
```

Проверка процедур:

```sql
SELECT routine_schema, routine_name
FROM information_schema.routines
WHERE routine_schema = 'sales'
  AND routine_type = 'PROCEDURE'
ORDER BY routine_name;
```

Ожидаются `create_order` и `change_order_status`.

Проверка сигнатуры процедуры:

```sql
SELECT pg_get_function_identity_arguments(p.oid)
FROM pg_proc AS p
JOIN pg_namespace AS n ON n.oid = p.pronamespace
WHERE n.nspname = 'sales'
  AND p.proname = 'create_order'
  AND p.prokind = 'p';
```

Ожидается одна сигнатура с обязательным аргументом `p_items jsonb`.

### Обновление процедуры в существующей базе

Без удаления volume или повторной генерации данных:

```bash
docker compose exec -T postgres sh -c \
    'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < postgres/init/04_create_order_procedure.sql
```

Скрипт в одной транзакции удаляет прежнюю сигнатуру без `p_items` и создаёт или обновляет новую. Повторный запуск допустим. Остальные init-скрипты выполнять не требуется.

## Синтетические данные

Генератор реализован в SQL и загружает данные в рамках одной транзакции. Для воспроизводимости используются независимые детерминированные потоки псевдослучайных значений на основе seed, идентификатора сущности и имени атрибута.

| Параметр | Значение по умолчанию |
| --- | --- |
| `scale` | 1 |
| `seed` | 20261128 |
| Начало периода заказов | 2024-11-28 |
| Конец периода (не включительно) | 2026-11-28 00:00:00 UTC |

При стандартных параметрах исходный набор девяти CDC-таблиц содержит:

| Таблица | Строк |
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

Это baseline исходных таблиц CDC, а не количество строк во всей OLTP-базе.

Генерация учитывает сезонность спроса, различия между городами, частоту покупок, популярность товаров, состав корзин и длительность исполнения заказов. Для онлайн-оплаты и оплаты при получении используются разные сценарии жизненного цикла. Данные синтетические и не отражают статистику реального магазина.

Параметр `scale` управляет объёмом основных сущностей: создаётся `100000 * scale` заказов, `20000 * scale` клиентов и `5000 * scale` товаров. Количество товарных позиций и переходов статусов зависит от сгенерированных сценариев; справочники не масштабируются линейно.

### Изменение масштаба

Стандартный bootstrap использует значения по умолчанию. Другой `scale` или `seed` можно передать как переменные `psql` при ручном выполнении `02_fill_emarket.sql` на отдельной пустой базе с уже созданной OLTP-схемой, до запуска CDC:

```bash
psql -v ON_ERROR_STOP=1 -v scale=2 -v seed=20261128 \
    -f postgres/init/02_fill_emarket.sql
```

В этом примере подключение к отдельной базе должно быть предварительно настроено через параметры `psql` или окружение libpq.

Генератор требует пустой базы: в частности, он прекращает работу, если уже существуют города или заказы. Повторный запуск на действующем стенде не используется для увеличения датасета. Сброс OLTP без согласованного сброса зависимой CDC-истории может нарушить восстановление состояния DWH.

### Валидация исходного набора

Перед началом CDC и выполнением тестовых бизнес-операций:

```bash
docker compose exec -T postgres sh -c \
    'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < postgres/queries/validate_synthetic_data.sql
```

Скрипт проверяет количество основных сущностей, наличие товарных позиций и истории статусов, хронологию заказов и товаров, последовательность переходов статусов, географию доставки, покрытие справочников и границы цен уценённых товаров.

## Transactional Outbox

`outbox.tb_order_events` хранит бизнес-события заказов:

| Поле | Тип | Назначение |
| --- | --- | --- |
| `id` | uuid | Идентификатор события, PK |
| `order_id` | bigint | Идентификатор заказа, Kafka key |
| `event_type` | text | Тип события |
| `payload` | jsonb | Содержимое события |
| `created_at` | timestamptz | Время создания события |

Outbox не имеет физического FK на заказ. Debezium Outbox Event Router читает вставки из WAL и публикует бизнес-события в `emarket.events.orders.v1`.

### Создание заказа

Процедура `sales.create_order` принимает номер заказа, клиента, город, способы оплаты и доставки, обязательный массив товарных позиций `p_items jsonb` и необязательный срок окончания резерва.

В рамках транзакции вызывающей стороны выполняются:

1. Проверка, что `p_items` — непустой JSON-массив.
2. INSERT в `sales.tb_orders` со статусом `waiting_for_payment`.
3. INSERT товарных позиций в `sales.tb_order_items` через `jsonb_to_recordset`.
4. INSERT начального статуса в `sales.tb_order_status_history`.
5. INSERT события `order.created` в `outbox.tb_order_events`.

Каждый элемент массива содержит `line_number`, `product_id`, `quantity`, `unit_price` и `vat_rate`. Ограничения таблиц проверяют обязательные поля, уникальность номера позиции в заказе, ссылочную целостность и допустимость значений. При ошибке операция откатывается целиком. Формат Outbox-события не изменён.

Адрес доставки в процедуре не создаётся; расчёт цены, резервирование остатков и другие операции Order Service не реализованы.

### Изменение статуса

Процедура `sales.change_order_status` принимает `order_id` и новый статус. Строка заказа блокируется через `SELECT ... FOR UPDATE`, после чего проверяются наличие заказа и отличие нового статуса от текущего.

В одной транзакции обновляется заголовок заказа, добавляется запись истории и создаётся событие `order.status_changed`.

Исторические заказы, созданные генератором до создания Outbox, не имеют соответствующих бизнес-событий в Outbox. Они поступают в аналитический поток через initial snapshot DWH-коннектора.

## Logical replication и CDC

PostgreSQL запускается с `wal_level=logical`. Debezium использует встроенный плагин `pgoutput` и отдельные replication slots и publications для двух потоков.

| Поток | Slot | Publication | Snapshot |
| --- | --- | --- | --- |
| Outbox | `emarket_outbox_slot` | `emarket_outbox_publication` | `no_data` |
| DWH | `emarket_dwh_slot` | `emarket_dwh_publication` | `initial` |

Девять бизнес-таблиц DWH перечислены в разделе «Синтетические данные». Кроме них DWH publication включает `cdc_control.debezium_signal`.

Таблицы адресов, цен и остатков не входят в текущий аналитический CDC-поток. В конфигурации Debezium для `customer.tb_customers` исключены ФИО, дата рождения, email и телефон. Это ограничивает состав передаваемых данных, но не делает аналитические данные полностью анонимными.

### Debezium Signal

`cdc_control.debezium_signal` создаётся скриптом `06_create_debezium_signal.sql` и используется для управления ad hoc incremental snapshot.

| Поле | Тип |
| --- | --- |
| `id` | varchar(42), PK |
| `type` | varchar(32), NOT NULL |
| `data` | varchar(2048), nullable |

Служебная таблица не является источником аналитических моделей. Raw Writer на неё не подписан.

### Диагностика

```sql
SHOW wal_level;
SHOW max_replication_slots;
SHOW max_wal_senders;

SELECT
    slot_name,
    plugin,
    active,
    restart_lsn,
    confirmed_flush_lsn,
    pg_size_pretty(
        pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn)::bigint
    ) AS retained_wal
FROM pg_replication_slots
WHERE slot_type = 'logical'
ORDER BY slot_name;

SELECT pubname, schemaname, tablename
FROM pg_publication_tables
WHERE pubname IN (
    'emarket_outbox_publication',
    'emarket_dwh_publication'
)
ORDER BY pubname, schemaname, tablename;
```

При работающих коннекторах ожидаются два активных logical slots с плагином `pgoutput`. Расстояние от `restart_lsn` до текущего WAL LSN позволяет оценить удерживаемый WAL, но не является точным размером файлов на диске для отдельного slot.

Удаление replication slots или пересоздание источника не входит в штатный сценарий восстановления после временной ошибки Debezium.

Подробнее: [Kafka и Debezium](../kafka/README.md).

## Проверка бизнес-операций

Проверка контракта `sales.create_order` на синтетическом наборе данных:

```bash
docker compose exec -T postgres sh -c \
    'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < postgres/queries/validate_create_order.sql
```

Скрипт проверяет создание заказа с двумя позициями, начального статуса и Outbox-события, отклонение пустого или некорректного массива и откат при нарушении ограничения позиции. В конце выполняется `ROLLBACK`: изменения строк не сохраняются, но значения identity-последовательностей могут быть израсходованы.

Проверку доставки бизнес-событий выполняем на тестовом стенде после запуска Debezium:

```bash
docker compose exec -T postgres sh -c \
    'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < postgres/queries/generate_orders.sql

docker compose exec -T postgres sh -c \
    'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < postgres/queries/change_order_status.sql
```

Первый скрипт создаёт до десяти заказов через `sales.create_order` с одной товарной позицией по цене в городе заказа, второй выбирает последний тестовый заказ `ORD-TEST-*` в статусе `waiting_for_payment` и переводит его в `paid`. Для второго скрипта требуется подходящий тестовый заказ.


Проверить Outbox-записи:

```sql
SELECT id, order_id, event_type, payload, created_at
FROM outbox.tb_order_events
ORDER BY created_at DESC
LIMIT 20;
```

Для проверки доставки заказа, позиции, истории статусов и обновления витрин использовать [протокол интеграционного тестирования](../docs/testing/end-to-end.md).

## Эксплуатация и ограничения

Остановка PostgreSQL без удаления данных:

```bash
docker compose stop postgres
```

Повторный запуск использует существующий `emarket_data`:

```bash
docker compose start postgres
```

## Документация

- [Архитектура платформы](../docs/architecture.md)
- [Kafka и Debezium](../kafka/README.md)
- [Raw Writer](../raw_writer/README.md)
- [Интеграционное тестирование](../docs/testing/end-to-end.md)
