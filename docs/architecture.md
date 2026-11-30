# Архитектура

PostgreSQL является source of truth для операционного состояния интернет-магазина. Аналитические запросы выполняются отдельно в Greenplum.

## Потоки данных

```text
PostgreSQL
  |-- outbox.tb_order_events -> Debezium Outbox -> emarket.events.orders.v1
  |
  `-- business tables -> Debezium CDC -> emarket_dwh.*
                                             |
                                         Raw Writer
                                             |
                                     MinIO / Parquet
                                             |
                                     Greenplum / PXF
                                             |
                                      dbt / Staging
                                             |
                                     Intermediate Events
                                             |
                                     Intermediate Current
                                             |
                                    Core -> Marts -> BI
```

Реализованы оба коннектора и аналитический поток до Intermediate включительно. Outbox-топик не является источником текущих dbt-моделей.

## CDC и Raw

Коннектор `emarket-dwh-cdc` использует `pgoutput` и режим `snapshot.mode=initial`. В Raw поступают девять бизнес-таблиц: заказы, позиции, история статусов, клиенты, товары, категории, способы оплаты, способы доставки и города. `cdc_control.debezium_signal` входит в publication для управления ad hoc incremental snapshot, но Raw Writer на этот топик не подписан.

Initial snapshot загружает состояние источников. Далее Debezium передаёт изменения из WAL. Для расширения списка источников в действующем контуре используется ad hoc incremental snapshot.

Raw Writer читает Kafka батчами, группирует события по источнику, партиции и временному интервалу, сохраняет Parquet в бакете `emarket-raw`. Kafka offsets подтверждаются после успешной записи и проверки объектов всего батча.

Семантика доставки: at-least-once. При сбое между записью и commit возможна повторная доставка. Raw сохраняет события вместе с ключом, payload и метаданными Kafka; физическая уникальность событий не гарантируется.

## Слои DWH

| Схема / слой | Назначение |
| --- | --- |
| `raw_ext` | External tables для чтения Parquet через PXF |
| `staging` | Разбор JSON, типизация, исключение tombstones, восстановление PK для DELETE |
| `intermediate` / Events | Дедупликация по `(topic, kafka_partition, kafka_offset)` |
| `intermediate` / Current | Последнее событие по бизнес-ключу; исключение удалённых сущностей |
| `core` | Conformed dimensions и атомарные факты (план MVP) |
| `marts` | Аналитические витрины (план MVP) |
| `restricted` | Зарезервированная схема для ограниченного доступа; отдельный PII pipeline не реализован |

Current State строится по Kafka offset внутри партиции. Для корректного упорядочивания события одной сущности должны попадать в одну партицию; это проверяется dbt-тестами. Увеличение числа партиций или пересоздание топика при сохранении прежней Raw-истории требует пересмотра этого контракта.

## Обновление аналитических моделей

Доставка из OLTP в Raw инкрементальная. Staging реализован через views, Intermediate Events и Current через tables. При обычном `dbt build` таблицы пересчитываются целиком. Core и Marts будут использовать ту же стратегию на этапе MVP.

Airflow будет запускать dbt и контролировать результат сборки. Сейчас build выполняется вручную. Spark и Redis в текущем контуре не используются. Инкрементальная материализация DWH отложена.

Подробнее: [физический дизайн](dwh/physical-design.md).

## География

Город исполнения заказа хранится в `sales.tb_orders.city_id`, независимо от способа доставки. `general.tb_cities` содержит название, регион, часовой пояс и координаты WGS84.

В Core планируется `dim_city`; город заказа будет доступен в фактах продаж. Таблицы адресов клиентов и доставки не нужны для географических витрин и не входят в CDC-поток DWH.

## PII

Debezium исключает шесть полей `customer.tb_customers`: `last_name`, `first_name`, `middle_name`, `birth_date`, `email`, `phone`. Адресные таблицы не захватываются DWH-коннектором.

В аналитическом контуре остаются идентификатор клиента, пол, признаки верификации и блокировки, даты создания и изменения. Это минимизация состава данных, а не полная анонимизация.

## Ограничения источника

Нет надёжных источников payment attempts, refunds/returns, stock movement events, clickstream и marketing attribution. GMV завершённых заказов рассчитывается по стоимости товарных позиций и не равен бухгалтерской выручке. Воронка статусов заказов не является воронкой посещения сайта.

## Bootstrap Greenplum

При чистом развёртывании v2 скрипт `02_configure_pxf.sh` завершился с `bad interpreter: Permission denied`. Кластер и PXF были запущены, но `03_create_raw_external.sql` не выполнился. Повторный запуск контейнера не восполнил пропущенные init-скрипты.

Если PXF extension установлен, но отсутствуют external tables, выполнить из корня проекта:

```bash
docker compose exec -T -u gpadmin greenplum \
  bash -lc 'bash /docker-entrypoint-initdb.d/02_configure_pxf.sh'

docker compose exec -T -u gpadmin greenplum \
  /usr/local/greenplum-db/bin/psql -v ON_ERROR_STOP=1 -d emarket_dwh \
  -f /docker-entrypoint-initdb.d/03_create_raw_external.sql
```

Вторую команду выполнять только после успешной настройки PXF и на стенде без зависимых dbt-моделей: скрипт содержит `DROP EXTERNAL TABLE`. Проверка:

```sql
SELECT n.nspname, c.relname
FROM pg_exttable e
JOIN pg_class c ON c.oid = e.reloid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'raw_ext'
ORDER BY c.relname;

SELECT COUNT(*) FROM raw_ext.tb_order_status_history;
SELECT COUNT(*) FROM raw_ext.tb_cities;
```

Ожидается девять external tables. Для исходного snapshot v2: 455253 строк истории и 30 городов при отсутствии повторов и новых CDC-событий.

Ручное восстановление проверено. Автоматический bootstrap требует отдельной проверки на новом Greenplum volume. Остальные volumes для этого удалять не нужно.

## Диаграммы

Существующие диаграммы описывают более широкую целевую архитектуру и пока не синхронизированы с текущей реализацией и географией v2.

- [Архитектурная схема](diagrams/architecture.mmd)
- [OLTP ERD](diagrams/oltp-erd.mmd)
- [DWH logical model](diagrams/dwh-logical-model.svg)
- [Source to DWH mapping](diagrams/source-to-dwh-mapping.svg)
