WITH deduplicated AS (
    SELECT
        order_status_history_id,
        order_id,
        previous_status,
        current_status,
        created_at,
        ingested_at,
        topic,
        kafka_partition,
        kafka_offset,
        cdc_operation,
        kafka_timestamp_ms,
        source_lsn,
        source_ts_ms,
        debezium_ts_ms,
        key_json,
        row_number() OVER (
            PARTITION BY topic, kafka_partition, kafka_offset
            ORDER BY ingested_at DESC
        ) AS row_num
    FROM {{ ref('stg_order_status_history') }}
)
SELECT
    order_status_history_id,
    order_id,
    previous_status,
    current_status,
    created_at,
    ingested_at,
    topic,
    kafka_partition,
    kafka_offset,
    cdc_operation,
    kafka_timestamp_ms,
    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM deduplicated
WHERE row_num = 1
