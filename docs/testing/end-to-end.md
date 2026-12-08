# Сквозное интеграционное тестирование

Дата проведения: декабрь 2026 года.

## Цель

Проверить доставку новых данных и изменений состояния заказа из PostgreSQL до аналитических дашбордов Superset, включая автоматическое обновление DWH через Airflow.

```text
PostgreSQL -> Debezium -> Kafka -> Raw Writer -> MinIO / Parquet
                                                     |
                                              Greenplum / PXF
                                                     |
                                          dbt -> Marts -> Superset
```

CDC и Raw Writer работают независимо от Airflow. Airflow запускает `dbt build` каждые 15 минут.

## Условия проведения

- Initial snapshot завершён, исходный датасет v2 загружен в DWH.
- CDC-коннектор, Raw Writer, Greenplum, Superset и Airflow запущены.
- DAG `emarket_dwh_refresh` активирован.
- SQL для OLTP выполняется в PostgreSQL, запросы к `raw_ext`, `core` и `marts` — в Greenplum (`emarket_dwh`). Shell-команды выполняются из корня репозитория.

## Исходное состояние

Контрольный запрос выполняется до создания тестового заказа и повторно после обновления DWH:

```sql
SELECT
    COUNT(*) AS orders,
    COUNT(DISTINCT customer_id) AS buyers,
    SUM(order_amount) AS order_amount,
    SUM(gmv_completed) AS gmv,
    SUM(completed_order_count) AS completed_orders,
    SUM(cancelled_order_count) AS cancelled_orders,
    SUM(open_order_count) AS open_orders,
    SUM(line_count) AS lines,
    SUM(item_quantity) AS items
FROM marts.mart_orders;
```

Фактические значения на исходном синтетическом датасете v2:

| Показатель | Значение |
| --- | ---: |
| Orders | 100000 |
| Buyers | 18005 |
| Order Amount | 5024112178.79 |
| GMV | 4667025054.88 |
| Completed Orders | 92825 |
| Cancelled Orders | 6605 |
| Open Orders | 570 |
| Order Lines | 252935 |
| Item Quantity | 347064 |

## E2E-01. Создание заказа

Заказ создан через процедуру `sales.create_order`. Товарная позиция добавлена в той же транзакции. Использованы существующие покупатель, город, товар, способы оплаты и доставки.

### Скрипт создания заказа

Восстановленный вариант сценария использует фактические идентификаторы сущностей, выбранных при тестировании. На исходном датасете v2 они соответствуют первому завершённому заказу, использованному в тесте.

```sql
BEGIN;

CALL sales.create_order(
    'ORD-E2E-001',
    1::bigint,
    18::bigint,
    3::smallint,
    1::smallint,
    clock_timestamp() + interval '30 minutes'
);

INSERT INTO sales.tb_order_items (
    order_id,
    line_number,
    product_id,
    quantity,
    unit_price,
    vat_rate
)
SELECT
    order_id,
    1,
    1604,
    2,
    1000.00,
    10
FROM sales.tb_orders
WHERE order_number = 'ORD-E2E-001';

COMMIT;
```

При повторном тестировании заменить `ORD-E2E-001` на новый уникальный номер в обоих местах и убедиться, что используемые идентификаторы существуют в OLTP. Тестовый заказ из исходного прогона сохранён. Не выполнять скрипт повторно с тем же номером.

### Доставка CDC

Проверка событий создания заказа, позиции и начального статуса через external tables Greenplum:

```sql
SELECT
    source_table,
    topic,
    "partition",
    "offset",
    operation,
    ingested_at,
    value_json::json -> 'after' AS row_data
FROM (
    SELECT * FROM raw_ext.tb_orders
    UNION ALL
    SELECT * FROM raw_ext.tb_order_items
    UNION ALL
    SELECT * FROM raw_ext.tb_order_status_history
) AS raw
WHERE (value_json::json -> 'after' ->> 'order_id')::bigint = 100001
ORDER BY ingested_at;
```

Фактически обнаружены три события создания:

| Таблица | Partition | Offset | Operation | ingested_at (UTC) |
| --- | ---: | ---: | --- | --- |
| tb_order_items | 1 | 84361 | c | 20:46:28.884367 |
| tb_order_status_history | 1 | 151459 | c | 20:46:28.886717 |
| tb_orders | 0 | 33323 | c | 20:46:28.886964 |

Все три события доступны через PXF. От `created_at` заказа до формирования Raw-записей прошло около 5,9 секунды. Это не измерение задержки от commit PostgreSQL до записи объекта в MinIO: `ingested_at` фиксируется при формировании Raw-записи.

Глобальный порядок между Kafka-топиками и партициями не гарантируется.

### Проверка Data Marts

После успешной сборки DWH:

```sql
SELECT
    order_id,
    order_number,
    status_code,
    order_amount,
    line_count,
    item_quantity,
    gmv_completed,
    completed_order_count,
    cancelled_order_count,
    open_order_count
FROM marts.mart_orders
WHERE order_id = 100001;
```

Получена одна строка со статусом `waiting_for_payment`.

| Показатель | Ожидание | Факт |
| --- | ---: | ---: |
| Order Amount | 2000.00 | 2000.00 |
| Line Count | 1 | 1 |
| Item Quantity | 2 | 2 |
| GMV | 0 | 0 |
| Completed Order Count | 0 | 0 |
| Cancelled Order Count | 0 | 0 |
| Open Order Count | 1 | 1 |

Повторно выполнен контрольный агрегат из раздела «Исходное состояние».

| Показатель | До | После |
| --- | ---: | ---: |
| Orders | 100000 | 100001 |
| Buyers | 18005 | 18005 |
| Order Amount | 5024112178.79 | 5024114178.79 |
| GMV | 4667025054.88 | 4667025054.88 |
| Completed Orders | 92825 | 92825 |
| Cancelled Orders | 6605 | 6605 |
| Open Orders | 570 | 571 |
| Order Lines | 252935 | 252936 |
| Item Quantity | 347064 | 347066 |

Количество покупателей не изменилось, поскольку использован существующий покупатель. GMV не изменился: заказ ещё не завершён.

Результат: PASS.

## E2E-02. Изменение статуса заказа

В PostgreSQL выполнены три последовательных изменения статуса в одной транзакции:

```sql
BEGIN;

CALL sales.change_order_status(100001, 'paid');
CALL sales.change_order_status(100001, 'processing');
CALL sales.change_order_status(100001, 'completed');

COMMIT;
```

### Проверка CDC

```sql
SELECT
    source_table,
    "partition",
    "offset",
    operation,
    value_json::json -> 'after' ->> 'status' AS status,
    value_json::json -> 'after' ->> 'current_status' AS event_status,
    ingested_at
FROM (
    SELECT * FROM raw_ext.tb_orders
    UNION ALL
    SELECT * FROM raw_ext.tb_order_status_history
) AS raw
WHERE (value_json::json -> 'after' ->> 'order_id')::bigint = 100001
ORDER BY source_table, "partition", "offset";
```

Получены восемь событий: четыре изменения записи заказа и четыре записи истории статусов. Вместе с событием создания товарной позиции заказу соответствуют девять событий в трёх external tables.

CDC заказа (`tb_orders`):

| Partition | Offset | Operation | Status | ingested_at (UTC) |
| ---: | ---: | --- | --- | --- |
| 0 | 33323 | c | waiting_for_payment | 20:46:28.886964 |
| 0 | 33324 | u | paid | 20:55:53.119642 |
| 0 | 33325 | u | processing | 20:55:53.119906 |
| 0 | 33326 | u | completed | 20:55:53.119989 |

Все изменения одного заказа находятся в одной партиции. Последнее состояние определяется по максимальному Kafka offset в пределах партиции.

CDC истории статусов (`tb_order_status_history`):

| Partition | Offset | Operation | Status | ingested_at (UTC) |
| ---: | ---: | --- | --- | --- |
| 1 | 151459 | c | waiting_for_payment | 20:46:28.886717 |
| 0 | 151198 | c | paid | 20:55:53.120086 |
| 2 | 152596 | c | processing | 20:55:53.120205 |
| 0 | 151199 | c | completed | 20:55:53.120155 |

События истории распределены по разным партициям, поскольку ключом исходной таблицы является `order_status_history_id`. Для восстановления хронологии жизненного цикла используются время изменения статуса и идентификатор события, а не глобальное сравнение Kafka offsets.

### Проверка Core

После успешной сборки DWH:

```sql
SELECT
    e.order_status_history_id,
    prev.status_code AS previous_status,
    curr.status_code AS current_status,
    e.status_changed_at
FROM core.fct_order_status_event AS e
LEFT JOIN core.dim_order_status AS prev
    ON prev.status_key = e.previous_status_key
JOIN core.dim_order_status AS curr
    ON curr.status_key = e.current_status_key
WHERE e.order_id = 100001
ORDER BY e.status_changed_at, e.order_status_history_id;
```

Восстановлены четыре события:

| Event ID | Previous Status | Current Status | Timestamp UTC |
| ---: | --- | --- | --- |
| 455254 | NULL | waiting_for_payment | 20:46:22.969708 |
| 455255 | waiting_for_payment | paid | 20:55:47.581164 |
| 455256 | paid | processing | 20:55:47.601016 |
| 455257 | processing | completed | 20:55:47.616567 |

### Проверка Data Marts

```sql
SELECT
    order_id,
    status_code,
    order_amount,
    gmv_completed,
    payment_duration_sec,
    completion_duration_sec,
    completed_order_count,
    open_order_count
FROM marts.mart_orders
WHERE order_id = 100001;
```

| Показатель | Ожидание | Факт |
| --- | --- | --- |
| Status | completed | completed |
| Order Amount | 2000.00 | 2000.00 |
| GMV | 2000.00 | 2000.00 |
| Payment Duration | Положительное значение | 565 с |
| Completion Duration | Положительное значение | 565 с |
| Completed Order Count | 1 | 1 |
| Open Order Count | 0 | 0 |

Одинаковая длительность оплаты и исполнения объясняется выполнением переходов статуса в одной транзакции и округлением до целых секунд.

## E2E-03. Автоматическое обновление DWH

Airflow запускает `dbt build` каждые 15 минут. После поступления событий изменения статусов в Raw необходимо дождаться очередного планового запуска без ручного запуска dbt.

Проверка истории запусков DAG:

```bash
docker compose exec airflow \
    airflow dags list-runs emarket_dwh_refresh --limit 5
```

Обновление финального состояния тестового заказа подтверждено плановым запуском:

```text
run_id: scheduled__2026-12-07T21:00:00+00:00
state: success
```

| Событие | Timestamp UTC |
| --- | --- |
| Переход заказа в completed | 20:55:47.616567 |
| Формирование последней Raw-записи по времени ingested_at | 20:55:53.120205 |
| Начало DAG Run | 21:00:00.953195 |
| Завершение DAG Run | 21:00:27.291482 |

| Показатель | Значение |
| --- | ---: |
| От изменения статуса до формирования последней Raw-записи | 5.50 с |
| Задержка запуска Airflow относительно расписания | 0.95 с |
| Длительность DAG Run | 26.34 с |
| От изменения статуса до успешного завершения DAG | 279.67 с |

Ручной запуск в 20:52 завершился до изменения статуса заказа и не мог обработать переход в completed. Следующий плановый запуск в 21:15 также завершился успешно.

## E2E-04. Проверка BI

В Superset открыт дашборд `emarket Analytics`. Выбран период с 2026-12-01 включительно по 2027-01-01 исключительно, без ограничения по городу. В выбранный период попадает один тестовый заказ.

| Раздел | Показатель | Факт |
| --- | --- | ---: |
| Executive Overview | GMV | 2000 |
| Executive Overview | AOV | 2000 |
| Executive Overview | Orders | 1 |
| Executive Overview | Buyers | 1 |
| Regional Analytics | City | Санкт-Петербург |
| Regional Analytics | GMV | 2000 |
| Product & Customer | Products Sold | 1 |
| Product & Customer | Units Sold | 2 |
| Product & Customer | Orders per Buyer | 1 |
| Product & Customer | Average Basket Size | 1 |
| Order Operations | Completion Rate | 100% |
| Order Operations | Cancellation Rate | 0% |
| Order Operations | Open Orders | 0 |
| Order Operations | P50 Completion Time | 0.2 ч |
| Order Operations | P95 Completion Time | 0.2 ч |

Все проверенные значения совпали с ожидаемыми. MoM/YoY сохранил фиксированный интервал сравнения при изменении общего фильтра периода.

## E2E-05. Сборка dbt

DAG `emarket_dwh_refresh` содержит задачу `dbt_build`, которая выполняет команду:

```bash
/home/airflow/dbt-venv/bin/dbt build
```

Результат первого успешного ручного запуска через Airflow:

```text
PASS=478 WARN=0 ERROR=0 SKIP=0 TOTAL=478
```

Выполнены 9 view models, 31 table models и 438 data tests. Длительность dbt build — 27.02 секунды, длительность задачи Airflow — 31.8 секунды.

Проверка артефактов последней сборки:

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

При последующей проверке `run_results.json` получены:

```text
Invocation ID: a21effb9-f3b8-4431-a0e6-750c08ff0db8
Elapsed time: 22.02541971206665
Results: Counter({'pass': 438, 'success': 40})
```

Артефакты dbt перезаписываются при последующих запусках. Эти результаты относятся к проверенным сборкам, а не к каждой попытке выполнения DAG.

## E2E-06. Обработка инфраструктурного сбоя

Во время планового запуска шедулером, произошла ошибка чтения данных через PXF в модели `int_orders_events`.

```text
transfer error (18): Transferred a partial file
CONTEXT: External table tb_orders
```

Первая попытка завершилась со следующими результатами:

```text
PASS=278 WARN=0 ERROR=1 SKIP=199 TOTAL=478
```

Длительность dbt build первой попытки — 1013.88 секунды. dbt вернул exit code 1. Airflow зарегистрировал ошибку задачи и выполнил повторную попытку. Вторая попытка завершилась успешно.

UPD: Причина - MacOS уснула и стопнула все процессы

Срабатывание настроенного `execution_timeout` не подтверждено: первая попытка превысила десять минут по наблюдаемому времени выполнения. Отдельный искусственный тест retries не проводился, поскольку механизм проверен на рабочем DAG. Настройки Airflow и PXF не изменялись.

## Итог

| Сценарий | Результат |
| --- | --- |
| E2E-01. Создание заказа | PASS |
| E2E-02. Изменение статуса | PASS |
| E2E-03. Автоматическое обновление DWH | PASS |
| E2E-04. Отображение данных в BI | PASS |
| E2E-05. Сборка моделей и data tests | PASS |
| E2E-06. Восстановление после ошибки | PASS |

Проверка не покрывает обработку DELETE, повторную доставку при сбое между загрузкой Parquet и commit Kafka offsets, длительную недоступность инфраструктуры, гарантированное срабатывание timeout, нагрузочное тестирование и восстановление всей платформы из пустых volumes.
