WITH last_state AS (
    SELECT
        order_id,
        order_number,
        customer_id,
        city_id,
        payment_type_id,
        delivery_type_id,
        status,
        reservation_expires_at,
        created_at,
        updated_at,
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
            PARTITION BY order_id
            ORDER BY kafka_offset DESC
        ) AS row_num
    FROM {{ ref('int_orders_events') }}
)
SELECT
    order_id,
    order_number,
    customer_id,
    city_id,
    payment_type_id,
    delivery_type_id,
    status,
    reservation_expires_at,
    created_at,
    updated_at,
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
