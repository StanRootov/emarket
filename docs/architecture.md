# Архитектура

Целевая схема:

```text
PostgreSQL OLTP
  ├─ CDC
  └─ Outbox
       ↓
     Kafka
       ↓
Raw / Landing, Parquet, S3/MinIO
       ↓
Staging
       ↓
Atomic Core
       ↓
Dimensional marts
       ↓
BI
```

PostgreSQL остаётся source of truth для текущего операционного состояния. Аналитические запросы и история выносятся в отдельный контур.

Airflow отвечает за orchestration и backfill. Spark нужен для крупных преобразований. Redis остаётся операционным cache/temporary state и не считается источником данных для DWH.

Логическая DWH-модель не привязана к конкретной MPP СУБД. Greenplum сейчас рассматривается как основной кандидат физической реализации.

## PII

ФИО, email, телефоны и полные адреса не попадают в обычные BI marts. Для них предусмотрена отдельная restricted zone.

## Ограничения источника

Текущая OLTP-модель не содержит надёжных источников для payment attempts, refunds/returns, stock movement events, clickstream и marketing attribution. Эти сущности не добавляются в DWH до появления источника или отдельного event contract.

## Диаграммы

- [OLTP ERD](diagrams/oltp-erd.mmd)
- [DWH logical model](diagrams/dwh-logical-model.svg)
- [Source to DWH mapping](diagrams/source-to-dwh-mapping.svg)
