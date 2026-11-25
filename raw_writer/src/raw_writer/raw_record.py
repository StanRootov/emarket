import json
from datetime import datetime, timezone

def build_raw_record(msg):
    key_json = msg.key().decode('utf-8') if msg.key() else None
    value_json = msg.value().decode('utf-8') if msg.value() else None
    offset = msg.offset()
    topic = msg.topic()
    partition = msg.partition()
    kafka_timestamp_ms = msg.timestamp()[1]
    schema = None
    table = None
    operation = None

    if value_json is not None:
        value = json.loads(value_json)

        schema = value["source"]["schema"]
        table = value["source"]["table"]
        operation = value["op"]
    else:
        str_list = topic.rsplit(".", 2) # topic = emarket_dwh.sales.tb_orders
        if len(str_list) < 3:
            raise RuntimeError(f"Некорректный формат топика: {topic}")
        _, schema, table = str_list

    return {
                "topic": topic,
                "partition": partition,
                "offset": offset,
                "kafka_timestamp_ms": kafka_timestamp_ms,
                "ingested_at": datetime.now(timezone.utc),
                "source_schema": schema,
                "source_table": table,
                "operation": operation,
                "key_json": key_json,
                "value_json": value_json
            }
