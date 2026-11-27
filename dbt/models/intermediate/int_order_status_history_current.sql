WITH last_state AS (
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
            PARTITION BY order_status_history_id
            ORDER BY kafka_offset DESC
        ) AS row_num
    FROM {{ ref('int_order_status_history_events') }}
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
FROM last_state
WHERE row_num = 1
AND cdc_operation <> 'd'
