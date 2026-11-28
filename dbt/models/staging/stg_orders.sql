WITH raw AS
(
    SELECT
        topic,
        "partition" AS kafka_partition,
        "offset" AS kafka_offset,
        kafka_timestamp_ms,
        ingested_at,
        operation AS cdc_operation,
        value_json::json AS payload,
        key_json::json AS key_json
    FROM {{ source('raw_ext', 'tb_orders') }}
    WHERE value_json IS NOT NULL
),
prepared AS
(
    SELECT
        *,
        CASE
            WHEN cdc_operation = 'd'
                THEN NULL::json
            ELSE payload -> 'after'
        END AS row_data,
        (payload -> 'source' ->> 'lsn')::bigint AS source_lsn,
        (payload -> 'source' ->> 'ts_ms')::bigint AS source_ts_ms,
        (payload ->> 'ts_ms')::bigint AS debezium_ts_ms
    FROM raw
)

SELECT
    topic,
    kafka_partition,
    kafka_offset,
    kafka_timestamp_ms,
    ingested_at,
    cdc_operation,

    COALESCE((row_data ->> 'order_id')::bigint, (key_json ->> 'order_id')::bigint)  AS order_id,
    row_data ->> 'order_number' AS order_number,
    (row_data ->> 'customer_id')::bigint AS customer_id,
    (row_data ->> 'city_id')::bigint AS city_id,
    (row_data ->> 'payment_type_id')::smallint AS payment_type_id,
    (row_data ->> 'delivery_type_id')::smallint AS delivery_type_id,
    row_data ->> 'status' AS status,
    (row_data ->> 'reservation_expires_at')::timestamptz AS reservation_expires_at,
    (row_data ->> 'created_at')::timestamptz AS created_at,
    (row_data ->> 'updated_at')::timestamptz AS updated_at,
    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM prepared
