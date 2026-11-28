WITH prepared AS
(
    {{ cdc_prepare(source('raw_ext', 'tb_cities')) }}
)

SELECT
    topic,
    kafka_partition,
    kafka_offset,
    kafka_timestamp_ms,
    ingested_at,
    cdc_operation,

    COALESCE((row_data ->> 'city_id')::bigint, (key_json ->> 'city_id')::bigint) AS city_id,
    row_data ->> 'city_code' AS city_code,
    row_data ->> 'city_name' AS city_name,
    row_data ->> 'region_name' AS region_name,
    row_data ->> 'timezone' AS timezone,
    (row_data ->> 'latitude')::numeric(9, 6) AS latitude,
    (row_data ->> 'longitude')::numeric(9, 6) AS longitude,
    (row_data ->> 'is_active')::boolean AS is_active,
    (row_data ->> 'created_at')::timestamptz AS created_at,
    (row_data ->> 'updated_at')::timestamptz AS updated_at,

    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM prepared
