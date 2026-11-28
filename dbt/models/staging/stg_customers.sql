WITH prepared AS
(
    {{ cdc_prepare(source('raw_ext', 'tb_customers')) }}
)

SELECT
    topic,
    kafka_partition,
    kafka_offset,
    kafka_timestamp_ms,
    ingested_at,
    cdc_operation,

    COALESCE((row_data ->> 'customer_id')::bigint, (key_json ->> 'customer_id')::bigint)  AS customer_id,
    row_data ->> 'gender' AS gender,
    (row_data ->> 'is_blocked')::boolean AS is_blocked,
    (row_data ->> 'is_email_verified')::boolean AS is_email_verified,
    (row_data ->> 'is_phone_verified')::boolean AS is_phone_verified,
    (row_data ->> 'created_at')::timestamptz AS created_at,
    (row_data ->> 'updated_at')::timestamptz AS updated_at,

    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM prepared
