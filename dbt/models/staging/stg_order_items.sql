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
    FROM {{ source('raw_ext', 'tb_order_items') }}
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

    COALESCE(
        (row_data ->> 'order_id')::bigint,
        (key_json ->> 'order_id')::bigint
    ) AS order_id,
    COALESCE(
        (row_data ->> 'line_number')::smallint,
        (key_json ->> 'line_number')::smallint
    ) AS line_number,
    (row_data ->> 'product_id')::bigint AS product_id,
    (row_data ->> 'quantity')::integer AS quantity,
    (row_data ->> 'unit_price')::numeric(12, 2) AS unit_price,
    (row_data ->> 'vat_rate')::numeric(5, 2) AS vat_rate,
    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM prepared
