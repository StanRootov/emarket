## Цель демонстрации

Показать на защите, что Raw Writer реализует **at-least-once delivery**:

1. сообщения читаются из Kafka;
2. данные сериализуются в Parquet и загружаются в MinIO;
3. Kafka offsets коммитятся **только после успешной загрузки и проверки всех объектов**;
4. если процесс падает после записи в MinIO, но до Kafka commit, те же незафиксированные сообщения читаются повторно после перезапуска.

Это намеренный failure-test. Временный `raise RuntimeError(...)` в код **не коммитить**.

---

## Что именно доказываем

Нормальный путь:

```text
Kafka
  → read batch
  → RawRecord
  → Parquet in memory
  → upload to MinIO
  → verify objects
  → synchronous Kafka commit
```

Failure path:

```text
Kafka
  → read batch
  → upload + verify in MinIO
  → PROCESS CRASH
  → Kafka commit НЕ выполнен
  → restart
  → Kafka повторно отдаёт незафиксированные offsets
```

Это **at-least-once**, а не exactly-once.

Уникальность события в Raw определяется комбинацией:

```text
(topic, partition, offset)
```

Object key вида `offsets=<min>-<max>.parquet` помогает сделать повторную запись предсказуемой, но сам по себе не гарантирует exactly-once: при другом разбиении повторного batch диапазоны файлов могут отличаться. Поэтому downstream staging должен уметь дедуплицировать события по Kafka identity.

---

## Предварительные условия

Запускать команды из корня репозитория `emarket`, если явно не указано иное.

Проверить состояние инфраструктуры:

```bash
docker compose ps
```

Ожидаются работающие сервисы:

```text
emarket-postgres
emarket-kafka
emarket-connect
emarket-minio
```

Проверить состояние Debezium Connect:

```bash
curl -s http://localhost:8083/connectors | python -m json.tool
```

Для Raw Writer используется consumer group:

```text
emarket-raw-writer-v1
```

---

## Шаг 1. Зафиксировать Kafka offsets ДО теста

Посмотреть committed offsets consumer group:

```bash
docker exec emarket-kafka \
  /opt/kafka/bin/kafka-consumer-groups.sh \
  --bootstrap-server localhost:29092 \
  --group emarket-raw-writer-v1 \
  --describe
```

На защите обратить внимание на:

```text
TOPIC
PARTITION
CURRENT-OFFSET
LOG-END-OFFSET
LAG
```

`CURRENT-OFFSET` — позиция, с которой consumer group продолжит чтение.

Сохранить/показать вывод как состояние **до failure-test**.

---

## Шаг 2. Сгенерировать свежие события

В проекте используется готовый генератор:

```text
postgres/queries/generate_orders.sql
```

Он создаёт 10 заказов через `sales.create_order(...)`. Процедура создаёт заказ, запись истории статуса и outbox-событие.

Запуск:

```bash
docker compose exec -T postgres \
  sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
  < postgres/queries/generate_orders.sql
```

В конце команда покажет последние outbox-события.

После этого Debezium должен отправить новые CDC-события в Kafka.

При необходимости быстро проверить, что Kafka log продвинулся:

```bash
docker exec emarket-kafka \
  /opt/kafka/bin/kafka-get-offsets.sh \
  --bootstrap-server localhost:29092 \
  --topic emarket_dwh.sales.tb_orders \
  --time latest
```

И для истории статусов:

```bash
docker exec emarket-kafka \
  /opt/kafka/bin/kafka-get-offsets.sh \
  --bootstrap-server localhost:29092 \
  --topic emarket_dwh.sales.tb_order_status_history \
  --time latest
```

---

## Шаг 3. Временно внедрить failure перед Kafka commit

В `raw_writer/src/raw_writer/main.py` найти участок после того, как завершилась загрузка и verification **всех** групп:

```python
commit_offsets = build_commit_offsets(msg_batch)

if commit_offsets:
    commit_result = consumer.commit(
        offsets=commit_offsets,
        asynchronous=False,
    )
```

Для демонстрации временно вставить **до `consumer.commit(...)`**:

```python
print("DEMO: MinIO upload completed; Kafka commit will be skipped")
raise RuntimeError("DEMO: simulated crash before Kafka commit")
```

Должно получиться по смыслу:

```python
commit_offsets = build_commit_offsets(msg_batch)

if commit_offsets:
    print("DEMO: MinIO upload completed; Kafka commit will be skipped")
    raise RuntimeError("DEMO: simulated crash before Kafka commit")

    commit_result = consumer.commit(
        offsets=commit_offsets,
        asynchronous=False,
    )
```

Это изменение используется только для демонстрации failure path.

---

## Шаг 4. Запустить Raw Writer и получить искусственное падение

Перейти в каталог Raw Writer:

```bash
cd raw_writer
```

Запустить:

```bash
uv run raw-writer
```

Ожидаемая последовательность:

```text
Consumer created

Uploaded:
Полный путь: s3://emarket-raw/cdc/...
Имя (Key): cdc/...
Размер: ... байт

...

DEMO: MinIO upload completed; Kafka commit will be skipped

RuntimeError: DEMO: simulated crash before Kafka commit
```

### Что важно показать на защите

Объекты уже записаны в MinIO, но процесс упал **до commit Kafka offsets**.

Запомнить или сохранить object keys с диапазонами:

```text
offsets=<min>-<max>.parquet
```

---

## Шаг 5. Проверить, что Kafka offsets НЕ продвинулись

Вернуться в корень репозитория:

```bash
cd ..
```

Снова выполнить:

```bash
docker exec emarket-kafka \
  /opt/kafka/bin/kafka-consumer-groups.sh \
  --bootstrap-server localhost:29092 \
  --group emarket-raw-writer-v1 \
  --describe
```

### Ожидаемый результат

`CURRENT-OFFSET` для обработанных partitions **не должен продвинуться** относительно состояния из шага 1.

При этом `LOG-END-OFFSET` уже содержит новые события, поэтому `LAG` должен отражать незафиксированные данные.

Это ключевое доказательство:

```text
MinIO write success
+
Kafka commit отсутствует
=
сообщения остаются доступными для повторной обработки
```

---

## Шаг 6. Убрать fault injection

Удалить из `main.py` две временные строки:

```python
print("DEMO: MinIO upload completed; Kafka commit will be skipped")
raise RuntimeError("DEMO: simulated crash before Kafka commit")
```

Проверить, что рабочий код снова содержит:

```python
commit_offsets = build_commit_offsets(msg_batch)

if commit_offsets:
    commit_result = consumer.commit(
        offsets=commit_offsets,
        asynchronous=False,
    )
```

---

## Шаг 7. Повторно запустить Raw Writer

```bash
cd raw_writer
uv run raw-writer
```

Так как предыдущий запуск не выполнил commit, Kafka должна снова отдать незафиксированные сообщения.

Ожидаем:

```text
Uploaded:
s3://emarket-raw/cdc/...

Успешно: <topic>[<partition>] -> <offset>
```

Сравнить offsets/object keys с первым запуском.

### Важное пояснение для защиты

Не обязательно ожидать полностью идентичную разбивку batch между несколькими Kafka partitions:
после restart порядок interleaving сообщений может отличаться.

Гарантируется другое:

> сообщения с offsets, которые не были committed, снова доступны consumer group.

Если повторный batch совпал по составу, детерминированный object key приведёт к записи того же ключа в MinIO. Если границы batch изменились, возможны пересекающиеся Parquet-файлы. Поэтому downstream дедупликация должна опираться на:

```text
topic + partition + offset
```

---

## Шаг 8. Подтвердить успешный Kafka commit

После успешного запуска:

```bash
cd ..
```

Снова проверить consumer group:

```bash
docker exec emarket-kafka \
  /opt/kafka/bin/kafka-consumer-groups.sh \
  --bootstrap-server localhost:29092 \
  --group emarket-raw-writer-v1 \
  --describe
```

Теперь `CURRENT-OFFSET` должен продвинуться до позиции после успешно обработанных сообщений.

Например, если обработаны offsets:

```text
33243
33244
33245
33246
```

committed offset должен быть:

```text
33247
```

Kafka хранит offset **следующего сообщения для чтения**.

---

## Шаг 9. Показать объект в MinIO

Открыть:

```text
http://localhost:9001
```

Bucket:

```text
emarket-raw
```

Ожидаемый layout:

```text
cdc/
  sales/
    tb_orders/
      dt=YYYY-MM-DD/
        hour=HH/
          partition=N/
            offsets=<min>-<max>.parquet
```

Пример:

```text
cdc/sales/tb_orders/dt=2026-11-18/hour=15/partition=2/offsets=33243-33246.parquet
```

На защите показать:

- object key;
- ненулевой размер файла;
- структуру `dt/hour/partition`;
- диапазон Kafka offsets в имени объекта.

---

## Короткий сценарий речи на защите

> Raw Writer работает с отключённым auto commit. Сначала batch сериализуется в Parquet в памяти и записывается в MinIO. Каждый объект проверяется через S3 API. Только после успешной записи всех объектов я синхронно коммичу Kafka offsets.
>
> Для проверки at-least-once я искусственно завершаю процесс после успешной записи в MinIO, но до Kafka commit. Видно, что файлы уже существуют, однако committed offsets consumer group не изменились. После перезапуска Kafka повторно отдаёт эти сообщения. После успешной обработки offsets коммитятся и consumer group продвигается дальше.
>
> Это at-least-once, а не exactly-once. Возможные повторы в downstream определяются и дедуплицируются по уникальной Kafka identity: topic, partition, offset.

> При сбое после записи в object storage, но до Kafka commit сообщения читаются повторно. В данном тесте границы batch совпали, поэтому повторная запись использовала тот же детерминированный object key и объект был перезаписан. При других границах batch возможны пересекающиеся файлы, поэтому окончательная дедупликация в downstream опирается на (topic, partition, offset).

---
