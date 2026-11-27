# CDC: восстановление актуального состояния и повторная доставка

Дата проверки: 26.11.2026. Источник: `sales.tb_orders`, тестовый заказ `CDC-INTEGRATION-001` (`order_id = 100091`).

## Сценарий

PostgreSQL → Debezium → Kafka → Raw Writer → MinIO (Parquet) → Greenplum/PXF → dbt staging → events → current.

Тест выполнен прямыми DML в тестовой OLTP БД, без вызова бизнес-процедур. Заказ создан с существующими FK, затем изменён и удалён. После удаления повторно прочитана партиция 0 с offset 19 без очистки MinIO.

| Операция | Partition | Offset | LSN | Результат в current |
|---|---:|---:|---:|---|
| INSERT | 0 | 19 | 382321704 | created |
| UPDATE | 0 | 20 | 382366632 | paid |
| DELETE | 0 | 21 | 382407488 | Нет записи |
| Tombstone | 0 | 22 | — | Нет записи |

| Слой | До replay | После replay |
|---|---:|---:|
| Raw | 4 | 8 |
| Staging | 3 | 6 (расчёт, отдельно не измерено) |
| Events | 3 | 3 |
| Current | 0 | 0 |

Количество записей относится только к тестовому заказу. После replay каждый из четырёх offsets встретился в Raw дважды. В Events остались события c/u/d с новыми `ingested_at`. Итоговый `dbt build`: 3 view models, 23 data tests, PASS=26, WARN=0, ERROR=0, SKIP=0; 1,73 с. Consumer lag после replay отдельно не зафиксирован.

## Инженерные решения

- При UPDATE `before = null`. При DELETE в `before` фактически получены PK, пустые строки, нулевые идентификаторы и даты 1970-01-01. Это не достоверный снимок удалённой строки. Поведение согласуется с REPLICA IDENTITY DEFAULT; настройка отдельно не измерялась.
- В Raw сохраняется исходное сообщение. В staging DELETE нормализуется до бизнес-ключа из Kafka key и технических метаданных; остальные бизнес-поля — NULL. Tombstone исключается по `value_json IS NOT NULL`.
- Tombstone не содержит Debezium envelope. Для маршрутизации Raw Writer извлекает schema/table из topic. Offset 22 успешно прочитан через `raw_ext.tb_orders`.
- Явная схема PyArrow фиксирует типы и nullability независимо от данных батча; SNAPPY и INT96 сохранены. PXF прочитал обычные события и tombstone в этом эксперименте. Физическая схема отдельного tombstone-only файла здесь не исследовалась.
- Events: дедупликация по `(topic, kafka_partition, kafka_offset)`, выбор копии по `ingested_at DESC`.
- Current: ранжирование по `order_id` и `kafka_offset DESC`, затем исключение DELETE. Фильтрация DELETE до ранжирования ошибочно восстановила бы предыдущую версию заказа.
- Offset сравним только внутри одной partition. Single Partition Test проверяет это для событий одного бизнес-ключа. Предпосылки: стабильный Kafka key, маршрутизация и число партиций.
- Generic и singular tests проверяют технический ключ, обязательность полей с учётом операции, grain текущего состояния и допустимые CDC-операции.

Гарантия: at-least-once доставка в Raw и идемпотентный логический результат Events/Current для проверенного replay. Не end-to-end exactly-once. Инкрементальная материализация и доставка неполного диапазона требуют отдельных тестов.

## Запросы для демонстрации

Greenplum, после выполнения сценария:

```sql
SELECT
    "partition", "offset", operation,
    COUNT(*) AS delivery_count,
    MIN(ingested_at) AS first_ingested_at,
    MAX(ingested_at) AS last_ingested_at
FROM raw_ext.tb_orders
WHERE (key_json::json ->> 'order_id')::bigint = 100091
GROUP BY "partition", "offset", operation
ORDER BY "partition", "offset";

SELECT order_id, status, cdc_operation, kafka_offset, ingested_at
FROM intermediate.int_orders_events
WHERE order_id = 100091
ORDER BY kafka_offset;

SELECT *
FROM intermediate.int_orders_current
WHERE order_id = 100091;
```

```bash
docker compose run --rm dbt dbt build --select +int_orders_current
```

При повторной демонстрации создаётся новый тестовый заказ; ID, partition и offset определяются по фактическим результатам. Не сбрасывать offsets действующей группы без остановки consumer, проверки dry-run и проверки доступности нужного диапазона в Kafka. MinIO при проверке повторной доставки не очищать.
