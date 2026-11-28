WITH prepared AS
(
    {{ cdc_prepare(source('raw_ext', 'tb_products')) }}
)

SELECT
    topic,
    kafka_partition,
    kafka_offset,
    kafka_timestamp_ms,
    ingested_at,
    cdc_operation,

    COALESCE((row_data ->> 'product_id')::bigint, (key_json ->> 'product_id')::bigint) AS product_id,
    (row_data ->> 'source_product_id')::bigint AS source_product_id,
    (row_data ->> 'category_id')::bigint AS category_id,
    row_data ->> 'product_code' AS product_code,
    row_data ->> 'internal_barcode' AS internal_barcode,
    row_data ->> 'title' AS title,
    row_data ->> 'brand_name' AS brand_name,
    (row_data ->> 'units_per_package')::integer AS units_per_package,
    (row_data ->> 'is_markdown')::boolean AS is_markdown,
    (row_data ->> 'vat_rate')::numeric(5, 2) AS vat_rate,
    (row_data ->> 'is_active')::boolean AS is_active,
    (row_data ->> 'created_at')::timestamptz AS created_at,
    (row_data ->> 'updated_at')::timestamptz AS updated_at,

    source_lsn,
    source_ts_ms,
    debezium_ts_ms,
    key_json
FROM prepared
