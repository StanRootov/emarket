WITH raw AS
(
    SELECT
        topic,
        "partition" AS kafka_partition,
        "offset" AS kafka_offset,
        kafka_timestamp_ms,
        ingested_at,
        operation AS cdc_operation,
        value_json::json AS payload
    FROM {{ source('raw_ext', 'tb_orders') }}
),
prepared AS
(
    SELECT
        *,
        CASE WHEN cdc_operation = 'd'
        THEN payload -> 'before'
        ELSE payload -> 'after'
        END AS row_data
    FROM raw
)

SELECT
    topic,
    kafka_partition,
    kafka_offset,
    kafka_timestamp_ms,
    ingested_at,
    cdc_operation,

    (row_data ->> 'order_id')::bigint AS order_id,
    row_data ->> 'order_number' AS order_number,
    (row_data ->> 'customer_id')::bigint AS customer_id,
    (row_data ->> 'payment_type_id')::smallint AS payment_type_id,
    (row_data ->> 'delivery_type_id')::smallint AS delivery_type_id,
    row_data ->> 'status' AS status,
    (row_data ->> 'reservation_expires_at')::timestamptz AS reservation_expires_at,
    (row_data ->> 'created_at')::timestamptz AS created_at,
    (row_data ->> 'updated_at')::timestamptz AS updated_at
FROM prepared
