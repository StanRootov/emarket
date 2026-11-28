{% macro cdc_prepare(relation) %}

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
    FROM {{ relation }}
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

SELECT *
FROM prepared

{% endmacro %}
