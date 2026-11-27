WITH last_state AS (
    SELECT
        order_id,
        line_number,
        product_id,
        quantity,
        unit_price,
        vat_rate,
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
            PARTITION BY order_id, line_number
            ORDER BY kafka_offset DESC
        ) AS row_num
    FROM {{ ref('int_order_items_events') }}
)
SELECT
    order_id,
    line_number,
    product_id,
    quantity,
    unit_price,
    vat_rate,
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
