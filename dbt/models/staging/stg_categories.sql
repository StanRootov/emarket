WITH prepared AS
(
    {{ cdc_prepare(source('raw_ext', 'tb_categories')) }}
)

SELECT
    topic,
    kafka_partition,
    kafka_offset,
    kafka_timestamp_ms,
    ingested_at,
    cdc_operation,

    COALESCE((row_data ->> 'category_id')::bigint, (key_json ->> 'category_id')::bigint) AS category_id,
    (row_data ->> 'parent_category_id')::bigint AS parent_category_id,
    row_data ->> 'category_name' AS category_name,
    (row_data ->> 'sort_order')::bigint AS sort_order,
    (row_data ->> 'is_active')::boolean AS is_active,
    (row_data ->> 'created_at')::timestamptz AS created_at,
    (row_data ->> 'updated_at')::timestamptz AS updated_at,

    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM prepared
