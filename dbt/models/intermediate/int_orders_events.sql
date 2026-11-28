WITH deduplicated AS (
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
            PARTITION BY topic, kafka_partition, kafka_offset
            ORDER BY ingested_at DESC
        ) AS row_num
    FROM {{ ref('stg_orders') }}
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
FROM deduplicated
WHERE row_num = 1
