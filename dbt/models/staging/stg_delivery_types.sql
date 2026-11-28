WITH prepared AS
(
    {{ cdc_prepare(source('raw_ext', 'tb_delivery_types')) }}
)

SELECT
    topic,
    kafka_partition,
    kafka_offset,
    kafka_timestamp_ms,
    ingested_at,
    cdc_operation,

    COALESCE((row_data ->> 'delivery_type_id')::smallint, (key_json ->> 'delivery_type_id')::smallint) AS delivery_type_id,
    row_data ->> 'delivery_type_name' AS delivery_type_name,
    row_data ->> 'description' AS description,
    (row_data ->> 'is_active')::boolean AS is_active,
    (row_data ->> 'created_at')::timestamptz AS created_at,
    (row_data ->> 'updated_at')::timestamptz AS updated_at,

    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM prepared
