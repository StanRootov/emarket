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
    FROM {{ source('raw_ext', 'tb_order_status_history') }}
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
        (row_data ->> 'order_status_history_id')::bigint,
        (key_json ->> 'order_status_history_id')::bigint
    ) AS order_status_history_id,
    (row_data ->> 'order_id')::bigint
        AS order_id,
    row_data ->> 'previous_status'
        AS previous_status,
    row_data ->> 'current_status'
        AS current_status,
    (row_data ->> 'created_at')::timestamptz
        AS created_at,
    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM prepared
