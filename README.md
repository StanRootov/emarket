# emarket

Учебный проект data platform для интернет-магазина. Операционная модель живёт в PostgreSQL, аналитический контур строится отдельно.

![Architecture](docs/diagrams/architecture.svg)

## Сейчас в репозитории

- PostgreSQL 16 с доменными схемами `general`, `customer`, `catalog`, `stock`, `sales`;
- воспроизводимый генератор тестовых данных;
- согласованная OLTP ERD;
- логическая DWH-модель;
- mapping источников в DWH;
- решения по Raw/Landing и физическому дизайну DWH;
- локальный запуск PostgreSQL через Docker Compose.

Kafka, CDC/Outbox, MinIO, Airflow и Spark входят в целевую архитектуру, но будут добавляться в репозиторий после соответствующего проектного этапа.

## Запуск PostgreSQL

```bash
docker compose up -d
docker compose ps
```

Подключение с хоста:

```bash
psql \
  --host localhost \
  --port 5435 \
  --username app \
  --dbname emarket
```

Полное пересоздание локальной базы:

```bash
docker compose down -v
docker compose up -d
```

`down -v` удаляет локальные данные PostgreSQL.

## Структура

```text
docs/                 архитектура и модели данных
postgres/init/        создание схемы и тестовых данных
compose.yaml          локальный PostgreSQL
```
