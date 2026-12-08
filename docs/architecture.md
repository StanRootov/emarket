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

Реализованы оба коннектора и аналитический поток до BI.
Outbox-топик не является источником текущих dbt-моделей.
Airflow управляет периодическим обновлением DWH.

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
| `core` | 7 conformed dimensions и 3 атомарных факта |
| `marts` | Детальные витрины заказов и позиций, агрегат день × город |
| `restricted` | Зарезервированная схема для ограниченного доступа; отдельный PII pipeline не реализован |

Current State строится по Kafka offset внутри партиции. Для корректного упорядочивания события одной сущности должны попадать в одну партицию; это проверяется dbt-тестами. Увеличение числа партиций или пересоздание топика при сохранении прежней Raw-истории требует пересмотра этого контракта.

## Обновление аналитических моделей

Доставка из OLTP в Raw инкрементальная. Staging реализован через
views, Intermediate, Core и Marts — через tables. При обычном
`dbt build` таблицы пересчитываются целиком.

Инкрементальная материализация DWH отложена до этапа после MVP.
Spark и Redis в текущем контуре не используются.

Подробнее: [физический дизайн](dwh/physical-design.md).

## Оркестрация

Airflow 3.4.0 развёрнут через Docker Compose в режиме standalone
с LocalExecutor и отдельной PostgreSQL для метаданных.

```text
                      Airflow Scheduler
                             |
                        LocalExecutor
                             |
                         BashOperator
                             |
                        dbt build
                             |
MinIO -> PXF -> Staging -> Intermediate -> Core -> Marts -> Superset
```

CDC-коннекторы и Raw Writer работают независимо от Airflow.
DAG `emarket_dwh_refresh` запускает `dbt build` каждые 15 минут.

Airflow управляет расписанием, состоянием задачи и повторными
попытками. Зависимости SQL-моделей и порядок выполнения тестов
определяются в dbt.

dbt установлен в отдельном Python venv внутри образа Airflow.
Ручной запуск dbt и запуск через Airflow используют общий
`dbt/requirements.txt` с фиксированной версией dbt-core
и commit SHA адаптера Greenplum.

Исходный dbt-проект подключается в режиме read-only.
Артефакты выполнения сохраняются отдельно в volume `airflow_data`.
Доступ к Docker socket не предоставляется.

### Обработка ошибок

Одновременно допускается один активный запуск DAG.
Catchup отключён. При ошибке предусмотрена одна повторная
попытка с задержкой две минуты.

Ненулевой exit code dbt приводит к ошибке задачи Airflow.
При повторной попытке выполняется весь `dbt build`.

Механизм retries проверен при реальном сбое чтения external
table через PXF. Повторная сборка завершилась успешно.

### Ограничения

- Полная сборка DWH не является единой атомарной транзакцией.
  При ошибке часть моделей может быть обновлена.
- Единый CDC watermark на начало сборки не фиксируется.
  Разные модели могут читать Raw на разных стадиях поступления
  событий.
- `max_active_runs=1` ограничивает запуски данного DAG,
  но не параллельные ручные запуски dbt.
- Артефакты dbt перезаписываются при последующих запусках.
- Прямые Python-зависимости dbt зафиксированы,
  транзитивные зависимости полностью не зафиксированы.
- Время выполнения задачи ограничено десятью минутами
  по конфигурации Airflow. Фактическое срабатывание timeout
  отдельно не подтверждено.

Интервал расписания не является гарантией свежести данных.
Фактическая задержка зависит от доставки CDC, времени сборки,
доступности инфраструктуры и повторных попыток.

Подробнее: [Airflow](../airflow/README.md),
[интеграционное тестирование](testing/end-to-end.md).

## Оркестрация

Airflow 3.4.0 развёрнут через Docker Compose в режиме standalone
с LocalExecutor и отдельной PostgreSQL для метаданных.

```text
                      Airflow Scheduler
                             |
                        LocalExecutor
                             |
                         BashOperator
                             |
                        dbt build
                             |
MinIO -> PXF -> Staging -> Intermediate -> Core -> Marts -> Superset
```

CDC-коннекторы и Raw Writer работают независимо от Airflow.
DAG `emarket_dwh_refresh` запускает `dbt build` каждые 15 минут.

Airflow управляет расписанием, состоянием задачи и повторными
попытками. Зависимости SQL-моделей и порядок выполнения тестов
определяются в dbt.

dbt установлен в отдельном Python venv внутри образа Airflow.
Ручной запуск dbt и запуск через Airflow используют общий
`dbt/requirements.txt` с фиксированной версией dbt-core
и commit SHA адаптера Greenplum.

### Обработка ошибок

Одновременно допускается один активный запуск DAG.
Catchup отключён. При ошибке предусмотрена одна повторная
попытка с задержкой две минуты.

Ненулевой exit code dbt приводит к ошибке задачи Airflow.
При повторной попытке выполняется весь `dbt build`.

Механизм retries проверен при реальном сбое чтения external
table через PXF. Повторная сборка завершилась успешно.

### Ограничения

- Полная сборка DWH не является единой атомарной транзакцией.
  При ошибке часть моделей может быть обновлена.
- Единый CDC watermark на начало сборки не фиксируется.
  Разные модели могут читать Raw на разных стадиях поступления
  событий.
- `max_active_runs=1` ограничивает запуски данного DAG,
  но не параллельные ручные запуски dbt.
- Артефакты dbt перезаписываются при последующих запусках.
- Прямые Python-зависимости dbt зафиксированы,
  транзитивные зависимости полностью не зафиксированы.
- Время выполнения задачи ограничено десятью минутами
  по конфигурации Airflow. Фактическое срабатывание timeout
  отдельно не подтверждено.

Интервал расписания не является гарантией свежести данных.
Фактическая задержка зависит от доставки CDC, времени сборки,
доступности инфраструктуры и повторных попыток.

Подробнее: [Airflow](../airflow/README.md),
[интеграционное тестирование](testing/end-to-end.md).

## География

Город исполнения заказа хранится в `sales.tb_orders.city_id`, независимо от способа доставки. `general.tb_cities` содержит название, регион, часовой пояс и координаты WGS84.

В Core реализована `dim_city`; город заказа доступен в фактах продаж и витринах. Таблицы адресов клиентов и доставки не нужны для географических витрин и не входят в CDC-поток DWH.

## PII

Debezium исключает шесть полей `customer.tb_customers`: `last_name`, `first_name`, `middle_name`, `birth_date`, `email`, `phone`. Адресные таблицы не захватываются DWH-коннектором.

В аналитическом контуре остаются идентификатор клиента, пол, признаки верификации и блокировки, даты создания и изменения. Это минимизация состава данных, а не полная анонимизация.

## Доступ BI

Для подключения Superset используется роль `bi_reader`. Она имеет `CONNECT` к `emarket_dwh`, `USAGE` на схему `marts` и `SELECT` на её таблицы. Доступ к остальным прикладным схемам DWH не предоставляется. Проверены права после пересборки витрин: чтение разрешено, INSERT, UPDATE, DELETE и создание объектов в `marts` запрещены.

Модели создаются под `gpadmin`. Права на новые таблицы `marts` задаются через `ALTER DEFAULT PRIVILEGES FOR ROLE gpadmin IN SCHEMA marts`. При смене владельца моделей настройки требуется пересмотреть.

Роль и привилегии создаются скриптом
`greenplum/init/04_create_bi_reader.sql`. Пароль устанавливается
скриптом `greenplum/init/05_set_bi_reader_password.sh`
из переменной окружения `BI_READER_PASSWORD`.

Если Greenplum уже инициализирован, init-скрипты автоматически
не выполняются. Для настройки пароля существующей роли:

```bash
docker compose exec -T -u gpadmin greenplum \
    bash /docker-entrypoint-initdb.d/05_set_bi_reader_password.sh
```

Пароль не хранится в Git. Ограничения относятся к прикладным
схемам DWH; общие привилегии `PUBLIC` не изменялись.

## BI и метаданные

Apache Superset использует Greenplum как источник аналитических
данных и отдельный PostgreSQL (`superset-db`) для хранения
метаданных BI.

Подключение к Greenplum выполняется под ролью `bi_reader`.
Superset использует три физические витрины и один Virtual Dataset
для распределения покупателей по частоте заказов.

Конфигурация пяти дашбордов, 37 графиков, четырёх Dataset
и подключения к Greenplum хранится в `superset/assets/`.

Сервис `superset-init` выполняет миграции metadata DB, инициализацию
ролей, создание администратора и импорт BI-конфигурации.
Основной сервис Superset запускается после успешного завершения
инициализации.

Импорт проверен на отдельной чистой metadata DB с использованием
существующего Greenplum. Полное восстановление платформы
из пустых volumes проверяется отдельно.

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
